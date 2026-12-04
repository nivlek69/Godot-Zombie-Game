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
const GUN_BASE := Vector3(0.22, -0.2, -0.45)

var main
var peer_id := 1
var look := {}
## Synced so everyone can see which gun you're holding.
var current_weapon := "pistol"

var head: Node3D
var camera: Camera3D
var gun_pivot: Node3D
var gun_mesh: MeshInstance3D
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


## Called right after creation, on every computer, before the player
## enters the scene.
func setup(id: int, pos: Vector3, player_look: Dictionary) -> void:
	peer_id = id
	look = player_look
	name = str(id)
	position = pos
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
	gun_pivot = Node3D.new()
	gun_pivot.position = GUN_BASE
	camera.add_child(gun_pivot)
	gun_mesh = MeshInstance3D.new()
	gun_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	gun_pivot.add_child(gun_mesh)
	muzzle = Node3D.new()
	gun_pivot.add_child(muzzle)
	muzzle_light = OmniLight3D.new()
	muzzle_light.light_color = Color(1.0, 0.8, 0.4)
	muzzle_light.omni_range = 7.0
	muzzle_light.light_energy = 0.0
	muzzle.add_child(muzzle_light)

	# What gets sent to everyone else
	var sync := MultiplayerSynchronizer.new()
	sync.name = "Sync"
	var config := SceneReplicationConfig.new()
	for path in [".:position", ".:rotation", "Head:rotation", ".:current_weapon"]:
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
	body.visible = not is_local
	name_tag.visible = not is_local
	reset_loadout()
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


func teleport(pos: Vector3) -> void:
	global_position = pos
	velocity = Vector3.ZERO


func muzzle_position() -> Vector3:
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
	var speed := WALK_SPEED * Profile.speed_mult()
	if downed:
		speed = CRAWL_SPEED
	elif Input.is_action_pressed("sprint") and input.y < 0:
		speed = SPRINT_SPEED * Profile.speed_mult()
	var accel := 10.0 if is_on_floor() else 2.5
	velocity.x = move_toward(velocity.x, direction.x * speed, accel * speed * delta)
	velocity.z = move_toward(velocity.z, direction.z * speed, accel * speed * delta)
	if captured and Input.is_action_just_pressed("jump") and is_on_floor() and not downed and not dead:
		velocity.y = JUMP_VELOCITY
	move_and_slide()
	if global_position.y < -20.0:
		teleport(Vector3(0, 1, 3))

	var eye_height := 0.55 if (downed or dead) else 1.6
	head.position.y = lerpf(head.position.y, eye_height, 8.0 * delta)
	bob_time += delta * Vector2(velocity.x, velocity.z).length() * 1.6

	if downed and current_weapon != "pistol":
		_switch("pistol")
	_handle_gun(delta, downed, dead, captured)


func _handle_gun(delta: float, downed: bool, dead: bool, captured: bool) -> void:
	cooldown -= delta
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
	if not wants_to_fire or cooldown > 0.0 or reload_left > 0.0:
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
	cooldown = d["rate"]
	var origin := camera.global_position
	var aim := -camera.global_transform.basis.z
	main.director.request_shoot.rpc_id(1, origin, aim, current_weapon)
	Sound.play("shot_" + current_weapon, -4.0, 0.03)
	head.rotation.x = clampf(head.rotation.x + d["recoil"], -1.5, 1.5)
	rotate_y(randf_range(-1.0, 1.0) * d["recoil"] * 0.3)
	gun_pivot.position.z += 0.07
	flash()
	if a["mag"] == 0:
		_start_reload()


func _start_reload() -> void:
	var d = Weapons.DATA[current_weapon]
	var a = ammo[current_weapon]
	if reload_left > 0.0 or a["mag"] >= _mag_size(current_weapon) or a["reserve"] <= 0:
		return
	reload_left = d["reload"] * Profile.reload_mult() * Profile.gun_reload_mult(current_weapon)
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
	muzzle_light.light_energy = 5.0 if flash_left > 0.0 else 0.0

	var bob := Vector3(sin(bob_time) * 0.015, absf(cos(bob_time)) * 0.015, 0)
	gun_pivot.position = gun_pivot.position.lerp(GUN_BASE + bob, 12.0 * delta)
	var gun_tilt := -0.9 if reload_left > 0.0 else 0.0
	gun_pivot.rotation.x = lerpf(gun_pivot.rotation.x, gun_tilt, 10.0 * delta)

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
	var size: Vector3 = d["size"]
	var mesh := Fx.box(size)
	var mat := StandardMaterial3D.new()
	mat.albedo_color = d["color"]
	var skin_index := int(look.get("gun_skins", {}).get(current_weapon, 0))
	if skin_index > 0 and skin_index < Profile.GUN_SKINS.size():
		mat.albedo_color = Profile.GUN_SKINS[skin_index]["color"]
	mat.metallic = 0.5
	mat.roughness = 0.45
	gun_mesh.mesh = mesh
	gun_mesh.material_override = mat
	gun_mesh.position = Vector3(0, 0, -size.z * 0.5 + 0.1)
	muzzle.position = Vector3(0, 0.03, -size.z + 0.05)
