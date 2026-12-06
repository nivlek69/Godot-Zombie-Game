extends Node3D
## The main scene. Builds the map, the menu, the HUD and the multiplayer
## "spawners" (which make players and zombies appear on every computer),
## and hooks the menu buttons up to hosting and joining.
##
## Testing from the command line (after "--"):
##   --host               host straight away
##   --solo=N             play solo straight away with N AI teammates (0-3)
##   --story=N            host story mode from chapter N (1, 2, 3) instead of endless
##   --fast-story         story objectives finish by themselves (testing)
##   --join=ADDRESS       join straight away
##   --name=NAME          your player name
##   --profile=NAME       use a separate save file (so tests don't touch your real one)
##   --menu-tab=N         open a main menu tab (0 Play, 1 Character, 2 Upgrades)
##   --bot                your player shoots the nearest zombie by itself
##   --aim                hold right-click (aim down sights), for screenshots
##   --test-extras        (host) buys doors/guns/perks, uses power-ups, a grenade and the knife
##   --quality=N          graphics quality 0-3 for this run (not saved to the profile)
##   --start-wave=N       endless mode starts at wave N
##   --test-pause         (solo) opens the menu after 8 s and checks the game froze
##   --test-down          (solo) knocks you down after 6 s to test self-revive / AI revives
##   --quit-after=SECONDS close the game automatically
##   --screenshot=FILE    save a picture of the screen just before quitting

const WorldBuilder = preload("res://scripts/world_builder.gd")
const Player = preload("res://scripts/player.gd")
const Zombie = preload("res://scripts/zombie.gd")
const Director = preload("res://scripts/director.gd")
const Hud = preload("res://scripts/hud.gd")
const Menu = preload("res://scripts/menu.gd")
const Fx = preload("res://scripts/fx.gd")
const Weapons = preload("res://scripts/weapons.gd")
const Shop = preload("res://scripts/shop.gd")
const Weather = preload("res://scripts/weather.gd")
const BotBrain = preload("res://scripts/bot_brain.gd")

var world: NavigationRegion3D
var lamps: Array = []
var blinkers: Array = []
var doors := {}
var environment: Environment
var moon: DirectionalLight3D
var weather
var quality_override := -1 # testing only (--quality=N)
var applied_doors := []
var spinners: Array = []
var powerup_markers: Array = []
var spectate_cam: Camera3D
var spectate_index := 0
var test_extras := false
var test_down := false
var test_pause := false
var hold_aim := false
var price_labels: Array = []
## Playing alone, offline (Esc really pauses).
var solo := false
var players_root: Node3D
var zombies_root: Node3D
var effects_root: Node3D
var player_spawner: MultiplayerSpawner
var zombie_spawner: MultiplayerSpawner
var director
var hud
var menu

# Story markers (drawn from the host's state on every computer)
var beacon: Node3D
var item_markers: Array = []

var in_game := false
var menu_open := false
var quit_after := -1.0
var bot := false
var bot_timer := 0.0
var screenshot_path := ""
var time := 0.0
var heartbeat_timer := 0.0


func _ready() -> void:
	var built := WorldBuilder.build(self)
	world = built["region"]
	lamps = built["lamps"]
	blinkers = built["blinkers"]
	doors = built["doors"]
	environment = built["env"]
	moon = built["moon"]
	spinners = built["spinners"]
	price_labels = built["price_labels"]
	spectate_cam = Camera3D.new()
	spectate_cam.fov = 75.0
	add_child(spectate_cam)
	players_root = _make_group_node("Players")
	zombies_root = _make_group_node("Zombies")
	effects_root = _make_group_node("Effects")
	# Pausing (solo) stops the world but not the menus and HUD.
	process_mode = Node.PROCESS_MODE_ALWAYS
	for n in [world, players_root, zombies_root, effects_root]:
		n.process_mode = Node.PROCESS_MODE_PAUSABLE
	_build_beacon()
	weather = Weather.new()
	weather.name = "Weather"
	weather.setup(environment, moon)
	add_child(weather)

	player_spawner = MultiplayerSpawner.new()
	player_spawner.name = "PlayerSpawner"
	add_child(player_spawner)
	player_spawner.spawn_path = NodePath("../Players")
	player_spawner.spawn_function = _spawn_player

	zombie_spawner = MultiplayerSpawner.new()
	zombie_spawner.name = "ZombieSpawner"
	add_child(zombie_spawner)
	zombie_spawner.spawn_path = NodePath("../Zombies")
	zombie_spawner.spawn_function = _spawn_zombie

	director = Director.new()
	director.name = "Director"
	director.main = self
	director.process_mode = Node.PROCESS_MODE_PAUSABLE
	add_child(director)

	hud = Hud.new()
	hud.name = "Hud"
	add_child(hud)
	hud.resume_pressed.connect(func(): _set_menu_open(false))
	hud.leave_pressed.connect(_leave_game)

	menu = Menu.new()
	menu.name = "Menu"
	add_child(menu)
	menu.host_pressed.connect(_on_host_pressed)
	menu.join_pressed.connect(_on_join_pressed)
	menu.solo_pressed.connect(_on_solo_pressed)
	menu.settings_changed.connect(apply_graphics)
	apply_graphics()
	if Network.last_message != "":
		menu.set_status(Network.last_message)
		Network.last_message = ""

	Network.connected.connect(_on_connected)
	Network.connect_failed.connect(_on_connect_failed)
	Network.server_lost.connect(_on_server_lost)
	Profile.leveled_up.connect(_on_level_up)
	Profile.gun_leveled_up.connect(_on_gun_level_up)

	_read_command_line.call_deferred()


func _make_group_node(node_name: String) -> Node3D:
	var n := Node3D.new()
	n.name = node_name
	add_child(n)
	return n


func get_player_node(id: int) -> Node:
	return players_root.get_node_or_null(str(id))


# ================================================================ spawning (runs on every computer)

func _spawn_player(data: Variant) -> Node:
	var p := Player.new()
	p.main = self
	p.setup(data["id"], data["pos"], data.get("look", {}))
	return p


func _spawn_zombie(data: Variant) -> Node:
	var z := Zombie.new()
	z.main = self
	z.setup(data)
	return z


# ================================================================ hosting / joining

func _on_host_pressed(mode: String, chapter: int) -> void:
	var err := Network.host_game()
	if err != OK:
		menu.set_status("Couldn't host (error %d). Is another copy of the game already hosting on this PC?" % err)
		return
	# Work out where zombies can walk.
	world.bake_navigation_mesh(false)
	multiplayer.peer_connected.connect(director.on_peer_connected)
	multiplayer.peer_disconnected.connect(director.on_peer_disconnected)
	director.start_server(mode, chapter)
	director.add_player(1, Profile.server_summary(Weapons.DATA.keys()))
	_enter_game()
	if test_extras:
		get_tree().create_timer(9.0).timeout.connect(director.run_extras_test)
	var ips := Network.local_addresses()
	hud.announce("You're hosting!\nFriends join: %s" % (", ".join(ips) if not ips.is_empty() else "your IP"), 5.0)


## Single player: no network at all. AI teammates join if picked.
func _on_solo_pressed(mode: String, chapter: int, bots: int) -> void:
	solo = true
	world.bake_navigation_mesh(false)
	director.solo = true
	director.start_server(mode, chapter)
	director.add_player(1, Profile.server_summary(Weapons.DATA.keys()))
	for i in clampi(bots, 0, 3):
		director.add_bot(i)
	for item in price_labels:
		var d: Dictionary = item[2]
		var cost: int = director.price(d["cost"])
		item[0].text = WorldBuilder.door_text(d, cost) if item[1] == "door" else WorldBuilder.perk_text(d, cost)
	_enter_game()
	if test_extras:
		get_tree().create_timer(9.0).timeout.connect(director.run_extras_test)
	if test_down:
		get_tree().create_timer(6.0).timeout.connect(director.run_down_test)
	if test_pause:
		get_tree().create_timer(8.0).timeout.connect(_run_pause_test)
	hud.announce("SOLO%s\nDoors and perks are cheaper. You can get back up 3 times." % (
		"" if bots == 0 else " with %d AI teammate%s" % [bots, "" if bots == 1 else "s"]), 5.0)


## The brain driving AI teammate id, or null.
func get_bot_brain(id: int):
	var node = get_player_node(id)
	return node.get_node_or_null("BotBrain") if node else null


## Puts an AI teammate in the world (solo only; no network).
func add_bot(id: int, index: int, pos: Vector3, look: Dictionary, weapon: String) -> void:
	var p := Player.new()
	p.main = self
	p.setup(id, pos, look, true)
	players_root.add_child(p)
	var brain := BotBrain.new()
	brain.name = "BotBrain"
	brain.setup(self, p, id, weapon, index)
	p.add_child(brain)


func _on_join_pressed(address: String) -> void:
	var err := Network.join_game(address)
	if err != OK:
		menu.set_status("Couldn't start connecting (error %d)." % err)
		return
	menu.set_status("Connecting to %s ..." % address)


func _on_connected() -> void:
	director.register_player.rpc_id(1, Profile.server_summary(Weapons.DATA.keys()))
	_enter_game()
	print("[client] Connected as peer %d." % multiplayer.get_unique_id())


func _on_connect_failed() -> void:
	menu.set_status("Couldn't connect. Check the address, and that the host's game is running.")


func _on_server_lost() -> void:
	Network.last_message = "The host left the game."
	_reload()


func _enter_game() -> void:
	in_game = true
	menu.visible = false
	hud.visible = true
	get_viewport().gui_release_focus()
	_set_menu_open(false)


func _leave_game() -> void:
	Network.leave()
	_reload()


func _reload() -> void:
	get_tree().paused = false
	Profile.save_profile()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	get_tree().reload_current_scene()


func _set_menu_open(open: bool) -> void:
	menu_open = open
	var info := ""
	if multiplayer.is_server() and director.active:
		var ips := Network.local_addresses()
		info = "You are the host.\nFriends on your network join with: %s\nPort: %d" % [", ".join(ips), Network.DEFAULT_PORT]
	if solo:
		get_tree().paused = open
		info = "Paused."
	hud.show_pause(open, info, solo)
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if open else Input.MOUSE_MODE_CAPTURED


# ================================================================ input, HUD, ambience

func _unhandled_input(event: InputEvent) -> void:
	if not in_game:
		return
	if event.is_action_pressed("shoot") and director.my_state().get("dead", false):
		spectate_index += 1
	if event.is_action_pressed("menu"):
		_set_menu_open(not menu_open)
	elif event.is_action_pressed("scoreboard"):
		hud.show_scoreboard(true)
	elif event.is_action_released("scoreboard"):
		hud.show_scoreboard(false)
	elif event is InputEventMouseButton and event.pressed and not menu_open \
			and Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _process(delta: float) -> void:
	time += delta
	if quit_after > 0.0 and time > quit_after:
		_print_test_summary()
		print("[fps] %d" % Engine.get_frames_per_second())
		if screenshot_path != "":
			get_viewport().get_texture().get_image().save_png(screenshot_path)
		Profile.save_profile()
		get_tree().quit()
	_animate_props()
	_update_story_markers()
	_update_powerup_markers()
	_update_music(delta)
	if in_game:
		_sync_doors()
		_update_spectator(delta)
		_update_hud()
		if bot:
			_bot_shoot(delta)
		if hold_aim:
			Input.action_press("aim")


func _update_hud() -> void:
	var my_id := multiplayer.get_unique_id()
	var me: Dictionary = director.player_state(my_id)
	var player = get_player_node(my_id)
	var gun: Dictionary = {}
	if player:
		gun = player.hud_info()
	var prompt := ""
	if player and not me.is_empty() and not me.get("downed", false) and not me.get("dead", false):
		var ps: Dictionary = director.state.get("players", {})
		for id in ps:
			if id == my_id or not ps[id]["downed"]:
				continue
			var other = get_player_node(id)
			if other and other.global_position.distance_to(player.global_position) <= director.REVIVE_RANGE:
				prompt = "Hold [E] to revive %s" % ps[id]["name"]
				if ps[id]["revive"] > 0.0:
					prompt = "Reviving %s... %d%%" % [ps[id]["name"], int(ps[id]["revive"] * 100.0)]
				break
		if prompt == "" and player.global_position.distance_to(WorldBuilder.CRATE_POS) <= director.CRATE_RANGE:
			prompt = "Press [E]: Mystery Crate, random gun (%d points)" % director.CRATE_COST
		if prompt == "":
			prompt = _shop_prompt(player, me)
	hud.update_game(director.state, me, gun, prompt)


## Music gets intense while zombies are around, and a heartbeat plays while you're down.
func _update_music(delta: float) -> void:
	if not in_game:
		Sound.set_intensity(0.0)
		return
	var s: Dictionary = director.state
	var level := clampf(float(s.get("zombies_left", 0)) / 8.0, 0.0, 1.0)
	if s.get("break_left", 0.0) > 0.0 or s.get("game_over", false):
		level = 0.0
	if s.has("boss"):
		level = 1.0
	Sound.set_intensity(level)
	var me: Dictionary = director.my_state()
	heartbeat_timer -= delta
	if me.get("downed", false) and heartbeat_timer <= 0.0:
		heartbeat_timer = 0.9
		Sound.play("heartbeat", -2.0, 0.0)


func _animate_props() -> void:
	for i in lamps.size():
		var light: OmniLight3D = lamps[i]
		var energy := 2.0 + sin(time * 2.0 + i) * 0.15
		# Some lamps are faulty and stutter every few seconds.
		if i % 3 == 1 and fmod(time + i * 1.7, 6.0) < 0.5:
			energy = 0.2 if sin(time * 60.0 + i) > 0.0 else 1.8
		light.light_energy = energy
	for b in blinkers:
		b.visible = fmod(time, 1.2) < 0.7
	for g in spinners:
		g.rotation.y = time * 1.2
		g.position.y = 1.0 + sin(time * 2.0) * 0.05


# ================================================================ story markers

func _build_beacon() -> void:
	beacon = Node3D.new()
	beacon.visible = false
	add_child(beacon)
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = Color(1.0, 0.85, 0.3, 0.18)
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	var column := MeshInstance3D.new()
	column.mesh = Fx.cylinder(0.35, 40.0)
	column.material_override = mat
	column.position.y = 20.0
	column.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	beacon.add_child(column)
	var ring := MeshInstance3D.new()
	ring.name = "Ring"
	ring.mesh = Fx.cylinder(1.0, 0.04)
	ring.material_override = mat
	ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	beacon.add_child(ring)


## Shows a light beam on the current story objective and glowing pickups
## for "collect" objectives.
func _update_story_markers() -> void:
	var s: Dictionary = director.state
	beacon.visible = s.has("obj_pos")
	if beacon.visible:
		beacon.position = s["obj_pos"]
		var r: float = s.get("obj_radius", 3.0)
		beacon.get_node("Ring").scale = Vector3(r, 1, r)
	var items: Array = s.get("items", [])
	while item_markers.size() < items.size():
		var marker := Node3D.new()
		Fx.add_mesh(marker, Fx.box(Vector3(0.4, 0.4, 0.4)), Color(1.0, 0.75, 0.2), Vector3(0, 0.5, 0), true)
		var light := OmniLight3D.new()
		light.light_color = Color(1.0, 0.75, 0.2)
		light.omni_range = 4.0
		light.position.y = 1.0
		marker.add_child(light)
		add_child(marker)
		item_markers.append(marker)
	for i in item_markers.size():
		var marker: Node3D = item_markers[i]
		marker.visible = i < items.size()
		if marker.visible:
			marker.position = items[i] + Vector3(0, sin(time * 3.0 + i) * 0.1, 0)
			marker.rotation.y = time * 1.5


# ================================================================ messages from the host

func on_client_event(kind: String, value) -> void:
	var me = get_player_node(multiplayer.get_unique_id())
	match kind:
		"announce":
			if value is Dictionary:
				hud.announce(str(value["text"]), float(value["seconds"]))
			else:
				hud.announce(str(value))
		"objective":
			hud.announce("NEW OBJECTIVE\n%s" % value, 3.0)
			Sound.play("objective", -4.0, 0.0)
		"sound":
			Sound.play(str(value), -2.0, 0.0)
		"dialogue":
			hud.queue_dialogue(value)
		"xp":
			Profile.add_xp(int(value["amount"]))
			if str(value["weapon"]) != "":
				Profile.add_gun_xp(value["weapon"], int(value["amount"]))
			hud.show_xp(int(value["amount"]))
		"chapter_done":
			Profile.complete_chapter(int(value))
		"hurt":
			hud.flash_damage()
			Sound.play("hurt", -3.0)
			if me:
				me.add_shake(0.5)
				me.hurt_kick()
		"hitmarker":
			hud.show_hitmarker(value == 2)
			Sound.play("killmarker" if value == 2 else "hitmarker", -10.0)
		"crate":
			Sound.play("crate", -2.0, 0.0)
			if me:
				me.add_weapon(value)
		"refill":
			if me:
				me.refill_reserves()
		"teleport":
			if me:
				me.teleport(value)
		"reset":
			if me:
				me.reset_loadout()
		"game_over":
			Profile.record_wave(int(value))
		"give_weapon":
			if me:
				me.add_weapon(value)
		"ammo":
			if me:
				me.refill_weapon(value)
		"max_ammo":
			if me:
				me.max_ammo()
		"sound3d":
			Sound.play_at(str(value["name"]), value["pos"], 2.0, 0.0)
		"nuke":
			hud.flash_white()
			Sound.play("explosion", 0.0, 0.0)
			if me:
				me.add_shake(1.0)


func _on_level_up(new_level: int) -> void:
	Sound.play("levelup", -2.0, 0.0)
	hud.announce("LEVEL UP!  Level %d\n+1 skill point (spend it in the main menu)" % new_level, 4.0)


func _on_gun_level_up(weapon: String, new_level: int) -> void:
	Sound.play("pickup", -4.0, 0.0)
	hud.announce("%s reached level %d!" % [Weapons.DATA[weapon]["name"], new_level], 3.0)


func on_fx_shot(shooter_id: int, weapon: String, origin: Vector3, ends: PackedVector3Array, kinds: PackedInt32Array) -> void:
	var from := origin + Vector3(0, -0.15, 0)
	var shooter = get_player_node(shooter_id)
	if shooter:
		from = shooter.muzzle_position()
		if shooter_id != multiplayer.get_unique_id():
			shooter.flash()
			Sound.play_at("shot_" + weapon, from, 2.0, 0.04)
	var played_impact := false
	for i in ends.size():
		if kinds[i] == 2:
			Sound.play_at("zombie_die", ends[i], -2.0, 0.1)
		elif kinds[i] == 1 and not played_impact:
			Sound.play_at("hit_flesh", ends[i], -6.0, 0.1)
			played_impact = true
		elif i == 0:
			Sound.play_at("hit_wall", ends[i], -14.0, 0.2)
	for i in ends.size():
		var dir := (ends[i] - origin).normalized()
		Fx.tracer(effects_root, from, ends[i])
		Fx.impact(effects_root, ends[i], kinds[i], dir)
		if kinds[i] == 1:
			_flinch_zombie_near(ends[i], dir)


## Makes the zombie that was hit jerk back (on every computer).
func _flinch_zombie_near(pos: Vector3, dir: Vector3) -> void:
	for z in zombies_root.get_children():
		var center: Vector3 = z.global_position + Vector3(0, 0.9 * z.size, 0)
		if center.distance_to(pos) < 1.3 * z.size:
			z.hit_react(dir)
			return


# ================================================================ command line (for testing)

func _read_command_line() -> void:
	var action := ""
	var address := ""
	var mode := "endless"
	var chapter := 0
	var solo_bots := 0
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--name="):
			Profile.set_player_name(arg.get_slice("=", 1))
		elif arg.begins_with("--quit-after="):
			quit_after = arg.get_slice("=", 1).to_float()
		elif arg.begins_with("--screenshot="):
			screenshot_path = arg.get_slice("=", 1)
		elif arg.begins_with("--quality="):
			quality_override = arg.get_slice("=", 1).to_int()
			apply_graphics()
		elif arg.begins_with("--story="):
			mode = "story"
			chapter = arg.get_slice("=", 1).to_int() - 1
		elif arg.begins_with("--menu-tab="):
			menu.tabs.current_tab = arg.get_slice("=", 1).to_int()
		elif arg.begins_with("--start-wave="):
			director.debug_start_wave = arg.get_slice("=", 1).to_int()
		elif arg == "--fast-story":
			director.debug_fast_story = true
		elif arg == "--bot":
			bot = true
		elif arg.begins_with("--solo"):
			action = "solo"
			if arg.contains("="):
				solo_bots = arg.get_slice("=", 1).to_int()
		elif arg == "--aim":
			hold_aim = true
		elif arg == "--test-extras":
			test_extras = true
		elif arg == "--test-down":
			test_down = true
		elif arg == "--test-pause":
			test_pause = true
		elif arg == "--host":
			action = "host"
		elif arg.begins_with("--join="):
			action = "join"
			address = arg.get_slice("=", 1)
	if action == "host":
		_on_host_pressed(mode, chapter)
	elif action == "solo":
		_on_solo_pressed(mode, chapter, solo_bots)
	elif action == "join":
		_on_join_pressed(address)


## Test helper (--test-pause): opens the menu in solo and checks nothing moves.
func _run_pause_test() -> void:
	var before := _zombie_spots()
	_set_menu_open(true)
	await get_tree().create_timer(2.0, true).timeout
	var during := _zombie_spots()
	print("[test] paused=%s zombies=%d frozen=%s" % [get_tree().paused, before.size(), before == during or during.is_empty()])
	_set_menu_open(false)
	await get_tree().create_timer(2.0).timeout
	print("[test] unpaused=%s moved=%s" % [not get_tree().paused, _zombie_spots() != during])


func _zombie_spots() -> Array:
	var out := []
	for z in zombies_root.get_children():
		out.append(z.global_position.snapped(Vector3.ONE * 0.01))
	return out

## Test helper: aim at the nearest zombie and fire the pistol.
func _bot_shoot(delta: float) -> void:
	bot_timer -= delta
	var me = get_player_node(multiplayer.get_unique_id())
	if me == null or bot_timer > 0.0:
		return
	bot_timer = 0.25
	var eye: Vector3 = me.global_position + Vector3(0, 1.6, 0)
	var best = null
	for z in zombies_root.get_children():
		if z.age > 1.5 and (best == null or z.global_position.distance_to(eye) < best.global_position.distance_to(eye)):
			best = z
	if best:
		var target: Vector3 = best.global_position + Vector3(0, 1.2, 0)
		director.request_shoot.rpc_id(1, eye, (target - eye).normalized(), "pistol", false)


func _print_test_summary() -> void:
	var s: Dictionary = director.state
	var ps: Dictionary = s.get("players", {})
	print("[summary] peer=%d mode=%s wave=%s chapter=%s objective='%s' zombie_nodes=%d player_nodes=%d" % [
		multiplayer.get_unique_id(), s.get("mode", "?"), s.get("wave", "-"), s.get("chapter", "-"),
		s.get("objective", ""), zombies_root.get_child_count(), players_root.get_child_count()])
	for id in ps:
		print("[summary]   %s: hp=%d/%d points=%d kills=%d downed=%s" % [
			ps[id]["name"], ps[id]["hp"], ps[id]["max_hp"], ps[id]["points"], ps[id]["kills"], ps[id]["downed"]])
	print("[summary] profile: level=%d xp=%d skill_points=%d pistol_lv=%d story_done=%d" % [
		Profile.level, Profile.xp, Profile.skill_points, Profile.gun_level("pistol"), Profile.story_done])


# ================================================================ shop, doors, power-ups

## Opens/closes doors on this computer to match the host.
func apply_doors(open_ids: Array) -> void:
	applied_doors = open_ids.duplicate()
	for id in doors:
		var door: StaticBody3D = doors[id]
		var open: bool = id in open_ids
		door.visible = not open
		door.collision_layer = 0 if open else 1
		for c in door.get_children():
			if c is CollisionShape3D:
				c.disabled = open


func _sync_doors() -> void:
	var wanted: Array = director.state.get("doors", [])
	if wanted != applied_doors:
		apply_doors(wanted)


func _shop_prompt(player, me: Dictionary) -> String:
	var item := Shop.nearest(player.global_position, applied_doors)
	if item.is_empty():
		return ""
	var d: Dictionary = item["data"]
	match item["kind"]:
		"door":
			return "Press [E]: Open the %s (%d points)" % [d["name"], director.price(d["cost"])]
		"wallbuy":
			var gun_name: String = Weapons.DATA[d["weapon"]]["name"]
			if d["weapon"] in player.owned:
				return "Press [E]: Ammo for %s (%d points)" % [gun_name, d["ammo_cost"]]
			return "Press [E]: Buy %s (%d points)" % [gun_name, d["cost"]]
		"perk":
			if d["id"] in me.get("perks", []):
				return "You have %s" % d["name"]
			return "Press [E]: %s perk, %s (%d points)" % [d["name"], d["info"], director.price(d["cost"])]
	return ""


func _update_powerup_markers() -> void:
	var list: Array = director.state.get("powerups", [])
	while powerup_markers.size() < list.size():
		var marker := Node3D.new()
		var shape := MeshInstance3D.new()
		shape.name = "Shape"
		shape.mesh = Fx.box(Vector3(0.45, 0.45, 0.45))
		shape.position.y = 0.8
		marker.add_child(shape)
		var light := OmniLight3D.new()
		light.name = "Light"
		light.omni_range = 4.0
		light.light_energy = 2.0
		light.position.y = 1.0
		marker.add_child(light)
		var label := Label3D.new()
		label.name = "Label"
		label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		label.font_size = 40
		label.outline_size = 10
		label.pixel_size = 0.006
		label.position.y = 1.45
		marker.add_child(label)
		add_child(marker)
		powerup_markers.append(marker)
	for i in powerup_markers.size():
		var marker: Node3D = powerup_markers[i]
		marker.visible = i < list.size()
		if not marker.visible:
			continue
		var info: Dictionary = Shop.POWERUPS[list[i][0]]
		var col: Color = info["color"]
		var shape: MeshInstance3D = marker.get_node("Shape")
		if marker.get_meta("kind", "") != list[i][0]:
			marker.set_meta("kind", list[i][0])
			var mat := StandardMaterial3D.new()
			mat.albedo_color = col
			mat.emission_enabled = true
			mat.emission = col
			mat.emission_energy_multiplier = 3.0
			shape.material_override = mat
			marker.get_node("Light").light_color = col
			marker.get_node("Label").text = info["name"]
			marker.get_node("Label").modulate = col
		marker.position = list[i][1]
		shape.rotation = Vector3(time * 1.3, time * 2.0, 0)
		shape.position.y = 0.8 + sin(time * 3.0 + i) * 0.12


# ================================================================ spectating

## When you've bled out, watch a teammate who's still standing.
func _update_spectator(delta: float) -> void:
	var me: Dictionary = director.my_state()
	var mine = get_player_node(multiplayer.get_unique_id())
	var watch = null
	if me.get("dead", false):
		var alive := []
		var ps: Dictionary = director.state.get("players", {})
		for id in ps:
			if id != multiplayer.get_unique_id() and not ps[id]["dead"]:
				var node = get_player_node(id)
				if node:
					alive.append(node)
		if not alive.is_empty():
			watch = alive[spectate_index % alive.size()]
	if watch == null:
		hud.spectating = ""
		if spectate_cam.current and mine:
			mine.camera.current = true
		return
	hud.spectating = str(director.player_state(watch.peer_id).get("name", ""))
	var behind: Vector3 = watch.global_transform.basis.z * 3.2 + Vector3(0, 2.3, 0)
	var want: Vector3 = watch.global_position + behind
	if not spectate_cam.current:
		spectate_cam.global_position = want
		spectate_cam.current = true
	spectate_cam.global_position = spectate_cam.global_position.lerp(want, clampf(delta * 6.0, 0.0, 1.0))
	spectate_cam.look_at(watch.global_position + Vector3(0, 1.5, 0))


# ================================================================ grenades, explosions, knife

func on_fx_grenade(thrower_id: int, path: PackedVector3Array, fuse: float) -> void:
	if path.size() < 2:
		return
	var nade := Node3D.new()
	Fx.add_mesh(nade, Fx.sphere(0.07), Color(0.2, 0.28, 0.15), Vector3.ZERO)
	Fx.add_mesh(nade, Fx.box(Vector3(0.03, 0.05, 0.03)), Color(0.5, 0.5, 0.5), Vector3(0, 0.08, 0))
	Fx.add_mesh(nade, Fx.sphere(0.015), Color(1.0, 0.2, 0.1), Vector3(0.03, 0.09, 0), true)
	effects_root.add_child(nade)
	nade.position = path[0]
	if thrower_id != multiplayer.get_unique_id():
		Sound.play_at("grenade_throw", path[0], -2.0)
	var tw := create_tween()
	tw.tween_method(func(t: float):
		var f := t * (path.size() - 1)
		var i := mini(int(f), path.size() - 2)
		nade.position = path[i].lerp(path[i + 1], f - i)
		nade.rotation.x = t * 20.0
		, 0.0, 1.0, fuse)
	tw.tween_callback(nade.queue_free)


func on_fx_explosion(pos: Vector3) -> void:
	Sound.play_at("explosion", pos, 8.0, 0.05)
	var ball := Fx.add_mesh(effects_root, Fx.sphere(1.0), Color(1.0, 0.55, 0.15), pos, true)
	ball.scale = Vector3.ONE * 0.3
	var light := OmniLight3D.new()
	light.light_color = Color(1.0, 0.6, 0.25)
	light.light_energy = 12.0
	light.omni_range = 14.0
	light.position = pos + Vector3(0, 0.5, 0)
	effects_root.add_child(light)
	var tw := create_tween().set_parallel(true)
	tw.tween_property(ball, "scale", Vector3.ONE * 3.0, 0.35).set_ease(Tween.EASE_OUT)
	tw.tween_property(ball, "transparency", 1.0, 0.45)
	tw.tween_property(light, "light_energy", 0.0, 0.6)
	tw.chain().tween_callback(ball.queue_free)
	tw.chain().tween_callback(light.queue_free)
	for i in 8:
		Fx.impact(effects_root, pos + Vector3(randf_range(-1.5, 1.5), randf_range(0, 1), randf_range(-1.5, 1.5)), 0)
	var me = get_player_node(multiplayer.get_unique_id())
	if me:
		var d: float = me.global_position.distance_to(pos)
		me.add_shake(clampf(1.2 - d / 15.0, 0.0, 1.0))


func on_fx_melee(attacker_id: int, hit: bool, pos: Vector3) -> void:
	var attacker = get_player_node(attacker_id)
	if attacker and attacker_id != multiplayer.get_unique_id():
		Sound.play_at("knife_swing", attacker.global_position + Vector3(0, 1.4, 0), -4.0)
	if hit:
		Sound.play_at("knife_hit", pos, 0.0, 0.1)
		Fx.impact(effects_root, pos, 1)

# ================================================================ graphics quality

## Low / Medium / High from the Settings tab.
## The graphics quality in use: 0 = low ... 3 = ultra.
func graphics_quality() -> int:
	return int(Profile.settings.get("quality", 2.0)) if quality_override < 0 else quality_override


func apply_graphics() -> void:
	# 0 = low, 1 = medium, 2 = high, 3 = ultra
	var q := graphics_quality()
	for light in lamps:
		light.shadow_enabled = q >= 2
		light.light_size = 0.12 if q >= 2 else 0.0
	moon.shadow_enabled = q >= 1
	var env := environment
	env.glow_enabled = q >= 1
	env.volumetric_fog_enabled = q >= 1          # light beams and halos in the fog
	env.fog_density = 0.035 if q == 0 else 0.016 # volumetric fog adds the rest
	env.ssao_enabled = q >= 1                    # soft shadows in corners and under things
	env.ssr_enabled = q >= 2                     # reflections in puddles
	env.ssil_enabled = q >= 2                    # light bouncing off nearby surfaces
	env.sdfgi_enabled = q >= 3                   # light bouncing around the whole town
	if weather:
		weather.apply(q, float(Profile.settings.get("rain", 1.0)) > 0.5)
	var vp := get_viewport()
	vp.scaling_3d_scale = 0.75 if q == 0 else 1.0
	vp.use_taa = q >= 2                          # smooth edges, and steadier fog and reflections
	vp.msaa_3d = Viewport.MSAA_2X if q >= 3 else Viewport.MSAA_DISABLED
	vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_FXAA if q == 1 else Viewport.SCREEN_SPACE_AA_DISABLED
	for p in players_root.get_children():
		if p.has_method("apply_graphics"):
			p.apply_graphics(q)