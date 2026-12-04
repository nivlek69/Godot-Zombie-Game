extends Node
## The "game master".
##
## On the HOST it runs the game: waves, spawning zombies, health, points,
## going down and being revived, the Mystery Crate, and deciding what every
## shot hit. Ten times a second it sends a summary ("state") to everyone.
##
## On every computer (host included) it keeps that latest summary in `state`
## so the HUD and players can read it.

const Weapons = preload("res://scripts/weapons.gd")
const WorldBuilder = preload("res://scripts/world_builder.gd")

const START_POINTS := 500
const CRATE_COST := 950
const REVIVE_TIME := 3.0
const REVIVE_RANGE := 2.2
const CRATE_RANGE := 2.6
const BLEED_OUT_TIME := 30.0
const MAX_ZOMBIES_ALIVE := 24
const BREAK_BETWEEN_WAVES := 10.0
const FIRST_WAVE_DELAY := 6.0
const GAME_OVER_TIME := 8.0

var main
## True only on the host while a game is running.
var active := false
## Latest summary from the host. Same on every computer.
var state := {}

# ---- host-only bookkeeping
var rng := RandomNumberGenerator.new()
var players := {}
var wave := 0
var match_number := 1
var to_spawn := 0
var spawn_timer := 0.0
var break_left := FIRST_WAVE_DELAY
var game_over_left := -1.0
var next_zombie_id := 0
var sync_timer := 0.0


# ================================================================ reading state

func my_state() -> Dictionary:
	return player_state(multiplayer.get_unique_id())


func player_state(id: int) -> Dictionary:
	var ps: Dictionary = state.get("players", {})
	return ps.get(id, {})


# ================================================================ host: setup

func start_server() -> void:
	active = true
	rng.randomize()
	print("[host] Game started. Waiting %d s for wave 1." % FIRST_WAVE_DELAY)


func add_player(id: int, player_name: String) -> void:
	players[id] = _new_player(player_name)
	var spot: Vector3 = WorldBuilder.PLAYER_SPAWNS[(players.size() - 1) % WorldBuilder.PLAYER_SPAWNS.size()]
	main.player_spawner.spawn({"id": id, "pos": spot})
	print("[host] Player %d joined." % id)


func on_peer_connected(id: int) -> void:
	add_player(id, "Player %d" % (players.size() + 1))


func on_peer_disconnected(id: int) -> void:
	if players.has(id):
		_event_all("announce", "%s left the game" % players[id]["name"])
	players.erase(id)
	var node = main.get_player_node(id)
	if node:
		node.queue_free()
	print("[host] Player %d left." % id)
	_check_game_over()


func _new_player(player_name: String) -> Dictionary:
	return {
		"name": player_name, "hp": 100.0, "points": START_POINTS, "kills": 0,
		"downed": false, "dead": false, "bleed": 0.0, "revive": 0.0,
		"weapons": ["pistol"], "interact": false, "last_hurt": -100.0,
	}


# ================================================================ host: every frame

func _physics_process(delta: float) -> void:
	if not active:
		return
	_update_players(delta)
	_update_waves(delta)
	sync_timer -= delta
	if sync_timer <= 0.0:
		sync_timer = 0.1
		sync_state.rpc(_build_state())


func _update_players(delta: float) -> void:
	var now := Time.get_ticks_msec() / 1000.0
	for id in players:
		var p = players[id]
		if p["dead"]:
			continue
		if p["downed"]:
			p["bleed"] -= delta
			var reviver := _reviver_for(id)
			if reviver != -1:
				p["revive"] += delta / REVIVE_TIME
				if p["revive"] >= 1.0:
					p["downed"] = false
					p["revive"] = 0.0
					p["hp"] = 50.0
					players[reviver]["points"] += 100
					_event_all("announce", "%s revived %s" % [players[reviver]["name"], p["name"]])
			else:
				p["revive"] = 0.0
			if p["downed"] and p["bleed"] <= 0.0:
				p["downed"] = false
				p["dead"] = true
				_event_all("announce", "%s bled out. Back next wave." % p["name"])
				_check_game_over()
		elif p["hp"] < 100.0 and now - p["last_hurt"] > 4.0:
			p["hp"] = minf(100.0, p["hp"] + 25.0 * delta)


func _update_waves(delta: float) -> void:
	if game_over_left >= 0.0:
		game_over_left -= delta
		if game_over_left < 0.0:
			_restart_match()
		return
	if players.is_empty():
		return
	if break_left > 0.0:
		break_left -= delta
		if break_left <= 0.0:
			_start_wave()
		return
	spawn_timer -= delta
	var alive := _zombies_alive()
	if to_spawn > 0:
		if spawn_timer <= 0.0 and alive < MAX_ZOMBIES_ALIVE:
			_spawn_zombie()
			to_spawn -= 1
			spawn_timer = maxf(0.35, 1.8 - wave * 0.08)
	elif alive == 0:
		break_left = BREAK_BETWEEN_WAVES
		_event_all("announce", "Wave %d survived!" % wave)
		print("[host] Wave %d cleared." % wave)


func _start_wave() -> void:
	wave += 1
	var count := players.size()
	to_spawn = int((5 + wave * 3) * (1.0 + 0.5 * (count - 1)))
	spawn_timer = 0.0
	var i := 0
	for id in players:
		var p = players[id]
		if p["dead"]:
			p["dead"] = false
			p["downed"] = false
			p["hp"] = 100.0
			_event(id, "teleport", WorldBuilder.PLAYER_SPAWNS[i % WorldBuilder.PLAYER_SPAWNS.size()])
		i += 1
	if wave % 5 == 0:
		_event_all("announce", "WAVE %d\nThe big ones are coming..." % wave)
	else:
		_event_all("announce", "WAVE %d" % wave)
	_event_all("wave", wave)
	print("[host] Wave %d started: %d zombies." % [wave, to_spawn])


func _spawn_zombie() -> void:
	var kind := "walker"
	var roll := rng.randf()
	var brute_chance := 0.25 if wave % 5 == 0 else 0.06
	if wave >= 4 and roll < brute_chance:
		kind = "brute"
	elif wave >= 2 and roll < brute_chance + 0.3:
		kind = "runner"
	next_zombie_id += 1
	main.zombie_spawner.spawn({"id": next_zombie_id, "type": kind, "pos": _pick_zombie_spawn(), "wave": wave})


## A random spawn point that isn't right next to a survivor.
func _pick_zombie_spawn() -> Vector3:
	var options := []
	for spot in WorldBuilder.ZOMBIE_SPAWNS:
		var far_enough := true
		for id in players:
			var node = main.get_player_node(id)
			if node and node.global_position.distance_to(spot) < 14.0:
				far_enough = false
		if far_enough:
			options.append(spot)
	if options.is_empty():
		options = WorldBuilder.ZOMBIE_SPAWNS.duplicate()
	var spot: Vector3 = options[rng.randi() % options.size()]
	return spot + Vector3(rng.randf_range(-1.5, 1.5), 0, rng.randf_range(-1.5, 1.5))


func _zombies_alive() -> int:
	var n := 0
	for z in main.zombies_root.get_children():
		if not z.dead:
			n += 1
	return n


func _check_game_over() -> void:
	if players.is_empty() or game_over_left >= 0.0:
		return
	for id in players:
		if not players[id]["downed"] and not players[id]["dead"]:
			return
	game_over_left = GAME_OVER_TIME
	_event_all("game_over", wave)
	_event_all("announce", "EVERYONE IS DOWN\nYou reached wave %d" % wave)
	print("[host] Game over at wave %d." % wave)


func _restart_match() -> void:
	for z in main.zombies_root.get_children():
		z.queue_free()
	wave = 0
	to_spawn = 0
	break_left = FIRST_WAVE_DELAY
	match_number += 1
	var i := 0
	for id in players:
		var player_name: String = players[id]["name"]
		players[id] = _new_player(player_name)
		_event(id, "reset", 0)
		_event(id, "teleport", WorldBuilder.PLAYER_SPAWNS[i % WorldBuilder.PLAYER_SPAWNS.size()])
		i += 1
	_event_all("announce", "New game. Get ready!")
	print("[host] Restarted.")


## The nearest survivor who is still standing, for zombies to chase.
func nearest_player_node(from: Vector3):
	var best = null
	var best_dist := INF
	for id in players:
		var p = players[id]
		if p["downed"] or p["dead"]:
			continue
		var node = main.get_player_node(id)
		if node == null:
			continue
		var d: float = node.global_position.distance_squared_to(from)
		if d < best_dist:
			best_dist = d
			best = node
	return best


func damage_player(id: int, amount: float) -> void:
	if not players.has(id) or game_over_left >= 0.0:
		return
	var p = players[id]
	if p["downed"] or p["dead"]:
		return
	p["hp"] -= amount
	p["last_hurt"] = Time.get_ticks_msec() / 1000.0
	_event(id, "hurt", amount)
	if p["hp"] <= 0.0:
		p["hp"] = 0.0
		p["downed"] = true
		p["bleed"] = BLEED_OUT_TIME
		p["revive"] = 0.0
		_event_all("announce", "%s is down!" % p["name"])
		_check_game_over()


## Who (if anyone) is holding E next to downed player `id`.
func _reviver_for(id: int) -> int:
	var downed_node = main.get_player_node(id)
	if downed_node == null:
		return -1
	for other in players:
		var o = players[other]
		if other == id or o["downed"] or o["dead"] or not o["interact"]:
			continue
		var node = main.get_player_node(other)
		if node and node.global_position.distance_to(downed_node.global_position) <= REVIVE_RANGE:
			return other
	return -1


func _downed_player_near(id: int) -> bool:
	var me = main.get_player_node(id)
	if me == null:
		return false
	for other in players:
		if other != id and players[other]["downed"]:
			var node = main.get_player_node(other)
			if node and node.global_position.distance_to(me.global_position) <= REVIVE_RANGE:
				return true
	return false


func _build_state() -> Dictionary:
	var ps := {}
	for id in players:
		var p = players[id]
		ps[id] = {
			"name": p["name"], "hp": p["hp"], "points": p["points"], "kills": p["kills"],
			"downed": p["downed"], "dead": p["dead"], "revive": p["revive"], "bleed": p["bleed"],
		}
	return {
		"wave": wave,
		"zombies_left": to_spawn + _zombies_alive(),
		"break_left": maxf(break_left, 0.0),
		"game_over": game_over_left >= 0.0,
		"players": ps,
	}


func _sender() -> int:
	var id := multiplayer.get_remote_sender_id()
	return id if id != 0 else multiplayer.get_unique_id()


func _event(id: int, kind: String, value) -> void:
	client_event.rpc_id(id, kind, value)


func _event_all(kind: String, value) -> void:
	client_event.rpc(kind, value)


# ================================================================ requests from players

@rpc("any_peer", "call_local", "reliable")
func register_name(player_name: String) -> void:
	if not active:
		return
	var id := _sender()
	if players.has(id):
		var clean := player_name.strip_edges().substr(0, 16)
		if clean != "":
			players[id]["name"] = clean
		_event_all("announce", "%s joined the fight" % players[id]["name"])


@rpc("any_peer", "call_local", "reliable")
func request_shoot(origin: Vector3, aim: Vector3, weapon: String) -> void:
	if not active or not Weapons.DATA.has(weapon):
		return
	var id := _sender()
	if not players.has(id):
		return
	var p = players[id]
	if p["dead"] or not weapon in p["weapons"]:
		return
	if p["downed"] and weapon != "pistol":
		return
	var shooter = main.get_player_node(id)
	if shooter == null:
		return
	if origin.distance_to(shooter.global_position) > 4.0:
		origin = shooter.global_position + Vector3(0, 1.6, 0)

	var d = Weapons.DATA[weapon]
	var space: PhysicsDirectSpaceState3D = main.get_world_3d().direct_space_state
	var ends := PackedVector3Array()
	var kinds := PackedInt32Array()
	aim = aim.normalized()
	var best_kind := 0
	for i in int(d["pellets"]):
		var wobble := Vector3(rng.randf_range(-1, 1), rng.randf_range(-1, 1), rng.randf_range(-1, 1)) * float(d["spread"])
		var to := origin + (aim + wobble).normalized() * float(d["range"])
		# Bullets hit the world (layer 1) and zombies (layer 3 = value 4), never players.
		var query := PhysicsRayQueryParameters3D.create(origin, to, 1 | 4)
		var hit := space.intersect_ray(query)
		var end := to
		var kind := 0
		if not hit.is_empty():
			end = hit["position"]
			var z = hit["collider"]
			if z != null and z.is_in_group("zombies") and not z.dead:
				var headshot: bool = z.is_headshot(end)
				var dmg := float(d["damage"]) * (2.0 if headshot else 1.0)
				p["points"] += 10
				kind = 1
				if z.take_damage(dmg):
					kind = 2
					p["kills"] += 1
					p["points"] += 90 if headshot else 50
		ends.append(end)
		kinds.append(kind)
		best_kind = maxi(best_kind, kind)
	if best_kind > 0:
		_event(id, "hitmarker", best_kind)
	fx_shot.rpc(id, origin, ends, kinds)


@rpc("any_peer", "call_local", "reliable")
func set_interact(held: bool) -> void:
	if not active:
		return
	var id := _sender()
	if not players.has(id):
		return
	var p = players[id]
	p["interact"] = held
	if not held or p["downed"] or p["dead"] or _downed_player_near(id):
		return
	var node = main.get_player_node(id)
	if node == null or node.global_position.distance_to(WorldBuilder.CRATE_POS) > CRATE_RANGE:
		return
	# Mystery Crate
	if p["points"] < CRATE_COST:
		_event(id, "announce", "Need %d points for the crate" % CRATE_COST)
		return
	p["points"] -= CRATE_COST
	var not_owned := []
	for w in Weapons.CRATE_POOL:
		if not w in p["weapons"]:
			not_owned.append(w)
	var pick: String
	if not_owned.is_empty():
		pick = Weapons.CRATE_POOL[rng.randi() % Weapons.CRATE_POOL.size()]
	else:
		pick = not_owned[rng.randi() % not_owned.size()]
		p["weapons"].append(pick)
	_event(id, "crate", pick)
	_event_all("announce", "%s got the %s!" % [p["name"], Weapons.DATA[pick]["name"]])


# ================================================================ messages from the host

@rpc("authority", "call_local", "unreliable_ordered")
func sync_state(new_state: Dictionary) -> void:
	state = new_state


@rpc("authority", "call_local", "reliable")
func client_event(kind: String, value) -> void:
	main.on_client_event(kind, value)


@rpc("authority", "call_local", "unreliable")
func fx_shot(shooter_id: int, origin: Vector3, ends: PackedVector3Array, kinds: PackedInt32Array) -> void:
	main.on_fx_shot(shooter_id, origin, ends, kinds)
