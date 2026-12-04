extends Node3D
## The main scene. Builds the map, the menu, the HUD and the multiplayer
## "spawners" (which make players and zombies appear on every computer),
## and hooks the menu buttons up to hosting and joining.
##
## Testing from the command line (after "--"):
##   --host               host straight away
##   --story=N            host story mode from chapter N (1, 2, 3) instead of endless
##   --fast-story         story objectives finish by themselves (testing)
##   --join=ADDRESS       join straight away
##   --name=NAME          your player name
##   --profile=NAME       use a separate save file (so tests don't touch your real one)
##   --menu-tab=N         open a main menu tab (0 Play, 1 Character, 2 Upgrades)
##   --bot                your player shoots the nearest zombie by itself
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

var world: NavigationRegion3D
var lamps: Array = []
var blinkers: Array = []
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
	players_root = _make_group_node("Players")
	zombies_root = _make_group_node("Zombies")
	effects_root = _make_group_node("Effects")
	_build_beacon()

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
	var ips := Network.local_addresses()
	hud.announce("You're hosting!\nFriends join: %s" % (", ".join(ips) if not ips.is_empty() else "your IP"), 5.0)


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
	Profile.save_profile()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	get_tree().reload_current_scene()


func _set_menu_open(open: bool) -> void:
	menu_open = open
	var info := ""
	if multiplayer.is_server() and director.active:
		var ips := Network.local_addresses()
		info = "You are the host.\nFriends on your network join with: %s\nPort: %d" % [", ".join(ips), Network.DEFAULT_PORT]
	hud.show_pause(open, info)
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if open else Input.MOUSE_MODE_CAPTURED


# ================================================================ input, HUD, ambience

func _unhandled_input(event: InputEvent) -> void:
	if not in_game:
		return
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
		if screenshot_path != "":
			get_viewport().get_texture().get_image().save_png(screenshot_path)
		Profile.save_profile()
		get_tree().quit()
	_animate_props()
	_update_story_markers()
	_update_music(delta)
	if in_game:
		_update_hud()
		if bot:
			_bot_shoot(delta)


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
		Fx.tracer(effects_root, from, ends[i])
		Fx.impact(effects_root, ends[i], kinds[i])


# ================================================================ command line (for testing)

func _read_command_line() -> void:
	var action := ""
	var address := ""
	var mode := "endless"
	var chapter := 0
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--name="):
			Profile.set_player_name(arg.get_slice("=", 1))
		elif arg.begins_with("--quit-after="):
			quit_after = arg.get_slice("=", 1).to_float()
		elif arg.begins_with("--screenshot="):
			screenshot_path = arg.get_slice("=", 1)
		elif arg.begins_with("--story="):
			mode = "story"
			chapter = arg.get_slice("=", 1).to_int() - 1
		elif arg.begins_with("--menu-tab="):
			menu.tabs.current_tab = arg.get_slice("=", 1).to_int()
		elif arg == "--fast-story":
			director.debug_fast_story = true
		elif arg == "--bot":
			bot = true
		elif arg == "--host":
			action = "host"
		elif arg.begins_with("--join="):
			action = "join"
			address = arg.get_slice("=", 1)
	if action == "host":
		_on_host_pressed(mode, chapter)
	elif action == "join":
		_on_join_pressed(address)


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
		director.request_shoot.rpc_id(1, eye, (target - eye).normalized(), "pistol")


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
