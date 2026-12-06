extends CharacterBody3D
## A survivor. Each player's own computer moves their survivor and handles
## their gun and ammo. Everyone else sees it move through the
## MultiplayerSynchronizer. Shots are sent to the host, which decides what
## they hit (see director.gd).

const Weapons = preload("res://scripts/weapons.gd")
const Fx = preload("res://scripts/fx.gd")
const CharacterModel = preload("res://scripts/character_model.gd")

const WALK_SPEED := 5.0
const SPRINT_SPEED := 8.0
const CRAWL_SPEED := 1.2
const JUMP_VELOCITY := 5.2
const GRAVITY := 16.0
const MOUSE_SENSITIVITY := 0.0025
const GUN_BASE := Vector3(0.17, -0.17, -0.42)
## How high each gun's sights are above the grip (for aiming down sights).
const SIGHT_Y := {"pistol": 0.085, "magnum": 0.083, "smg": 0.108, "shotgun": 0.08, "rifle": 0.105, "lmg": 0.17}
## Guns with a scope zoom in more when aiming.
const SCOPED := ["rifle"]
## Gun 3D models (made by tools/make_models.gd).
const GUN_MODELS := {
	"pistol": preload("res://assets/models/gun_pistol.glb"),
	"smg": preload("res://assets/models/gun_smg.glb"),
	"shotgun": preload("res://assets/models/gun_shotgun.glb"),
	"rifle": preload("res://assets/models/gun_rifle.glb"),
	"lmg": preload("res://assets/models/gun_lmg.glb"),
	"magnum": preload("res://assets/models/gun_magnum.glb"),
}

var main
var peer_id := 1
var look := {}
## Synced so everyone can see which gun you're holding.
var current_weapon := "pistol"

var head: Node3D
var camera: Camera3D
var gun_pivot: Node3D
var gun_model: Node3D
var held_gun: Node3D
var muzzle: Node3D
var muzzle_light: OmniLight3D
var body: Node3D
var name_tag: Label3D
var is_local := false

var owned: Array = ["pistol"]
var ammo := {}
var cooldown := 0.0
var reload_left := 0.0
var flash_left := 0.0
var bob_time := 0.0
var shown_weapon := ""
var last_position := Vector3.ZERO
var step_distance := 0.0
## The body's joints (see character_model.gd), for animating other players.
var rig := {}
var walk_phase := 0.0
var walk_amount := 0.0
var body_last_pos := Vector3.ZERO
var knife: Node3D
var melee_left := 0.0
var melee_cooldown := 0.0
var grenade_cooldown := 0.0
var shake := 0.0
# Smooth movement for other players: the owner sends these, everyone else
# glides towards them.
var net_pos := Vector3.ZERO
var net_rot := 0.0
var net_pitch := 0.0
var flashlight: SpotLight3D
## Render layer for your own first-person gun and hands, so your flashlight
## lights the world in front of you but doesn't blow out your hands.
const VIEW_LAYER := 1 << 10
var flashlight_on := true
# Gun feel (first person)
var aim_held := false
var aim_amount := 0.0
var ads_pos := GUN_BASE
var reload_total := 1.0
var raise_left := 0.0
var pump_left := 0.0
var kick_rot := 0.0
var kick_z := 0.0
var sway := Vector2.ZERO
var land_dip := 0.0
var was_on_floor := true
var sprinting := false
var sprint_amount := 0.0
var fp_flash: Node3D
var held_flash: Node3D
var held_muzzle: Node3D

## Called right after creation, on every computer, before the player
## enters the scene.
## is_bot: an AI teammate (solo only): no network syncing, driven by bot_brain.gd.
func setup(id: int, pos: Vector3, player_look: Dictionary, is_bot: bool = false) -> void:
	peer_id = id
	look = player_look
	name = str(id)
	position = pos
	net_pos = pos
	collision_layer = 2
	collision_mask = 1 | 4

	var shape := CollisionShape3D.new()
	var capsule := CapsuleShape3D.new()
	capsule.radius = 0.4
	capsule.height = 1.8
	shape.shape = capsule
	shape.position.y = 0.9
	add_child(shape)

	# What other players see
	body = CharacterModel.build(look)
	add_child(body)
	for joint_name in ["Hips", "Spine", "Head", "ArmL", "ForearmL", "ArmR", "ForearmR", "LegL", "ShinL", "LegR", "ShinR", "GunAnchor"]:
		rig[joint_name] = body.find_child(joint_name, true, false)

	name_tag = Label3D.new()
	name_tag.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	name_tag.font_size = 40
	name_tag.outline_size = 8
	name_tag.pixel_size = 0.005
	name_tag.position.y = 2.15
	add_child(name_tag)

	# First-person camera and gun
	head = Node3D.new()
	head.name = "Head"
	head.position.y = 1.6
	add_child(head)
	camera = Camera3D.new()
	camera.fov = 80.0
	camera.near = 0.03
	head.add_child(camera)
	# Flashlight (F turns yours on and off). Everyone else's is always on.
	flashlight = SpotLight3D.new()
	flashlight.position = Vector3(0.18, -0.2, -0.15)
	flashlight.light_color = Color(1.0, 0.94, 0.82)
	flashlight.light_energy = 3.5
	flashlight.spot_range = 30.0
	flashlight.spot_angle = 24.0
	flashlight.spot_angle_attenuation = 1.6
	flashlight.spot_attenuation = 1.2
	flashlight.light_volumetric_fog_energy = 0.6 # a visible beam in the fog
	flashlight.light_projector = _flashlight_pattern()
	flashlight.light_size = 0.03
	flashlight.shadow_bias = 0.04
	flashlight.light_cull_mask = 0xFFFFF & ~VIEW_LAYER
	head.add_child(flashlight)
	gun_pivot = Node3D.new()
	gun_pivot.position = GUN_BASE
	camera.add_child(gun_pivot)

	muzzle = Node3D.new()
	gun_pivot.add_child(muzzle)
	muzzle_light = OmniLight3D.new()
	muzzle_light.light_color = Color(1.0, 0.8, 0.4)
	muzzle_light.omni_range = 7.0
	muzzle_light.light_energy = 0.0
	muzzle.add_child(muzzle_light)
	fp_flash = Fx.muzzle_flash()
	fp_flash.get_child(fp_flash.get_child_count() - 1).queue_free() # muzzle_light does the lighting
	muzzle.add_child(fp_flash)
	# Knife for melee (only shown while swinging)
	knife = Node3D.new()
	knife.visible = false
	camera.add_child(knife)
	Fx.add_mesh(knife, Fx.box(Vector3(0.03, 0.035, 0.12)), Color(0.12, 0.1, 0.08), Vector3(0, 0, 0.06))
	Fx.add_mesh(knife, Fx.box(Vector3(0.008, 0.04, 0.2)), Color(0.75, 0.77, 0.8), Vector3(0, 0.005, -0.1))
	Fx.add_mesh(knife, Fx.box(Vector3(0.06, 0.05, 0.012)), Color(0.2, 0.2, 0.2), Vector3(0, 0, 0.0))
	Fx.add_mesh(knife, Fx.box(Vector3(0.07, 0.09, 0.08)), Color(0.87, 0.68, 0.53), Vector3(0, -0.02, 0.06))
	for mi in knife.get_children():
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_set_view_layer(knife)
	if is_bot:
		return
	# What gets sent to everyone else
	var sync := MultiplayerSynchronizer.new()
	sync.name = "Sync"
	var config := SceneReplicationConfig.new()
	sync.replication_interval = 0.05 # 20 times a second; others smooth between updates
	for path in [".:net_pos", ".:net_rot", ".:net_pitch", ".:current_weapon"]:
		var np := NodePath(path)
		config.add_property(np)
		config.property_set_spawn(np, true)
		if path == ".:current_weapon":
			config.property_set_replication_mode(np, SceneReplicationConfig.REPLICATION_MODE_ON_CHANGE)
		else:
			config.property_set_replication_mode(np, SceneReplicationConfig.REPLICATION_MODE_ALWAYS)
	sync.replication_config = config
	add_child(sync)

	# This player's own computer is in charge of it.
	set_multiplayer_authority(id)


func _ready() -> void:
	is_local = peer_id == multiplayer.get_unique_id()
	camera.current = is_local
	gun_pivot.visible = is_local # your own first-person gun; others see held_gun
	body.visible = not is_local
	name_tag.visible = not is_local
	reset_loadout()
	apply_graphics(main.graphics_quality() if main else int(Profile.settings.get("quality", 2.0)))
	if is_local:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


# ---------------------------------------------------------------- loadout

func reset_loadout() -> void:
	owned = ["pistol"]
	ammo = {}
	_fill_ammo("pistol")
	current_weapon = "pistol"
	reload_left = 0.0


func add_weapon(weapon: String) -> void:
	if not weapon in owned:
		owned.append(weapon)
	_fill_ammo(weapon)
	_switch(weapon)


func refill_reserves() -> void:
	for w in owned:
		ammo[w]["reserve"] = Weapons.DATA[w]["reserve"]


func _set_view_layer(root: Node) -> void:
	for mi in root.find_children("*", "VisualInstance3D", true, false):
		if mi is GeometryInstance3D:
			mi.layers = VIEW_LAYER


## Called when the graphics quality changes (see main.gd).
func apply_graphics(q: int) -> void:
	# Only your own flashlight casts shadows: shadows from every player's
	# light would be slow with 8 players.
	flashlight.shadow_enabled = is_local and q >= 1
	flashlight.light_size = 0.03 if q >= 2 else 0.0


## The light pattern of a real torch: a bright spot, a ring, and a dim edge.
static func _flashlight_pattern() -> GradientTexture2D:
	var g := Gradient.new()
	g.offsets = PackedFloat32Array([0.0, 0.18, 0.3, 0.36, 0.7, 1.0])
	g.colors = PackedColorArray([Color(1, 1, 1), Color(0.95, 0.95, 0.95), Color(0.7, 0.7, 0.7),
			Color(0.85, 0.85, 0.85), Color(0.25, 0.25, 0.25), Color(0, 0, 0)])
	var tex := GradientTexture2D.new()
	tex.gradient = g
	tex.fill = GradientTexture2D.FILL_RADIAL
	tex.fill_from = Vector2(0.5, 0.5)
	tex.fill_to = Vector2(0.5, 0.0)
	tex.width = 256
	tex.height = 256
	return tex


func teleport(pos: Vector3) -> void:
	global_position = pos
	velocity = Vector3.ZERO


func muzzle_position() -> Vector3:
	if not is_local and held_muzzle and is_instance_valid(held_muzzle):
		return held_muzzle.global_position
	return muzzle.global_position


func flash() -> void:
	flash_left = 0.05


func hud_info() -> Dictionary:
	var a = ammo.get(current_weapon, {"mag": 0, "reserve": 0})
	return {
		"weapon": Weapons.DATA[current_weapon]["name"],
		"level": Profile.gun_level(current_weapon),
		"mag": a["mag"],
		"reserve": a["reserve"],
		"reloading": reload_left > 0.0,
		"slot": owned.find(current_weapon) + 1,
		"slots": owned.size(),
		"aiming": aim_amount > 0.5,
		"grenades": int(main.director.my_state().get("grenades", 0)) if main else 0,
	}


func _fill_ammo(weapon: String) -> void:
	var d = Weapons.DATA[weapon]
	ammo[weapon] = {"mag": _mag_size(weapon), "reserve": d["reserve"]}


## Magazine size, bigger as your gun levels up.
func _mag_size(weapon: String) -> int:
	return Profile.gun_mag(weapon, Weapons.DATA[weapon]["mag"])


func _switch(weapon: String) -> void:
	if weapon == current_weapon or not weapon in owned:
		return
	current_weapon = weapon
	reload_left = 0.0
	cooldown = 0.3
	Sound.play("switch", -8.0)


func _cycle(step: int) -> void:
	var i := owned.find(current_weapon)
	_switch(owned[posmod(i + step, owned.size())])


# ---------------------------------------------------------------- input

func _unhandled_input(event) -> void:
	if not is_local:
		return
	var captured := Input.mouse_mode == Input.MOUSE_MODE_CAPTURED
	if event is InputEventMouseMotion and captured:
		var sens: float = MOUSE_SENSITIVITY * float(Profile.settings.get("mouse", 1.0))
		sens *= camera.fov / maxf(_base_fov(), 1.0) # slower while zoomed in
		sway += Vector2(event.relative.x, event.relative.y) * 0.0007
		sway = sway.limit_length(0.12)
		rotate_y(-event.relative.x * sens)
		head.rotate_x(-event.relative.y * sens)
		head.rotation.x = clampf(head.rotation.x, -1.5, 1.5)
	elif event.is_action_pressed("interact"):
		main.director.set_interact.rpc_id(1, true)
	elif event.is_action_released("interact"):
		main.director.set_interact.rpc_id(1, false)
	elif not captured:
		return
	elif event.is_action_pressed("reload"):
		_start_reload()
	elif event.is_action_pressed("grenade"):
		_throw_grenade()
	elif event.is_action_pressed("melee"):
		_melee()
	elif event.is_action_pressed("flashlight"):
		flashlight_on = not flashlight_on
		flashlight.visible = flashlight_on
		Sound.play("ui_click", -8.0, 0.05)
	elif event.is_action_pressed("next_weapon"):
		_cycle(1)
	elif event.is_action_pressed("prev_weapon"):
		_cycle(-1)
	else:
		for i in owned.size():
			if event.is_action_pressed("weapon_%d" % (i + 1)):
				_switch(owned[i])


func _physics_process(delta: float) -> void:
	if not is_local:
		return
	var me: Dictionary = main.director.my_state()
	var downed: bool = me.get("downed", false)
	var dead: bool = me.get("dead", false)
	var captured := Input.mouse_mode == Input.MOUSE_MODE_CAPTURED

	if not is_on_floor():
		velocity.y -= GRAVITY * delta

	var input := Input.get_vector("move_left", "move_right", "move_forward", "move_back")
	if not captured or dead:
		input = Vector2.ZERO
	var direction := (transform.basis * Vector3(input.x, 0, input.y)).normalized()
	aim_held = captured and Input.is_action_pressed("aim") and not dead and melee_left <= 0.0 and reload_left <= 0.0
	var perk_speed := 1.15 if _has_perk("fast_feet") else 1.0
	var speed := WALK_SPEED * Profile.speed_mult() * perk_speed
	if downed:
		speed = CRAWL_SPEED
	elif Input.is_action_pressed("sprint") and input.y < 0 and not aim_held:
		speed = SPRINT_SPEED * Profile.speed_mult() * perk_speed
	if aim_held and not downed:
		speed *= 0.65
	sprinting = speed > WALK_SPEED * Profile.speed_mult() * perk_speed + 0.1 and input.length() > 0.1
	var accel := 10.0 if is_on_floor() else 2.5
	velocity.x = move_toward(velocity.x, direction.x * speed, accel * speed * delta)
	velocity.z = move_toward(velocity.z, direction.z * speed, accel * speed * delta)
	if captured and Input.is_action_just_pressed("jump") and is_on_floor() and not downed and not dead:
		velocity.y = JUMP_VELOCITY
	var falling_speed := -velocity.y
	move_and_slide()
	if is_on_floor() and not was_on_floor:
		land_dip = clampf(falling_speed * 0.012, 0.02, 0.09)
	was_on_floor = is_on_floor()
	if global_position.y < -20.0:
		teleport(Vector3(0, 1, 3))

	var eye_height := 0.55 if (downed or dead) else 1.6
	head.position.y = lerpf(head.position.y, eye_height, 8.0 * delta)
	bob_time += delta * Vector2(velocity.x, velocity.z).length() * 1.6

	if downed and current_weapon != "pistol":
		_switch("pistol")
	_handle_gun(delta, downed, dead, captured)
	net_pos = global_position
	net_rot = rotation.y
	net_pitch = head.rotation.x


func _handle_gun(delta: float, downed: bool, dead: bool, captured: bool) -> void:
	cooldown -= delta
	melee_cooldown -= delta
	grenade_cooldown -= delta
	if reload_left > 0.0:
		reload_left -= delta
		if reload_left <= 0.0:
			_finish_reload()
	if dead or not captured:
		return
	var d = Weapons.DATA[current_weapon]
	var wants_to_fire: bool
	if d["auto"]:
		wants_to_fire = Input.is_action_pressed("shoot")
	else:
		wants_to_fire = Input.is_action_just_pressed("shoot")
	if not wants_to_fire or cooldown > 0.0 or reload_left > 0.0 or melee_left > 0.0:
		return
	var a = ammo[current_weapon]
	if a["mag"] <= 0:
		if a["reserve"] <= 0:
			if Input.is_action_just_pressed("shoot"):
				Sound.play("dry_fire", -6.0)
		else:
			_start_reload()
		return
	a["mag"] -= 1
	cooldown = d["rate"] * (0.75 if _has_perk("rapid_fire") else 1.0)
	if d["recoil"] > 0.05:
		add_shake(0.35)
	var origin := camera.global_position
	var aim := -camera.global_transform.basis.z
	var aiming := aim_amount > 0.6
	main.director.request_shoot.rpc_id(1, origin, aim, current_weapon, aiming)
	Sound.play("shot_" + current_weapon, -4.0, 0.03)
	var recoil_mult := 0.6 if aiming else 1.0
	head.rotation.x = clampf(head.rotation.x + d["recoil"] * recoil_mult, -1.5, 1.5)
	rotate_y(randf_range(-1.0, 1.0) * d["recoil"] * 0.3 * recoil_mult)
	kick_z += 0.03 + d["recoil"] * 0.6
	kick_rot += 0.04 + d["recoil"] * 2.0
	if current_weapon == "shotgun":
		pump_left = 0.75
	flash()
	if a["mag"] == 0:
		_start_reload()


func _start_reload() -> void:
	var d = Weapons.DATA[current_weapon]
	var a = ammo[current_weapon]
	if reload_left > 0.0 or a["mag"] >= _mag_size(current_weapon) or a["reserve"] <= 0:
		return
	reload_left = d["reload"] * Profile.reload_mult() * Profile.gun_reload_mult(current_weapon)
	if _has_perk("quick_hands"):
		reload_left *= 0.5
	reload_total = reload_left
	Sound.play("reload", -8.0, 0.0)


func _finish_reload() -> void:
	reload_left = 0.0
	var a = ammo[current_weapon]
	var take: int = mini(_mag_size(current_weapon) - a["mag"], a["reserve"])
	a["mag"] += take
	a["reserve"] -= take


# ---------------------------------------------------------------- visuals

func _process(delta: float) -> void:
	if shown_weapon != current_weapon:
		_update_gun_model()
	flash_left -= delta
	_update_flash()
	if is_local:
		_animate_gun(delta)
	else:
		_glide_to_network(delta)
	_animate_knife(delta)
	# Screen shake (explosions, big guns)
	shake = maxf(shake - delta * 2.5, 0.0)
	camera.h_offset = randf_range(-1.0, 1.0) * shake * shake * 0.08
	camera.v_offset = randf_range(-1.0, 1.0) * shake * shake * 0.08

	_footsteps(delta)

	if not is_local and main:
		var st: Dictionary = main.director.player_state(peer_id)
		var downed: bool = st.get("downed", false)
		var dead: bool = st.get("dead", false)
		body.visible = not dead
		name_tag.visible = not dead
		name_tag.text = str(st.get("name", "")) + ("  (DOWN!)" if downed else "")
		name_tag.modulate = Color(1, 0.3, 0.3) if downed else Color.WHITE
		body.rotation.x = lerp_angle(body.rotation.x, -PI / 2.0 if downed else 0.0, 6.0 * delta)
		body.position.y = lerpf(body.position.y, 0.4 if downed else 0.0, 6.0 * delta)
		_animate_body(delta)


## Footstep sounds for every survivor, based on how far they moved.
func _footsteps(delta: float) -> void:
	var moved := global_position - last_position
	last_position = global_position
	if delta <= 0.0 or absf(moved.y) > 0.05:
		return
	var speed := Vector2(moved.x, moved.z).length() / delta
	if speed < 1.5 or speed > 20.0:
		return
	step_distance += speed * delta
	if step_distance >= 2.1:
		step_distance = 0.0
		var sound := "footstep_%d" % randi_range(1, 2)
		if is_local:
			Sound.play(sound, -16.0, 0.1)
		else:
			Sound.play_at(sound, global_position, -8.0, 0.1)


func _update_gun_model() -> void:
	shown_weapon = current_weapon
	var d = Weapons.DATA[current_weapon]
	var finish: Color = d["color"]
	var skin_index := int(look.get("gun_skins", {}).get(current_weapon, 0))
	if skin_index > 0 and skin_index < Profile.GUN_SKINS.size():
		finish = Profile.GUN_SKINS[skin_index]["color"]

	# First-person gun with your hands on it
	if gun_model:
		gun_model.queue_free()
	gun_model = _make_gun(current_weapon, finish)
	gun_pivot.add_child(gun_model)
	var mark := gun_model.find_child("Muzzle", true, false) as Node3D
	muzzle.position = mark.position if mark else Vector3(0, 0.04, -0.4)
	ads_pos = Vector3(0, -float(SIGHT_Y.get(current_weapon, 0.08)), -0.34)
	var big := current_weapon in ["shotgun", "magnum", "lmg"]
	fp_flash.scale = Vector3.ONE * (1.5 if big else 1.0)
	raise_left = 0.35
	pump_left = 0.0
	var grip := gun_model.find_child("Foregrip", true, false) as Node3D
	_add_hands(gun_model, grip.position if grip else Vector3(0, -0.05, -0.2))
	_set_view_layer(gun_pivot)

	# The gun other players see in your hand
	if held_gun:
		held_gun.queue_free()
	held_gun = _make_gun(current_weapon, finish)
	held_gun.position = Vector3(0.13, -0.1, -0.34)
	rig["GunAnchor"].add_child(held_gun)
	held_muzzle = held_gun.find_child("Muzzle", true, false) as Node3D
	held_flash = Fx.muzzle_flash()
	if held_muzzle:
		held_muzzle.add_child(held_flash)

## Loads a gun model and paints its "finish" parts in the gun's colour.
func _make_gun(weapon: String, finish: Color) -> Node3D:
	var model: Node3D = GUN_MODELS[weapon].instantiate()
	for mi in model.find_children("*", "MeshInstance3D", true, false):
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		for i in mi.mesh.get_surface_count():
			var m := mi.mesh.surface_get_material(i) as StandardMaterial3D
			if m and m.resource_name.contains("finish"):
				var painted := m.duplicate() as StandardMaterial3D
				painted.albedo_color = finish
				mi.set_surface_override_material(i, painted)
	return model


## Right hand on the grip, left hand under the front of the gun.
func _add_hands(gun: Node3D, foregrip: Vector3) -> void:
	var skin: Color = CharacterModel.SKIN_TONES[int(look.get("skin", 1)) % CharacterModel.SKIN_TONES.size()]
	var sleeve: Color = CharacterModel.SHIRT_COLORS[int(look.get("shirt", 0)) % CharacterModel.SHIRT_COLORS.size()]
	# Right hand wrapped around the grip
	Fx.add_mesh(gun, Fx.box(Vector3(0.06, 0.08, 0.075)), skin, Vector3(0.004, -0.05, 0.02))
	Fx.add_mesh(gun, Fx.box(Vector3(0.022, 0.022, 0.05)), skin, Vector3(-0.024, -0.02, -0.01))
	_limb(gun, Vector3(0.0, -0.06, 0.05), Vector3(0.06, -0.2, 0.4), 0.055, skin)
	_limb(gun, Vector3(0.03, -0.13, 0.22), Vector3(0.1, -0.3, 0.6), 0.075, sleeve)
	# Left hand
	Fx.add_mesh(gun, Fx.box(Vector3(0.07, 0.05, 0.085)), skin, foregrip + Vector3(-0.005, -0.035, 0))
	_limb(gun, foregrip + Vector3(-0.01, -0.05, 0.03), foregrip + Vector3(-0.14, -0.2, 0.28), 0.05, skin)
	_limb(gun, foregrip + Vector3(-0.08, -0.13, 0.17), foregrip + Vector3(-0.25, -0.35, 0.5), 0.07, sleeve)
	for mi in gun.find_children("*", "MeshInstance3D", false, false):
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


## A box stretched from one point to another (an arm piece).
func _limb(parent: Node3D, from: Vector3, to: Vector3, thickness: float, color: Color) -> void:
	var dir := to - from
	var mi := Fx.add_mesh(parent, Fx.box(Vector3(thickness, thickness, dir.length())), color, (from + to) * 0.5)
	mi.basis = Basis.looking_at(dir, Vector3.UP)

## Other players: legs walk, the gun follows where they look, and the hands
## reach for the gun (a simple two-bone arm solver).
func _animate_body(delta: float) -> void:
	var moved := Vector3(global_position.x - body_last_pos.x, 0, global_position.z - body_last_pos.z).length()
	body_last_pos = global_position
	var speed := moved / maxf(delta, 0.001)
	walk_amount = move_toward(walk_amount, clampf(speed / WALK_SPEED, 0.0, 1.3), delta * 5.0)
	walk_phase += delta * (2.0 + speed * 1.4)
	var s := sin(walk_phase)
	var w := minf(walk_amount, 1.0)
	rig["LegL"].rotation.x = s * 0.6 * walk_amount
	rig["LegR"].rotation.x = -s * 0.6 * walk_amount
	rig["ShinL"].rotation.x = -maxf(0.0, -cos(walk_phase)) * 0.9 * w
	rig["ShinR"].rotation.x = -maxf(0.0, cos(walk_phase)) * 0.9 * w
	rig["Hips"].position.y = CharacterModel.HIP_Y - absf(cos(walk_phase)) * 0.035 * w
	var breathe := sin(Time.get_ticks_msec() * 0.002) * 0.015
	var pitch := clampf(head.rotation.x, -1.2, 1.2)
	rig["Spine"].rotation = Vector3(pitch * 0.15 - 0.05 * w + breathe, -s * 0.08 * w, 0)
	rig["Head"].rotation.x = pitch * 0.55
	rig["GunAnchor"].rotation.x = pitch * 0.85
	if held_gun:
		var grip := held_gun.find_child("Foregrip", true, false) as Node3D
		_reach(rig["ArmR"], rig["ForearmR"], held_gun.global_position, Vector3(1, -1, 0.3))
		if grip:
			_reach(rig["ArmL"], rig["ForearmL"], grip.global_position, Vector3(-1, -1, 0.3))


## Points an arm so its hand lands on target (elbow bends toward pole).
func _reach(arm: Node3D, forearm: Node3D, target_global: Vector3, pole: Vector3) -> void:
	var spine := arm.get_parent() as Node3D
	var target: Vector3 = spine.global_transform.affine_inverse() * target_global
	var a := CharacterModel.UPPER_ARM
	var b := CharacterModel.FOREARM
	var d := target - arm.position
	var dist := clampf(d.length(), 0.1, a + b - 0.005)
	var dir := d.normalized()
	var cos_a := clampf((a * a + dist * dist - b * b) / (2.0 * a * dist), -1.0, 1.0)
	var perp := (pole - dir * pole.dot(dir)).normalized()
	var upper := dir * cos_a + perp * sqrt(1.0 - cos_a * cos_a)
	var elbow := arm.position + upper * a
	var fore := (arm.position + dir * dist - elbow).normalized()
	arm.basis = Basis(Quaternion(Vector3.DOWN, upper))
	forearm.basis = arm.basis.inverse() * Basis(Quaternion(Vector3.DOWN, fore))

# ---------------------------------------------------------------- grenades, knife, perks, ammo

func _has_perk(id: String) -> bool:
	return main != null and id in main.director.my_state().get("perks", [])


func _can_act() -> bool:
	var me: Dictionary = main.director.my_state()
	return not me.get("downed", false) and not me.get("dead", false)


func _throw_grenade() -> void:
	if grenade_cooldown > 0.0 or not _can_act():
		return
	if int(main.director.my_state().get("grenades", 0)) <= 0:
		Sound.play("dry_fire", -6.0)
		return
	grenade_cooldown = 0.8
	cooldown = maxf(cooldown, 0.4)
	gun_pivot.position.y -= 0.15
	Sound.play("grenade_throw", -4.0)
	main.director.request_grenade.rpc_id(1, camera.global_position, -camera.global_transform.basis.z)


func _melee() -> void:
	if melee_cooldown > 0.0 or not _can_act():
		return
	melee_cooldown = 0.6
	melee_left = 0.3
	reload_left = 0.0
	Sound.play("knife_swing", -4.0)
	main.director.request_melee.rpc_id(1, camera.global_position, -camera.global_transform.basis.z)


## The knife sweeps across the screen while the gun ducks out of the way.
func _animate_knife(delta: float) -> void:
	melee_left = maxf(melee_left - delta, 0.0)
	knife.visible = melee_left > 0.0
	if knife.visible:
		var t := 1.0 - melee_left / 0.3
		knife.position = Vector3(lerpf(0.32, -0.2, t), lerpf(-0.12, -0.22, t), -0.42 + sin(t * PI) * -0.12)
		knife.rotation = Vector3(-0.3, lerpf(0.9, -0.6, t), lerpf(-0.6, 0.4, t))
		gun_pivot.position.y = lerpf(gun_pivot.position.y, GUN_BASE.y - 0.35, 20.0 * delta)


func add_shake(amount: float) -> void:
	if is_local:
		shake = clampf(maxf(shake, amount), 0.0, 1.2)


## Wall-buy ammo: full magazine and reserve for one gun.
func refill_weapon(weapon: String) -> void:
	if weapon in owned:
		_fill_ammo(weapon)


## Max Ammo power-up: every gun full.
func max_ammo() -> void:
	for w in owned:
		_fill_ammo(w)
	reload_left = 0.0

# ---------------------------------------------------------------- gun feel

func _base_fov() -> float:
	return float(Profile.settings.get("fov", 80.0))


## Called by main.gd when you get hit: the view jolts.
func hurt_kick() -> void:
	if is_local:
		head.rotation.x = clampf(head.rotation.x + randf_range(0.02, 0.05), -1.5, 1.5)
		kick_rot += 0.1


func _update_flash() -> void:
	var on := flash_left > 0.0
	muzzle_light.light_energy = 5.0 if on else 0.0
	for f in [fp_flash, held_flash]:
		if f and is_instance_valid(f):
			if on and not f.visible:
				f.rotation.z = randf() * TAU
			f.visible = on


## Where the first-person gun sits this frame: aiming, bobbing, recoil,
## reloading, switching, the shotgun pump, sway, sprinting and landing.
func _animate_gun(delta: float) -> void:
	aim_amount = move_toward(aim_amount, 1.0 if aim_held else 0.0, delta * 6.0)
	var a := smoothstep(0.0, 1.0, aim_amount)
	var base_fov := _base_fov()
	var zoom := 0.55 if current_weapon in SCOPED else 0.8
	camera.fov = lerpf(base_fov, base_fov * zoom, a)

	var bob := Vector3(sin(bob_time) * 0.015, absf(cos(bob_time)) * 0.015, 0) * (1.0 - a * 0.85)
	var pos: Vector3 = GUN_BASE.lerp(ads_pos, a) + bob
	var rot := Vector3.ZERO

	sprint_amount = move_toward(sprint_amount, 1.0 if sprinting else 0.0, delta * 5.0)
	pos += Vector3(-0.05, -0.06, 0.04) * sprint_amount
	rot += Vector3(-0.25, 0.55, 0.15) * sprint_amount

	if reload_left > 0.0:
		var r := 1.0 - reload_left / maxf(reload_total, 0.01)
		var down := smoothstep(0.0, 0.2, r) * (1.0 - smoothstep(0.75, 0.95, r))
		pos += Vector3(-0.03, -0.09, 0.03) * down
		rot += Vector3(-0.35, 0.15, 0.7) * down
		if current_weapon == "shotgun":
			rot.x += absf(sin(r * PI * 6.0)) * 0.12 * down # shells going in
		else:
			var slap := exp(-pow((r - 0.6) * 25.0, 2.0)) # magazine slapped in
			pos.y += slap * 0.035
			rot.z -= slap * 0.15
		var charge := exp(-pow((r - 0.9) * 25.0, 2.0)) # pull the handle
		pos.z += charge * 0.04

	raise_left = maxf(raise_left - delta, 0.0)
	var raise := pow(raise_left / 0.35, 2.0)
	pos += Vector3(0, -0.25, 0.05) * raise
	rot.x -= 0.9 * raise

	if pump_left > 0.0:
		pump_left -= delta
		var pump := exp(-pow((0.75 - pump_left - 0.55) * 9.0, 2.0))
		pos.z += pump * 0.06
		rot.x += pump * 0.12
		rot.z += pump * 0.08

	kick_rot = lerpf(kick_rot, 0.0, minf(1.0, 12.0 * delta))
	kick_z = lerpf(kick_z, 0.0, minf(1.0, 14.0 * delta))
	pos.z += kick_z
	rot.x += kick_rot * (1.0 - a * 0.5)

	land_dip = lerpf(land_dip, 0.0, minf(1.0, 8.0 * delta))
	pos.y -= land_dip

	sway = sway.lerp(Vector2.ZERO, minf(1.0, 8.0 * delta))
	var sway_amount := 1.0 - a * 0.7
	rot.y += sway.x * sway_amount
	rot.x += sway.y * sway_amount
	pos.x -= sway.x * 0.03 * sway_amount

	var follow := minf(1.0, 20.0 * delta)
	gun_pivot.position = gun_pivot.position.lerp(pos, follow)
	gun_pivot.rotation = gun_pivot.rotation.lerp(rot, follow)


## Other players: glide to where their computer says they are.
func _glide_to_network(delta: float) -> void:
	var t := 1.0 - exp(-15.0 * delta)
	if global_position.distance_to(net_pos) > 4.0:
		global_position = net_pos # teleported
	else:
		global_position = global_position.lerp(net_pos, t)
	rotation.y = lerp_angle(rotation.y, net_rot, t)
	head.rotation.x = lerpf(head.rotation.x, net_pitch, t)