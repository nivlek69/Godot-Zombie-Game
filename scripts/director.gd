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
const Shop = preload("res://scripts/shop.gd")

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
const GRENADE_FUSE := 1.6
const GRENADE_RADIUS := 6.0
const KNIFE_DAMAGE := 150.0
const KNIFE_RANGE := 2.4
# Solo play
const SELF_REVIVES := 3
const SELF_REVIVE_TIME := 6.0
const SOLO_PRICE := 0.75
const SOLO_POINTS := 1.25
const BOT_NAMES := ["Rosa", "Dex", "Mags"]
const BOT_GUNS := ["rifle", "shotgun", "smg"]
## Better guns for each AI teammate as the game gets harder: [from wave, gun].
## (In story mode the chapter's difficulty counts as the wave.)
const BOT_GUN_LADDER := [
	[[1, "rifle"], [8, "lmg"]],                    # Rosa
	[[1, "shotgun"], [6, "magnum"], [14, "lmg"]],  # Dex
	[[1, "smg"], [4, "rifle"], [12, "lmg"]],       # Mags
]
const BOT_DAMAGE_START := 0.6   # AI damage compared to yours on wave 1...
const BOT_DAMAGE_STEP := 0.03   # ...going up this much every wave...
const BOT_DAMAGE_MAX := 0.9     # ...but never more than this, so you still matter
const BOT_LOOKS := [
	{"shirt": 2, "pants": 3, "skin": 2, "hat": "beanie", "face": "none", "back": "backpack"},
	{"shirt": 5, "pants": 1, "skin": 4, "hat": "cap", "face": "bandana", "back": "none"},
	{"shirt": 9, "pants": 2, "skin": 0, "hat": "helmet", "face": "glasses", "back": "radio"},
]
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
var debug_start_wave := 1   # testing: endless starts at this wave
## Single player: offline, self-revives, cheaper doors and perks, more points.
var solo := false

# shop, power-ups
var open_doors := []
var powerups := []          # [{"type", "pos", "left"}]
var double_left := 0.0
var insta_left := 0.0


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
	wave = maxi(debug_start_wave, 1) - 1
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
		"base_hp": max_hp,
		"hp": max_hp,
		"perks": [],
		"grenades": Shop.GRENADES_PER_REFILL,
		"bot": bool(info.get("bot", false)),
		"dmg_mult": clampf(float(info.get("dmg_mult", 1.0)), 0.1, 1.0),
		"self_revives": SELF_REVIVES if (solo and not info.get("bot", false)) else 0,
		"self_reviving": false,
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
		_update_powerups(delta)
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
				p["self_reviving"] = false
				var speed := clampf(float(players[reviver]["info"].get("revive_mult", 1.0)), 1.0, 2.0)
				p["revive"] += delta * speed / REVIVE_TIME
				if p["revive"] >= 1.0:
					p["downed"] = false
					p["revive"] = 0.0
					p["hp"] = p["max_hp"] * 0.5
					_add_points(players[reviver], 100)
					_give_xp(reviver, XP_REVIVE, "")
					_event_all("announce", "%s revived %s" % [players[reviver]["name"], p["name"]])
					_event_all("sound", "revive")
			elif p["self_revives"] > 0:
				# Playing solo: get back up on your own (slower than a teammate).
				p["self_reviving"] = true
				p["revive"] += delta / SELF_REVIVE_TIME
				if p["revive"] >= 1.0:
					p["self_revives"] -= 1
					p["downed"] = false
					p["self_reviving"] = false
					p["revive"] = 0.0
					p["hp"] = p["max_hp"] * 0.5
					var left: int = p["self_revives"]
					_event_all("announce", "Back on your feet!\n%d self-revive%s left" % [left, "" if left == 1 else "s"], 3.0)
					_event_all("sound", "revive")
			else:
				p["revive"] = 0.0
			if not p["downed"]:
				p["self_reviving"] = false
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
	to_spawn = int((5 + wave * 3) * _crowd_factor())
	spawn_timer = 0.0
	_respawn_dead()
	if wave % 5 == 0:
		_event_all("announce", "WAVE %d\nThe big ones are coming..." % wave)
	else:
		_event_all("announce", "WAVE %d" % wave)
	_event_all("refill", wave)
	_refill_grenades()
	_upgrade_bots(wave)
	_event_all("sound", "wave_start")
	print("[host] Wave %d started: %d zombies." % [wave, to_spawn])


func _restart_endless() -> void:
	_clear_zombies()
	_reset_extras()
	wave = 0
	to_spawn = 0
	break_left = FIRST_WAVE_DELAY
	var i := 0
	for id in players:
		players[id] = _new_player(players[id]["info"])
		_event(id, "reset", 0)
		_event(id, "teleport", _spawn_spot(i))
		i += 1
	_upgrade_bots(1, false)
	_event_all("announce", "New game. Get ready!")
	print("[host] Restarted.")


# ================================================================ story mode

func _begin_chapter(index: int) -> void:
	for id in players:
		if solo and not players[id]["bot"]:
			players[id]["self_revives"] = maxi(players[id]["self_revives"], SELF_REVIVES)
	chapter = index
	step_index = -1
	step = {}
	items_left = []
	boss = null
	var ch: Dictionary = Story.CHAPTERS[chapter]
	_upgrade_bots(int(ch["difficulty"]))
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
	_refill_grenades()
	if step["type"] == "boss":
		var count := _crowd_factor()
		boss = _spawn_zombie(step["boss"], Story.CHAPTERS[chapter]["difficulty"], step["pos"],
			1.0 + 0.6 * (count - 1.0), step["name"])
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
	var count := _crowd_factor()
	var most := int(step.get("max", 10) + 4.0 * (count - 1.0))
	spawn_timer -= delta
	if spawn_timer <= 0.0 and _zombies_alive() < most:
		var difficulty: int = Story.CHAPTERS[chapter]["difficulty"]
		_spawn_zombie(_pick_kind(difficulty), difficulty)
		spawn_timer = float(step.get("pressure", 2.0)) / (1.0 + 0.35 * (count - 1.0))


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
	powerups.clear()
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
	_reset_extras()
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
	var all_spots: Array = WorldBuilder.ZOMBIE_SPAWNS.duplicate()
	for door_id in open_doors:
		all_spots.append_array(Shop.door(door_id)["spawns"])
	for spot in all_spots:
		var far_enough := true
		for id in players:
			var node = main.get_player_node(id)
			if node and node.global_position.distance_to(spot) < 14.0:
				far_enough = false
		if far_enough:
			options.append(spot)
	if options.is_empty():
		options = all_spots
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
		if not p["perks"].is_empty():
			_event(id, "announce", "You lost your perks!")
		p["perks"] = []
		p["max_hp"] = p["base_hp"]
		_event_all("announce", "%s is down!" % p["name"])
		_check_game_over()


func _check_game_over() -> void:
	if players.is_empty() or game_over_left >= 0.0:
		return
	for id in players:
		var p = players[id]
		if not p["dead"] and (not p["downed"] or p["self_revives"] > 0):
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
			"perks": p["perks"].duplicate(), "grenades": p["grenades"],
			"bot": p["bot"], "self_revives": p["self_revives"], "self_reviving": p["self_reviving"],
		}
	var s := {
		"mode": mode,
		"solo": solo,
		"game_over": game_over_left >= 0.0,
		"zombies_left": _zombies_alive(),
		"players": ps,
		"doors": open_doors.duplicate(),
		"powerups": powerups.map(func(pu): return [pu["type"], pu["pos"]]),
		"double_left": double_left,
		"insta_left": insta_left,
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
	if players.has(id) and players[id]["bot"]:
		_bot_event(id, kind, value)
		return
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


## aiming: the player is aiming down the sights (bullets spread less).
@rpc("any_peer", "call_local", "reliable")
func request_shoot(origin: Vector3, aim: Vector3, weapon: String, aiming: bool) -> void:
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
	_fire(id, origin, aim, weapon, aiming)


## Works out what a shot hit (for players and AI teammates).
func _fire(id: int, origin: Vector3, aim: Vector3, weapon: String, aiming: bool) -> void:
	var p = players[id]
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
	var spread := float(d["spread"]) * (0.35 if aiming else 1.0)
	for i in int(d["pellets"]):
		var wobble := Vector3(rng.randf_range(-1, 1), rng.randf_range(-1, 1), rng.randf_range(-1, 1)) * spread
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
				var dmg := float(d["damage"]) * gun_mult * float(p["dmg_mult"]) * (2.0 if headshot else 1.0)
				kind = _hurt_zombie(id, z, dmg, headshot, weapon)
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
	if node == null:
		return
	if node.global_position.distance_to(WorldBuilder.CRATE_POS) > CRATE_RANGE:
		var item := Shop.nearest(node.global_position, open_doors)
		match item.get("kind", ""):
			"door":
				_buy_door(id, item["data"])
			"wallbuy":
				_buy_wall_gun(id, item["data"])
			"perk":
				_buy_perk(id, item["data"])
		return
	# Mystery Crate
	if not _spend(id, CRATE_COST):
		return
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


# ================================================================ points, damage, shop

## Points go through here so Double Points works everywhere.
func _add_points(p: Dictionary, amount: int) -> void:
	var gain := float(amount) * (2.0 if double_left > 0.0 else 1.0) * (SOLO_POINTS if solo else 1.0)
	p["points"] += int(round(gain))


## Door and perk prices (cheaper when playing solo).
func price(cost: int) -> int:
	if not solo:
		return cost
	return int(round(cost * SOLO_PRICE / 50.0)) * 50


## How many zombies to send, compared to one player. AI teammates count
## for less than real players; solo without teammates gets fewer.
func _crowd_factor() -> float:
	var humans := 0
	var bots := 0
	for id in players:
		if players[id]["bot"]:
			bots += 1
		else:
			humans += 1
	var factor := 1.0 + 0.5 * maxi(humans - 1, 0) + 0.3 * bots
	if solo and bots == 0:
		factor *= 0.8
	return factor


# ================================================================ AI teammates (solo only)

## Adds AI teammate number `index` (0, 1 or 2).
func add_bot(index: int) -> void:
	var id := 1001 + index
	var info := {
		"name": "%s (AI)" % BOT_NAMES[index], "look": BOT_LOOKS[index],
		"bot": true, "dmg_mult": 0.6,
	}
	players[id] = _new_player(info)
	players[id]["weapons"] = [BOT_GUNS[index]]
	main.add_bot(id, index, _spawn_spot(players.size() - 1), BOT_LOOKS[index], BOT_GUNS[index])
	print("[host] AI teammate %s added." % players[id]["name"])
	var level := wave if mode == "endless" else int(Story.CHAPTERS[chapter]["difficulty"])
	_upgrade_bots(maxi(level, 1), false)
## Gives AI teammates the gun and damage that fit how far the game has got.
func _upgrade_bots(level: int, announce := true) -> void:
	for id in players:
		var p = players[id]
		if not p["bot"]:
			continue
		var index: int = (id - 1001) % BOT_GUN_LADDER.size()
		var gun: String = BOT_GUN_LADDER[index][0][1]
		for step in BOT_GUN_LADDER[index]:
			if level >= step[0]:
				gun = step[1]
		p["dmg_mult"] = minf(BOT_DAMAGE_START + BOT_DAMAGE_STEP * (level - 1), BOT_DAMAGE_MAX)
		var changed: bool = p["weapons"] != [gun]
		p["weapons"] = [gun]
		var brain = main.get_bot_brain(id)
		if brain:
			brain.set_gun(gun)
		if changed and announce:
			var who := str(p["name"]).replace(" (AI)", "")
			_event_all("announce", "%s found a %s!" % [who, Weapons.DATA[gun]["name"]], 2.5)
			print("[host] %s now has the %s (damage x%.2f)." % [p["name"], gun, p["dmg_mult"]])


## AI teammates shoot through here (no network needed).
func bot_shoot(id: int, origin: Vector3, aim: Vector3, weapon: String, aiming: bool = false) -> void:
	if not active or not players.has(id):
		return
	var p = players[id]
	if p["dead"] or p["downed"]:
		return
	_fire(id, origin, aim, weapon, aiming)

## AI teammates throw grenades through here.
func bot_grenade(id: int, origin: Vector3, aim: Vector3) -> void:
	_throw_grenade(id, origin, aim)


## AI teammates use the knife through here.
func bot_melee(id: int, origin: Vector3, aim: Vector3) -> void:
	_melee(id, origin, aim)


## Messages meant for one player, when that player is an AI teammate.
func _bot_event(id: int, kind: String, value) -> void:
	var node = main.get_player_node(id)
	if node and kind == "teleport":
		node.teleport(value)


## Takes points if the player has enough. Tells them if they don't.
func _spend(id: int, cost: int) -> bool:
	var p = players[id]
	if p["points"] < cost:
		_event(id, "announce", "Need %d points" % cost)
		_event(id, "sound", "deny")
		return false
	p["points"] -= cost
	return true


## Every hit on a zombie (bullets, grenades, knife). Returns 1 for a hit,
## 2 for a kill.
func _hurt_zombie(id: int, z, dmg: float, headshot: bool, weapon: String) -> int:
	var p = players[id]
	if insta_left > 0.0 and z.title == "":
		dmg = 1.0e9
	_add_points(p, 10)
	var where: Vector3 = z.global_position
	if not z.take_damage(dmg):
		return 1
	p["kills"] += 1
	_add_points(p, 90 if headshot else 50)
	_give_xp(id, XP_KILL + (XP_HEADSHOT_BONUS if headshot else 0), weapon)
	if z.title == "":
		_maybe_drop_powerup(where)
	return 2


func _buy_door(id: int, d: Dictionary) -> void:
	if d["id"] in open_doors or not _spend(id, price(d["cost"])):
		return
	open_doors.append(d["id"])
	_apply_doors()
	_event_all("announce", "%s opened the %s!" % [players[id]["name"], d["name"]])
	_event_all("sound3d", {"name": "door_open", "pos": d["pos"] + Vector3(0, 2, 0)})
	print("[host] Door opened: %s" % d["id"])


## Shows/hides doors on the host and works out the new zombie paths.
## (Other computers open their doors from the synced state.)
func _apply_doors() -> void:
	main.apply_doors(open_doors)
	main.world.bake_navigation_mesh(true)


func _buy_wall_gun(id: int, w: Dictionary) -> void:
	var p = players[id]
	var weapon: String = w["weapon"]
	if not weapon in p["weapons"]:
		if not _spend(id, w["cost"]):
			return
		p["weapons"].append(weapon)
		_event(id, "give_weapon", weapon)
	else:
		if not _spend(id, w["ammo_cost"]):
			return
		_event(id, "ammo", weapon)
	_event(id, "sound", "buy")


func _buy_perk(id: int, pk: Dictionary) -> void:
	var p = players[id]
	if pk["id"] in p["perks"]:
		_event(id, "announce", "You already have %s" % pk["name"])
		return
	if not _spend(id, price(pk["cost"])):
		return
	p["perks"].append(pk["id"])
	if pk["id"] == "iron_hide":
		p["max_hp"] = p["base_hp"] * 1.6
		p["hp"] += p["base_hp"] * 0.6
	_event(id, "sound", "perk")
	_event(id, "announce", "%s!\n%s" % [pk["name"].to_upper(), pk["info"]])
	print("[host] %s bought perk %s" % [p["name"], pk["id"]])


func _refill_grenades() -> void:
	for id in players:
		var p = players[id]
		p["grenades"] = maxi(p["grenades"], Shop.GRENADES_PER_REFILL)


func _reset_extras() -> void:
	powerups.clear()
	double_left = 0.0
	insta_left = 0.0
	if not open_doors.is_empty():
		open_doors.clear()
		_apply_doors()


# ================================================================ power-ups

func _maybe_drop_powerup(pos: Vector3) -> void:
	if powerups.size() >= 3 or rng.randf() > Shop.POWERUP_CHANCE:
		return
	var kinds: Array = Shop.POWERUPS.keys()
	_drop_powerup(kinds[rng.randi() % kinds.size()], pos)


func _drop_powerup(kind: String, pos: Vector3) -> void:
	powerups.append({"type": kind, "pos": Vector3(pos.x, 0.0, pos.z), "left": Shop.POWERUP_LIFETIME})
	_event_all("sound3d", {"name": "powerup_spawn", "pos": pos})


func _update_powerups(delta: float) -> void:
	double_left = maxf(double_left - delta, 0.0)
	insta_left = maxf(insta_left - delta, 0.0)
	for pu in powerups.duplicate():
		pu["left"] -= delta
		if pu["left"] <= 0.0:
			powerups.erase(pu)
			continue
		for id in players:
			var p = players[id]
			var node = main.get_player_node(id)
			if p["downed"] or p["dead"] or node == null:
				continue
			var offset: Vector3 = node.global_position - pu["pos"]
			if Vector2(offset.x, offset.z).length() < 1.6:
				powerups.erase(pu)
				_apply_powerup(pu["type"], id)
				break


func _apply_powerup(kind: String, id: int) -> void:
	var info: Dictionary = Shop.POWERUPS[kind]
	_event_all("announce", "%s!" % info["name"], 2.5)
	_event_all("sound", "powerup")
	print("[host] Power-up %s picked up by %d" % [kind, id])
	match kind:
		"max_ammo":
			_event_all("max_ammo", 0)
			for pid in players:
				players[pid]["grenades"] = mini(players[pid]["grenades"] + 2, Shop.MAX_GRENADES)
		"double":
			double_left = Shop.POWERUP_DURATION
		"insta":
			insta_left = Shop.POWERUP_DURATION
		"nuke":
			_event_all("nuke", 0)
			for z in main.zombies_root.get_children():
				if not z.dead and z.title == "":
					z.take_damage(1.0e9)
			for pid in players:
				_add_points(players[pid], 400)


# ================================================================ grenades and knife

@rpc("any_peer", "call_local", "reliable")
func request_grenade(origin: Vector3, aim: Vector3) -> void:
	_throw_grenade(_sender(), origin, aim)


## Throws a grenade for player id (real players and AI teammates).
func _throw_grenade(id: int, origin: Vector3, aim: Vector3) -> void:
	if not active or not players.has(id):
		return
	var p = players[id]
	var thrower = main.get_player_node(id)
	if p["dead"] or p["downed"] or p["grenades"] <= 0 or thrower == null:
		return
	if origin.distance_to(thrower.global_position) > 4.0:
		origin = thrower.global_position + Vector3(0, 1.6, 0)
	p["grenades"] -= 1
	# Work out the whole flight now (bounces included), then show it to everyone.
	var space: PhysicsDirectSpaceState3D = main.get_world_3d().direct_space_state
	var pos := origin + aim.normalized() * 0.4
	var vel := aim.normalized() * 15.0 + Vector3(0, 3.0, 0)
	var path := PackedVector3Array([pos])
	var dt := 1.0 / 30.0
	for i in int(GRENADE_FUSE / dt):
		vel.y -= 16.0 * dt
		var next := pos + vel * dt
		var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(pos, next, 1))
		if not hit.is_empty():
			var normal: Vector3 = hit["normal"]
			pos = hit["position"] + normal * 0.08
			vel = vel.bounce(normal) * 0.4
			if vel.length() < 0.5:
				vel = Vector3.ZERO
		else:
			pos = next
		path.append(pos)
	fx_grenade.rpc(id, path)
	get_tree().create_timer(GRENADE_FUSE).timeout.connect(_explode.bind(id, pos))


func _explode(id: int, pos: Vector3) -> void:
	if not active:
		return
	fx_explosion.rpc(pos)
	var difficulty := wave if mode == "endless" else int(Story.CHAPTERS[chapter]["difficulty"])
	var base := 250.0 + 60.0 * difficulty
	var best := 0
	for z in main.zombies_root.get_children():
		if z.dead:
			continue
		var d: float = (z.global_position + Vector3(0, 0.9 * z.size, 0)).distance_to(pos)
		if d > GRENADE_RADIUS:
			continue
		var dmg := base * (1.0 - 0.7 * d / GRENADE_RADIUS)
		if players.has(id):
			best = maxi(best, _hurt_zombie(id, z, dmg, false, ""))
		else:
			z.take_damage(dmg)
	if best > 0 and players.has(id):
		_event(id, "hitmarker", best)


@rpc("any_peer", "call_local", "reliable")
func request_melee(origin: Vector3, aim: Vector3) -> void:
	_melee(_sender(), origin, aim)


## A knife swing for player id (real players and AI teammates).
func _melee(id: int, _origin: Vector3, aim: Vector3) -> void:
	if not active or not players.has(id):
		return
	var p = players[id]
	var node = main.get_player_node(id)
	if p["dead"] or p["downed"] or node == null:
		return
	var flat_aim := Vector3(aim.x, 0, aim.z).normalized()
	var target = null
	var target_dist := INF
	for z in main.zombies_root.get_children():
		if z.dead:
			continue
		var to: Vector3 = z.global_position - node.global_position
		to.y = 0.0
		var dist := to.length()
		if dist > KNIFE_RANGE + 0.35 * z.size or dist >= target_dist:
			continue
		if dist > 0.3 and flat_aim.dot(to.normalized()) < 0.35:
			continue
		target = z
		target_dist = dist
	var hit_pos := Vector3.ZERO
	if target != null:
		hit_pos = target.global_position + Vector3(0, 1.2 * target.size, 0)
		var kind := _hurt_zombie(id, target, KNIFE_DAMAGE, false, "")
		if kind == 2:
			_add_points(p, 80)
		_event(id, "hitmarker", kind)
	fx_melee.rpc(id, target != null, hit_pos)


# ================================================================ test helper

## Testing only (--test-down): knocks player 1 down and prints how they get up.
func run_down_test() -> void:
	if not players.has(1):
		return
	var p = players[1]
	print("[test] downing player 1 (self-revives=%d)" % p["self_revives"])
	damage_player(1, 9999.0)
	for i in 12:
		await get_tree().create_timer(1.0).timeout
		if not players.has(1):
			return
		print("[test] t=%d downed=%s revive=%.2f self_reviving=%s self_revives=%d hp=%d game_over=%s" % [
				i + 1, p["downed"], p["revive"], p["self_reviving"], p["self_revives"], p["hp"], game_over_left >= 0.0])
		if not p["downed"]:
			return


## Testing only (--test-extras): buys everything with free points and uses
## every new feature, printing what happened.
func run_extras_test() -> void:
	var id := multiplayer.get_unique_id()
	if not players.has(id):
		return
	var p = players[id]
	var me = main.get_player_node(id)
	p["points"] = 50000
	var stops := [
		["door chapel", Vector3(0, 0.1, -33.2)],
		["rifle", Vector3(8, 0.1, -46.4)],
		["perk rapid_fire", Vector3(-9, 0.1, -40.6)],
		["door clinic", Vector3(0, 0.1, 33.2)],
		["perk iron_hide", Vector3(9, 0.1, 40.6)],
		["smg", Vector3(-10, 0.1, -0.5)],
		["smg ammo", Vector3(-10, 0.1, -0.5)],
	]
	for stop in stops:
		me.teleport(stop[1])
		await get_tree().create_timer(0.3).timeout
		set_interact(true)
		set_interact(false)
		await get_tree().create_timer(0.2).timeout
		print("[test] %s -> points=%d doors=%s weapons=%s perks=%s max_hp=%d" % [
			stop[0], p["points"], open_doors, p["weapons"], p["perks"], p["max_hp"]])
	for kind in ["double", "insta", "max_ammo"]:
		_drop_powerup(kind, me.global_position)
		await get_tree().create_timer(0.3).timeout
	print("[test] powerups -> double=%.1f insta=%.1f grenades=%d left_on_ground=%d" % [
		double_left, insta_left, p["grenades"], powerups.size()])
	var before := _zombies_alive()
	_apply_powerup("nuke", id)
	print("[test] nuke -> zombies %d -> %d" % [before, _zombies_alive()])
	var aim: Vector3 = -me.global_transform.basis.z
	request_grenade(me.global_position + Vector3(0, 1.6, 0), aim)
	print("[test] grenade thrown -> grenades left %d" % p["grenades"])
	request_melee(me.global_position + Vector3(0, 1.6, 0), aim)
	await get_tree().create_timer(2.0).timeout
	print("[test] extras done, kills=%d points=%d" % [p["kills"], p["points"]])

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


@rpc("authority", "call_local", "reliable")
func fx_grenade(thrower_id: int, path: PackedVector3Array) -> void:
	main.on_fx_grenade(thrower_id, path, GRENADE_FUSE)


@rpc("authority", "call_local", "reliable")
func fx_explosion(pos: Vector3) -> void:
	main.on_fx_explosion(pos)


@rpc("authority", "call_local", "unreliable")
func fx_melee(attacker_id: int, hit: bool, pos: Vector3) -> void:
	main.on_fx_melee(attacker_id, hit, pos)