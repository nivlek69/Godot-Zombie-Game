extends Node
## The "game master".
##
## On the HOST it runs the game: the mode (Endless Waves or Story), spawning
## zombies, health, points, XP rewards, going down and being revived, the
## Mystery Crate, and deciding what every shot hit. Ten times a second it
## sends a summary ("state") to everyone.
##
## On every computer (host included) it keeps that latest summary in `state`
## so the HUD and players can read it.

const Weapons = preload("res://scripts/weapons.gd")
const WorldBuilder = preload("res://scripts/world_builder.gd")
const Story = preload("res://scripts/story.gd")

const START_POINTS := 500
const CRATE_COST := 950
const REVIVE_TIME := 3.0
const REVIVE_RANGE := 2.2
const CRATE_RANGE := 2.6
const PICKUP_RANGE := 1.8
const BLEED_OUT_TIME := 30.0
const MAX_ZOMBIES_ALIVE := 24
const BREAK_BETWEEN_WAVES := 10.0
const FIRST_WAVE_DELAY := 6.0
const GAME_OVER_TIME := 8.0

# XP rewards
const XP_KILL := 10
const XP_HEADSHOT_BONUS := 5
const XP_REVIVE := 30
const XP_BOSS := 150
const XP_STEP := 40
const XP_CHAPTER := 250

var main
## True only on the host while a game is running.
var active := false
## Latest summary from the host. Same on every computer.
var state := {}

# ---- host-only bookkeeping
var rng := RandomNumberGenerator.new()
var players := {}
var mode := "endless"
var game_over_left := -1.0
var next_zombie_id := 0
var spawn_timer := 0.0
var sync_timer := 0.0

# endless mode
var wave := 0
var to_spawn := 0
var break_left := FIRST_WAVE_DELAY

# story mode
var chapter := 0
var phase := ""            # "intro", "step", "outro", "finished"
var phase_left := 0.0
var step_index := -1
var step := {}
var step_progress := 0.0   # 0..1 for "hold", seconds left for "survive"
var items_left := []
var boss = null
var step_elapsed := 0.0
## Testing only: finish every story objective after a few seconds.
var debug_fast_story := false


# ================================================================ reading state

func my_state() -> Dictionary:
	return player_state(multiplayer.get_unique_id())


func player_state(id: int) -> Dictionary:
	var ps: Dictionary = state.get("players", {})
	return ps.get(id, {})


# ================================================================ host: setup

## game_mode is "endless" or "story". start_chapter counts from 0.
func start_server(game_mode: String, start_chapter: int) -> void:
	active = true
	mode = game_mode
	rng.randomize()
	if mode == "story":
		_begin_chapter(clampi(start_chapter, 0, Story.CHAPTERS.size() - 1))
	print("[host] Game started: %s." % mode)


## info comes from Profile.server_summary() on the player's computer.
func add_player(id: int, info: Dictionary) -> void:
	if players.has(id):
		return
	players[id] = _new_player(info)
	var spot := _spawn_spot(players.size() - 1)
	main.player_spawner.spawn({"id": id, "pos": spot, "look": info.get("look", {})})
	_event_all("announce", "%s joined the fight" % players[id]["name"])
	print("[host] Player %d (%s) joined." % [id, players[id]["name"]])


func on_peer_connected(id: int) -> void:
	# Nothing yet: the player appears once their computer sends its profile.
	print("[host] Peer %d connected." % id)


func on_peer_disconnected(id: int) -> void:
	if players.has(id):
		_event_all("announce", "%s left the game" % players[id]["name"])
	players.erase(id)
	var node = main.get_player_node(id)
	if node:
		node.queue_free()
	print("[host] Player %d left." % id)
	_check_game_over()


func _new_player(info: Dictionary) -> Dictionary:
	var player_name := str(info.get("name", "Survivor")).strip_edges().substr(0, 16)
	var max_hp := clampf(float(info.get("max_hp", 100.0)), 100.0, 200.0)
	return {
		"name": player_name if player_name != "" else "Survivor",
		"info": info,
		"max_hp": max_hp,
		"hp": max_hp,
		"points": START_POINTS + clampi(int(info.get("start_bonus", 0)), 0, 1000),
		"kills": 0,
		"downed": false, "dead": false, "bleed": 0.0, "revive": 0.0,
		"weapons": ["pistol"], "interact": false, "last_hurt": -100.0,
	}


func _spawn_spot(index: int) -> Vector3:
	return WorldBuilder.PLAYER_SPAWNS[index % WorldBuilder.PLAYER_SPAWNS.size()]


# ================================================================ host: every frame

func _physics_process(delta: float) -> void:
	if not active:
		return
	_update_players(delta)
	if game_over_left >= 0.0:
		game_over_left -= delta
		if game_over_left < 0.0:
			if mode == "story":
				_retry_checkpoint()
			else:
				_restart_endless()
	elif not players.is_empty():
		if mode == "story":
			_update_story(delta)
		else:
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
				var speed := clampf(float(players[reviver]["info"].get("revive_mult", 1.0)), 1.0, 2.0)
				p["revive"] += delta * speed / REVIVE_TIME
				if p["revive"] >= 1.0:
					p["downed"] = false
					p["revive"] = 0.0
					p["hp"] = p["max_hp"] * 0.5
					players[reviver]["points"] += 100
					_give_xp(reviver, XP_REVIVE, "")
					_event_all("announce", "%s revived %s" % [players[reviver]["name"], p["name"]])
					_event_all("sound", "revive")
			else:
				p["revive"] = 0.0
			if p["downed"] and p["bleed"] <= 0.0:
				p["downed"] = false
				p["dead"] = true
				var back := "next wave" if mode == "endless" else "next objective"
				_event_all("announce", "%s bled out. Back at the %s." % [p["name"], back])
				_check_game_over()
		elif p["hp"] < p["max_hp"] and now - p["last_hurt"] > 4.0:
			p["hp"] = minf(p["max_hp"], p["hp"] + 25.0 * delta)


## Brings back players who bled out.
func _respawn_dead() -> void:
	var i := 0
	for id in players:
		var p = players[id]
		if p["dead"]:
			p["dead"] = false
			p["downed"] = false
			p["hp"] = p["max_hp"]
			_event(id, "teleport", _spawn_spot(i))
		i += 1


# ================================================================ endless mode

func _update_waves(delta: float) -> void:
	if break_left > 0.0:
		break_left -= delta
		if break_left <= 0.0:
			_start_wave()
		return
	spawn_timer -= delta
	var alive := _zombies_alive()
	if to_spawn > 0:
		if spawn_timer <= 0.0 and alive < MAX_ZOMBIES_ALIVE:
			_spawn_zombie(_pick_kind(wave), wave)
			to_spawn -= 1
			spawn_timer = maxf(0.35, 1.8 - wave * 0.08)
	elif alive == 0:
		break_left = BREAK_BETWEEN_WAVES
		_event_all("announce", "Wave %d survived!" % wave)
		_event_all("sound", "wave_clear")
		_give_xp_all(20 + 10 * wave)
		print("[host] Wave %d cleared." % wave)


func _start_wave() -> void:
	wave += 1
	to_spawn = int((5 + wave * 3) * (1.0 + 0.5 * (players.size() - 1)))
	spawn_timer = 0.0
	_respawn_dead()
	if wave % 5 == 0:
		_event_all("announce", "WAVE %d\nThe big ones are coming..." % wave)
	else:
		_event_all("announce", "WAVE %d" % wave)
	_event_all("refill", wave)
	_event_all("sound", "wave_start")
	print("[host] Wave %d started: %d zombies." % [wave, to_spawn])


func _restart_endless() -> void:
	_clear_zombies()
	wave = 0
	to_spawn = 0
	break_left = FIRST_WAVE_DELAY
	var i := 0
	for id in players:
		players[id] = _new_player(players[id]["info"])
		_event(id, "reset", 0)
		_event(id, "teleport", _spawn_spot(i))
		i += 1
	_event_all("announce", "New game. Get ready!")
	print("[host] Restarted.")


# ================================================================ story mode

func _begin_chapter(index: int) -> void:
	chapter = index
	step_index = -1
	step = {}
	items_left = []
	boss = null
	var ch: Dictionary = Story.CHAPTERS[chapter]
	phase = "intro"
	phase_left = Story.lines_duration(ch["intro"]) + 1.5
	if debug_fast_story:
		phase_left = 2.0
	_event_all("announce", "CHAPTER %d\n%s" % [chapter + 1, ch["title"]])
	_event_all("dialogue", ch["intro"])
	print("[host] Chapter %d: %s" % [chapter + 1, ch["title"]])


func _update_story(delta: float) -> void:
	match phase:
		"intro":
			phase_left -= delta
			if phase_left <= 0.0:
				_next_step()
		"step":
			_story_spawning(delta)
			if _step_done(delta):
				_give_xp_all(XP_STEP)
				_next_step()
		"outro":
			phase_left -= delta
			if phase_left <= 0.0:
				if chapter + 1 < Story.CHAPTERS.size():
					_begin_chapter(chapter + 1)
				else:
					phase = "finished"
					phase_left = 20.0
					_event_all("announce", "THE END\nThanks for playing! The story starts over soon.", 8.0)
		"finished":
			phase_left -= delta
			if phase_left <= 0.0:
				_restart_story_from_start()


func _next_step() -> void:
	step_index += 1
	var steps: Array = Story.CHAPTERS[chapter]["steps"]
	if step_index >= steps.size():
		_chapter_complete()
		return
	_setup_step()


func _setup_step() -> void:
	step = Story.CHAPTERS[chapter]["steps"][step_index]
	phase = "step"
	step_progress = float(step.get("time", 0.0)) if step["type"] == "survive" else 0.0
	items_left = step.get("items", []).duplicate()
	spawn_timer = 3.0
	boss = null
	step_elapsed = 0.0
	_respawn_dead()
	_event_all("refill", 0)
	if step["type"] == "boss":
		var count := players.size()
		boss = _spawn_zombie(step["boss"], Story.CHAPTERS[chapter]["difficulty"], step["pos"],
			1.0 + 0.6 * (count - 1), step["name"])
	if step.has("say"):
		_event_all("dialogue", step["say"])
	_event_all("objective", step["text"])
	print("[host] Objective: %s" % step["text"])


func _step_done(delta: float) -> bool:
	step_elapsed += delta
	if debug_fast_story and step_elapsed > 4.0:
		if boss != null and is_instance_valid(boss):
			boss.take_damage(1.0e9)
		else:
			return true
	match step["type"]:
		"reach":
			return _anyone_near(step["pos"], step["radius"])
		"hold":
			if _anyone_near(step["pos"], step["radius"]):
				step_progress += delta / float(step["time"])
			return step_progress >= 1.0
		"collect":
			for item in items_left.duplicate():
				if _anyone_near(item, PICKUP_RANGE):
					items_left.erase(item)
					var total: int = step["items"].size()
					_event_all("announce", "Found one! (%d/%d)" % [total - items_left.size(), total], 1.5)
					_event_all("sound", "pickup")
			return items_left.is_empty()
		"survive":
			step_progress -= delta
			return step_progress <= 0.0
		"boss":
			if boss == null or not is_instance_valid(boss) or boss.dead:
				_give_xp_all(XP_BOSS)
				_event_all("announce", "%s is dead!" % step["name"])
				return true
	return false


func _story_spawning(delta: float) -> void:
	var count := players.size()
	var most := int(step.get("max", 10)) + 4 * (count - 1)
	spawn_timer -= delta
	if spawn_timer <= 0.0 and _zombies_alive() < most:
		var difficulty: int = Story.CHAPTERS[chapter]["difficulty"]
		_spawn_zombie(_pick_kind(difficulty), difficulty)
		spawn_timer = float(step.get("pressure", 2.0)) / (1.0 + 0.35 * (count - 1))


func _chapter_complete() -> void:
	var ch: Dictionary = Story.CHAPTERS[chapter]
	_clear_zombies()
	phase = "outro"
	step = {}
	items_left = []
	phase_left = Story.lines_duration(ch["outro"]) + 4.0
	if debug_fast_story:
		phase_left = 2.0
	_respawn_dead()
	_give_xp_all(XP_CHAPTER * (chapter + 1))
	_event_all("chapter_done", chapter + 1)
	_event_all("sound", "chapter_done")
	_event_all("announce", "CHAPTER %d COMPLETE" % (chapter + 1), 4.0)
	_event_all("dialogue", ch["outro"])
	print("[host] Chapter %d complete." % (chapter + 1))


## After everyone goes down: same objective, everyone back on their feet.
func _retry_checkpoint() -> void:
	_clear_zombies()
	var i := 0
	for id in players:
		var p = players[id]
		p["dead"] = false
		p["downed"] = false
		p["revive"] = 0.0
		p["hp"] = p["max_hp"]
		_event(id, "teleport", _spawn_spot(i))
		i += 1
	_event_all("announce", "Back from the checkpoint. Try again!")
	if phase == "step":
		_setup_step()


func _restart_story_from_start() -> void:
	_clear_zombies()
	var i := 0
	for id in players:
		players[id] = _new_player(players[id]["info"])
		_event(id, "reset", 0)
		_event(id, "teleport", _spawn_spot(i))
		i += 1
	_begin_chapter(0)


func _anyone_near(pos: Vector3, radius: float) -> bool:
	for id in players:
		var p = players[id]
		if p["downed"] or p["dead"]:
			continue
		var node = main.get_player_node(id)
		if node:
			var offset: Vector3 = node.global_position - pos
			offset.y = 0.0
			if offset.length() <= radius:
				return true
	return false


func _objective_text() -> String:
	if phase != "step":
		return ""
	var text: String = step["text"]
	match step["type"]:
		"hold":
			text += "   %d%%" % int(step_progress * 100.0)
		"collect":
			var total: int = step["items"].size()
			text += "   (%d/%d)" % [total - items_left.size(), total]
		"survive":
			text += "   %d s" % ceili(step_progress)
	return text


# ================================================================ zombies

func _pick_kind(difficulty: int) -> String:
	var roll := rng.randf()
	var brute_chance := 0.25 if (mode == "endless" and difficulty % 5 == 0) else 0.06
	if difficulty >= 4 and roll < brute_chance:
		return "brute"
	if difficulty >= 2 and roll < brute_chance + 0.3:
		return "runner"
	return "walker"


func _spawn_zombie(kind: String, difficulty: int, pos = null, hp_mult: float = 1.0, title: String = ""):
	next_zombie_id += 1
	var where: Vector3 = pos if pos != null else _pick_zombie_spawn()
	return main.zombie_spawner.spawn({
		"id": next_zombie_id, "type": kind, "pos": where, "wave": difficulty,
		"hp_mult": hp_mult, "title": title,
	})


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


func _clear_zombies() -> void:
	for z in main.zombies_root.get_children():
		z.dead = true
		z.queue_free()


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
	amount *= clampf(float(p["info"].get("damage_taken", 1.0)), 0.6, 1.0)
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


func _check_game_over() -> void:
	if players.is_empty() or game_over_left >= 0.0:
		return
	for id in players:
		if not players[id]["downed"] and not players[id]["dead"]:
			return
	game_over_left = GAME_OVER_TIME
	_event_all("sound", "game_over")
	if mode == "story":
		_event_all("announce", "MISSION FAILED\nEveryone is down.", 6.0)
	else:
		_event_all("game_over", wave)
		_event_all("announce", "EVERYONE IS DOWN\nYou reached wave %d" % wave, 6.0)
	print("[host] Everyone down (%s)." % mode)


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


# ================================================================ XP and messages

func _give_xp(id: int, amount: int, weapon: String) -> void:
	if players.has(id):
		_event(id, "xp", {"amount": amount, "weapon": weapon})


func _give_xp_all(amount: int) -> void:
	_event_all("xp", {"amount": amount, "weapon": ""})


func _build_state() -> Dictionary:
	var ps := {}
	for id in players:
		var p = players[id]
		ps[id] = {
			"name": p["name"], "hp": p["hp"], "max_hp": p["max_hp"], "points": p["points"],
			"kills": p["kills"], "downed": p["downed"], "dead": p["dead"],
			"revive": p["revive"], "bleed": p["bleed"],
		}
	var s := {
		"mode": mode,
		"game_over": game_over_left >= 0.0,
		"zombies_left": _zombies_alive(),
		"players": ps,
	}
	if mode == "endless":
		s["wave"] = wave
		s["zombies_left"] = to_spawn + _zombies_alive()
		s["break_left"] = maxf(break_left, 0.0)
	else:
		s["chapter"] = chapter
		s["chapter_title"] = Story.CHAPTERS[chapter]["title"]
		s["objective"] = _objective_text()
		if phase == "step" and step.has("pos"):
			s["obj_pos"] = step["pos"]
			s["obj_radius"] = step.get("radius", 3.0)
		s["items"] = items_left.duplicate()
		if boss != null and is_instance_valid(boss) and not boss.dead:
			s["boss"] = {"name": boss.title, "frac": boss.hp / boss.max_hp}
	return s


func _sender() -> int:
	var id := multiplayer.get_remote_sender_id()
	return id if id != 0 else multiplayer.get_unique_id()


func _event(id: int, kind: String, value) -> void:
	client_event.rpc_id(id, kind, value)


func _event_all(kind: String, value, seconds: float = 0.0) -> void:
	if kind == "announce" and seconds > 0.0:
		client_event.rpc(kind, {"text": value, "seconds": seconds})
	else:
		client_event.rpc(kind, value)


# ================================================================ requests from players

## Sent by each joining player with their name, look and upgrades.
@rpc("any_peer", "call_local", "reliable")
func register_player(info: Dictionary) -> void:
	if not active:
		return
	add_player(_sender(), info)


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
	var gun_mult := clampf(float(p["info"].get("gun_dmg", {}).get(weapon, 1.0)), 1.0, 2.0)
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
				var dmg := float(d["damage"]) * gun_mult * (2.0 if headshot else 1.0)
				p["points"] += 10
				kind = 1
				if z.take_damage(dmg):
					kind = 2
					p["kills"] += 1
					p["points"] += 90 if headshot else 50
					_give_xp(id, XP_KILL + (XP_HEADSHOT_BONUS if headshot else 0), weapon)
		ends.append(end)
		kinds.append(kind)
		best_kind = maxi(best_kind, kind)
	if best_kind > 0:
		_event(id, "hitmarker", best_kind)
	fx_shot.rpc(id, weapon, origin, ends, kinds)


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
func fx_shot(shooter_id: int, weapon: String, origin: Vector3, ends: PackedVector3Array, kinds: PackedInt32Array) -> void:
	main.on_fx_shot(shooter_id, weapon, origin, ends, kinds)
