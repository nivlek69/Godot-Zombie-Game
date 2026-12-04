extends Node3D
## The main scene. Builds the map, the HUD and the multiplayer "spawners"
## (which make players and zombies appear on every computer), and hooks
## the menu buttons up to hosting and joining.
##
## Testing from the command line (after "--"):
##   --host               host straight away
##   --join=ADDRESS       join straight away
##   --name=NAME          your player name
##   --quit-after=SECONDS close the game automatically
##   --bot                your player shoots the nearest zombie by itself
##   --screenshot=FILE    save a picture of the screen just before quitting

const WorldBuilder = preload("res://scripts/world_builder.gd")
const Player = preload("res://scripts/player.gd")
const Zombie = preload("res://scripts/zombie.gd")
const Director = preload("res://scripts/director.gd")
const Hud = preload("res://scripts/hud.gd")
const Fx = preload("res://scripts/fx.gd")

const SAVE_PATH := "user://save.cfg"

var world: NavigationRegion3D
var lamps: Array = []
var players_root: Node3D
var zombies_root: Node3D
var effects_root: Node3D
var player_spawner: MultiplayerSpawner
var zombie_spawner: MultiplayerSpawner
var director
var hud

var in_game := false
var menu_open := false
var pending_name := "Survivor"
var quit_after := -1.0
var bot := false
var screenshot_path := ""
var bot_timer := 0.0
var time := 0.0


func _ready() -> void:
	var built := WorldBuilder.build(self)
	world = built["region"]
	lamps = built["lamps"]
	players_root = _make_group_node("Players")
	zombies_root = _make_group_node("Zombies")
	effects_root = _make_group_node("Effects")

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
	hud.host_pressed.connect(_on_host_pressed)
	hud.join_pressed.connect(_on_join_pressed)
	hud.resume_pressed.connect(func(): _set_menu_open(false))
	hud.leave_pressed.connect(_leave_game)
	hud.set_best(_load_best())
	if Network.last_message != "":
		hud.set_status(Network.last_message)
		Network.last_message = ""

	Network.connected.connect(_on_connected)
	Network.connect_failed.connect(_on_connect_failed)
	Network.server_lost.connect(_on_server_lost)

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
	p.setup(data["id"], data["pos"])
	return p


func _spawn_zombie(data: Variant) -> Node:
	var z := Zombie.new()
	z.main = self
	z.setup(data)
	return z


# ================================================================ hosting / joining

func _on_host_pressed(player_name: String) -> void:
	var err := Network.host_game()
	if err != OK:
		hud.set_status("Couldn't host (error %d). Is another copy of the game already hosting on this PC?" % err)
		return
	# Work out where zombies can walk.
	world.bake_navigation_mesh(false)
	multiplayer.peer_connected.connect(director.on_peer_connected)
	multiplayer.peer_disconnected.connect(director.on_peer_disconnected)
	director.start_server()
	director.add_player(1, player_name)
	_enter_game()
	var ips := Network.local_addresses()
	hud.announce("You're hosting!\nFriends join: %s" % (", ".join(ips) if not ips.is_empty() else "your IP"), 6.0)


func _on_join_pressed(player_name: String, address: String) -> void:
	pending_name = player_name
	var err := Network.join_game(address)
	if err != OK:
		hud.set_status("Couldn't start connecting (error %d)." % err)
		return
	hud.set_status("Connecting to %s ..." % address)


func _on_connected() -> void:
	director.register_name.rpc_id(1, pending_name)
	_enter_game()
	print("[client] Connected as peer %d." % multiplayer.get_unique_id())


func _on_connect_failed() -> void:
	hud.set_status("Couldn't connect. Check the address, and that the host's game is running.")


func _on_server_lost() -> void:
	Network.last_message = "The host left the game."
	_reload()


func _enter_game() -> void:
	in_game = true
	hud.show_game()
	_set_menu_open(false)


func _leave_game() -> void:
	Network.leave()
	_reload()


func _reload() -> void:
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
		get_tree().quit()
	_flicker_lamps()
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


func _flicker_lamps() -> void:
	for i in lamps.size():
		var light: OmniLight3D = lamps[i]
		var energy := 2.0 + sin(time * 2.0 + i) * 0.15
		# Some lamps are faulty and stutter every few seconds.
		if i % 3 == 1 and fmod(time + i * 1.7, 6.0) < 0.5:
			energy = 0.2 if sin(time * 60.0 + i) > 0.0 else 1.8
		light.light_energy = energy


# ================================================================ messages from the host

func on_client_event(kind: String, value) -> void:
	var me = get_player_node(multiplayer.get_unique_id())
	match kind:
		"announce":
			hud.announce(str(value))
		"hurt":
			hud.flash_damage()
		"hitmarker":
			hud.show_hitmarker(value == 2)
		"crate":
			if me:
				me.add_weapon(value)
		"wave":
			if me:
				me.refill_reserves()
		"teleport":
			if me:
				me.teleport(value)
		"reset":
			if me:
				me.reset_loadout()
		"game_over":
			var reached := int(value)
			if reached > _load_best():
				_save_best(reached)
				hud.set_best(reached)


func on_fx_shot(shooter_id: int, origin: Vector3, ends: PackedVector3Array, kinds: PackedInt32Array) -> void:
	var from := origin + Vector3(0, -0.15, 0)
	var shooter = get_player_node(shooter_id)
	if shooter:
		from = shooter.muzzle_position()
		if shooter_id != multiplayer.get_unique_id():
			shooter.flash()
	for i in ends.size():
		Fx.tracer(effects_root, from, ends[i])
		Fx.impact(effects_root, ends[i], kinds[i])


# ================================================================ saving the best wave

func _load_best() -> int:
	var cfg := ConfigFile.new()
	if cfg.load(SAVE_PATH) != OK:
		return 0
	return int(cfg.get_value("records", "best_wave", 0))


func _save_best(best_wave: int) -> void:
	var cfg := ConfigFile.new()
	cfg.load(SAVE_PATH)
	cfg.set_value("records", "best_wave", best_wave)
	cfg.save(SAVE_PATH)


# ================================================================ command line (for testing)

func _read_command_line() -> void:
	var player_name := "Survivor"
	var action := ""
	var address := ""
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--name="):
			player_name = arg.get_slice("=", 1)
		elif arg.begins_with("--quit-after="):
			quit_after = arg.get_slice("=", 1).to_float()
		elif arg.begins_with("--screenshot="):
			screenshot_path = arg.get_slice("=", 1)
		elif arg == "--bot":
			bot = true
		elif arg == "--host":
			action = "host"
		elif arg.begins_with("--join="):
			action = "join"
			address = arg.get_slice("=", 1)
	if action == "host":
		_on_host_pressed(player_name)
	elif action == "join":
		_on_join_pressed(player_name, address)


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
	var ps: Dictionary = director.state.get("players", {})
	print("[summary] peer=%d wave=%d zombies_left=%d players=%d zombie_nodes=%d player_nodes=%d" % [
		multiplayer.get_unique_id(), director.state.get("wave", 0), director.state.get("zombies_left", 0),
		ps.size(), zombies_root.get_child_count(), players_root.get_child_count()])
	for id in ps:
		print("[summary]   %s: hp=%d points=%d kills=%d downed=%s" % [
			ps[id]["name"], ps[id]["hp"], ps[id]["points"], ps[id]["kills"], ps[id]["downed"]])
