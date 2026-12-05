extends Node
## The brain of an AI teammate (solo only). It sits inside a survivor
## (player.gd, the same body real players have) and drives it.
##
## Every few frames it decides what matters most:
##   1. A teammate is down: clear the zombies around them, then revive them.
##      If they're about to bleed out, revive straight away whatever happens.
##   2. Otherwise stay near you, in a loose group, and protect you: zombies
##      close to you get shot first, and teammates spread their fire instead
##      of all shooting the same zombie.
##   3. Aim for the head, reload when it's quiet (not mid-fight), knife
##      zombies that get right up close, and throw grenades into big crowds
##      that are far enough from everyone.
##   4. Back away from zombies that get too close (going around walls), and
##      catch up if it ever gets stuck or left far behind.
##   5. When only a few zombies are left and none are in sight, go and find them.
##
## Tweak how good they are with the numbers below.

const Weapons = preload("res://scripts/weapons.gd")

const GRAVITY := 16.0
const RUN_SPEED := 5.0
const SPRINT_SPEED := 7.5
const SIGHT_RANGE := 35.0
const REACTION_TIME := 0.2    # seconds before shooting a new target
const AIM_ERROR := 0.012      # bigger = misses more (grows a little with distance)
const HEADSHOT_CHANCE := 0.65 # how often they go for the head
const FIRE_SLOWDOWN := 1.15   # shoots this much slower than a person could
const TOO_CLOSE := 2.6        # backs away from zombies closer than this
const KNIFE_REACH := 1.9      # knifes zombies closer than this
const KNIFE_COOLDOWN := 0.7
const REVIVE_SEARCH := 40.0   # runs to downed teammates within this distance
const REVIVE_SAFE := 4.0      # clears zombies this close to a downed teammate first
const REVIVE_PANIC := 9.0     # revives anyway when they have less bleed-out time than this
const GRENADE_CROWD := 4      # zombies needed to be worth a grenade
const GRENADE_COOLDOWN := 8.0
const GRENADE_SAFE := 6.5     # never throws a grenade this close to a teammate
const SHOTGUN_RANGE := 25.0   # waits until zombies are this close to use the shotgun
const QUIET_RELOAD := 0.5     # reloads when quiet and the magazine is below this
const LEADER_MAX := 30.0      # teleports to you if stuck this far away
const HUNT_LEFT := 3          # goes looking when this few zombies are left...
const HUNT_AFTER := 5.0       # ...and none have been seen for this many seconds

var main
var body: CharacterBody3D
var id := 0
var weapon := "rifle"
var slot := 0

var agent: NavigationAgent3D
var mag := 0
var mag_size := 1
var reload_left := 0.0
var fire_cooldown := 0.0
var knife_cooldown := 0.0
var grenade_cooldown := 4.0
var think_left := 0.0
var target = null
var target_time := 0.0
var revive_target = null
var revive_id := -1
var guard_revive := false
var aim_pitch := 0.0
var last_goal := Vector3(INF, INF, INF)
var stuck_time := 0.0
var last_spot := Vector3.ZERO
var strafe := 1.0
var strafe_left := 0.0
var unseen_time := 0.0
var hunt_target = null


func setup(main_node, survivor: CharacterBody3D, bot_id: int, gun: String, index: int) -> void:
	main = main_node
	body = survivor
	id = bot_id
	weapon = gun
	slot = index
	mag_size = int(Weapons.DATA[gun]["mag"])
	mag = mag_size


## Switches to a new gun (the director hands out better ones as waves go up).
func set_gun(gun: String) -> void:
	if gun == weapon:
		return
	weapon = gun
	mag_size = int(Weapons.DATA[gun]["mag"])
	mag = mag_size
	reload_left = 0.0
	fire_cooldown = 0.4


func _ready() -> void:
	add_to_group("bot_brains")
	agent = NavigationAgent3D.new()
	agent.path_desired_distance = 0.8
	agent.target_desired_distance = 1.0
	agent.radius = 0.4
	body.add_child.call_deferred(agent)
	last_spot = body.global_position


func _physics_process(delta: float) -> void:
	var director = main.director
	if not director.players.has(id):
		return
	var me: Dictionary = director.players[id]
	me["interact"] = false
	if body.current_weapon != weapon:
		body.current_weapon = weapon
	if body.is_on_floor():
		body.velocity.y = -1.0
	else:
		body.velocity.y -= GRAVITY * delta

	if me["dead"] or me["downed"]:
		body.velocity.x = 0.0
		body.velocity.z = 0.0
		body.move_and_slide()
		target = null
		_publish()
		return

	fire_cooldown -= delta
	knife_cooldown -= delta
	grenade_cooldown -= delta
	strafe_left -= delta
	if strafe_left <= 0.0:
		strafe_left = randf_range(0.8, 1.8)
		strafe = -strafe if randf() < 0.6 else strafe
	if reload_left > 0.0:
		reload_left -= delta
		if reload_left <= 0.0:
			mag = mag_size
	think_left -= delta
	if think_left <= 0.0:
		think_left = 0.15
		_think(director)

	# ---- where to go
	var move := Vector3.ZERO
	var speed := RUN_SPEED
	var reviving := false
	var wants_to_move := false
	if _valid(revive_target):
		var close: bool = _flat_dist(revive_target.global_position) <= director.REVIVE_RANGE - 0.5
		if close and not guard_revive:
			reviving = true
			me["interact"] = true
		elif not close:
			move = _path_towards(revive_target.global_position)
			speed = SPRINT_SPEED if not _valid(target) else RUN_SPEED
			wants_to_move = true
	elif _valid(hunt_target) and not _valid(target):
		move = _path_towards(hunt_target.global_position)
		wants_to_move = true
	else:
		var leader = main.get_player_node(1)
		if leader and not director.players.get(1, {}).get("dead", false):
			var spot: Vector3 = leader.global_position + _group_offset(leader)
			var dist := _flat_dist(spot)
			if dist > 2.5:
				move = _path_towards(spot)
				speed = SPRINT_SPEED if dist > 12.0 and not _valid(target) else RUN_SPEED
				wants_to_move = true
			elif _valid(target):
				# In position and fighting: side-step a little so it's harder to corner.
				move = body.global_transform.basis.x * strafe * 0.45
			if _flat_dist(leader.global_position) > LEADER_MAX and stuck_time > 3.0:
				body.teleport(leader.global_position + _group_offset(leader).limit_length(2.5) + Vector3(0, 0.3, 0))
				stuck_time = 0.0
	if not reviving:
		var threat = _closest_zombie(TOO_CLOSE)
		if threat != null and knife_cooldown > 0.0:
			var away: Vector3 = body.global_position - threat.global_position
			away.y = 0.0
			move = _path_towards(body.global_position + away.normalized() * 3.0)
			speed = RUN_SPEED * 0.85
			wants_to_move = true
	body.velocity.x = move.x * speed
	body.velocity.z = move.z * speed
	body.move_and_slide()
	_check_stuck(delta, wants_to_move)

	# ---- where to look, and fighting
	var look := Vector3.ZERO
	if _valid(target):
		look = target.global_position - body.global_position
	elif reviving:
		look = revive_target.global_position - body.global_position
	elif move.length() > 0.3:
		look = move
	look.y = 0.0
	if look.length() > 0.1:
		body.rotation.y = lerp_angle(body.rotation.y, atan2(-look.x, -look.z), minf(1.0, 12.0 * delta))
	if _valid(target):
		if not _try_knife(director):
			_shoot(director, delta)
	else:
		aim_pitch = lerpf(aim_pitch, 0.0, minf(1.0, 5.0 * delta))
		if reload_left <= 0.0 and mag < int(mag_size * QUIET_RELOAD) and _closest_zombie(12.0) == null:
			_start_reload()
	_publish()


## Every 0.15 s: who needs reviving, and which zombie matters most.
func _think(director) -> void:
	# --- downed teammates
	revive_target = null
	revive_id = -1
	var best := REVIVE_SEARCH
	for pid in director.players:
		if pid == id or not director.players[pid]["downed"]:
			continue
		var node = main.get_player_node(pid)
		if node:
			var d := _flat_dist(node.global_position)
			if d < best:
				best = d
				revive_target = node
				revive_id = pid
	guard_revive = false
	if revive_target != null:
		var bleed: float = director.players[revive_id]["bleed"]
		var danger = _closest_zombie_to(revive_target.global_position, REVIVE_SAFE)
		guard_revive = danger != null and bleed > REVIVE_PANIC

	# --- the zombie to shoot
	var eye := _eye()
	var protect: Vector3 = revive_target.global_position if revive_target != null else _leader_pos()
	var claimed := _claimed_targets()
	var best_zombie = null
	var best_score := INF
	var seen := []
	for z in main.zombies_root.get_children():
		if z.dead or z.age < 1.0:
			continue
		var d: float = z.global_position.distance_to(body.global_position)
		if d > SIGHT_RANGE or not _can_see(eye, z):
			continue
		seen.append(z)
		# Lower score = more urgent. Close to me or to who I'm protecting
		# matters most; fast runners and zombies about to bite come first.
		var near_friend: float = Vector2(z.global_position.x - protect.x, z.global_position.z - protect.z).length()
		var score := minf(d, near_friend * 0.8)
		if z.ztype == "runner":
			score -= 3.0
		if d < 3.5:
			score -= 6.0
		if claimed.get(z, 0) > 0 and d > 6.0:
			score += 4.0 * claimed[z] # let another teammate handle it
		if z == target:
			score -= 1.5 # don't flick between targets
		if score < best_score:
			best_score = score
			best_zombie = z
	if best_zombie != target:
		target = best_zombie
		target_time = 0.0

	# Stragglers: nobody can see the last few zombies, so go and find them.
	unseen_time = 0.0 if not seen.is_empty() else unseen_time + 0.15
	hunt_target = null
	var alive := []
	for z in main.zombies_root.get_children():
		if not z.dead and z.age >= 1.0:
			alive.append(z)
	if revive_target == null and unseen_time > HUNT_AFTER and not alive.is_empty() and alive.size() <= HUNT_LEFT:
		var closest := INF
		for z in alive:
			var d := _flat_dist(z.global_position)
			if d < closest:
				closest = d
				hunt_target = z

	if grenade_cooldown <= 0.0 and seen.size() >= GRENADE_CROWD:
		_try_grenade(director, seen)


func _shoot(director, delta: float) -> void:
	target_time += delta
	var eye := _eye()
	var head_y: float = 1.58 * target.size
	var body_y: float = 1.1 * target.size
	var aim_at: Vector3 = target.global_position + Vector3(0, head_y, 0)
	var dir := (aim_at - eye).normalized()
	aim_pitch = lerpf(aim_pitch, asin(clampf(dir.y, -1.0, 1.0)), minf(1.0, 12.0 * delta))
	if target_time < REACTION_TIME or fire_cooldown > 0.0 or reload_left > 0.0:
		return
	if mag <= 0:
		_start_reload()
		return
	var d = Weapons.DATA[weapon]
	var dist := eye.distance_to(aim_at)
	if int(d["pellets"]) > 1 and dist > SHOTGUN_RANGE:
		return
	# Shotguns and far-away targets: go for the body, it's a surer hit.
	if randf() > HEADSHOT_CHANCE or int(d["pellets"]) > 1 or dist > 25.0:
		aim_at.y = target.global_position.y + body_y
	# Fast zombies move a bit while the shot goes off: aim slightly ahead.
	aim_at += target.velocity * Vector3(1, 0, 1) * 0.06
	dir = (aim_at - eye).normalized()
	var error := AIM_ERROR * (1.0 + dist / 30.0)
	var wobble := Vector3(randf_range(-1, 1), randf_range(-1, 1), randf_range(-1, 1)) * error
	# Aims down the sights (tighter spread) unless sprinting, like a person would.
	var aiming := Vector2(body.velocity.x, body.velocity.z).length() < SPRINT_SPEED - 0.5
	director.bot_shoot(id, eye, (dir + wobble).normalized(), weapon, aiming)
	fire_cooldown = float(d["rate"]) * FIRE_SLOWDOWN
	mag -= 1
	if mag <= 0:
		_start_reload()


func _start_reload() -> void:
	if reload_left > 0.0 or mag >= mag_size:
		return
	reload_left = float(Weapons.DATA[weapon]["reload"]) * 1.1
	Sound.play_at("reload", body.global_position + Vector3(0, 1.2, 0), -10.0, 0.0)


## Knife a zombie that's right in front of us. Returns true if we swung.
func _try_knife(director) -> bool:
	if knife_cooldown > 0.0:
		return false
	var z = _closest_zombie(KNIFE_REACH)
	if z == null:
		return false
	var to: Vector3 = z.global_position - body.global_position
	to.y = 0.0
	director.bot_melee(id, _eye(), to.normalized())
	knife_cooldown = KNIFE_COOLDOWN
	fire_cooldown = maxf(fire_cooldown, 0.3)
	return true


## Throw a grenade where the most zombies are bunched up, if it's safe.
func _try_grenade(director, seen: Array) -> void:
	if int(director.players[id]["grenades"]) <= 0:
		return
	var best_spot := Vector3.ZERO
	var best_count := 0
	for z in seen:
		var d: float = _flat_dist(z.global_position)
		if d < 8.0 or d > 20.0:
			continue
		var count := 0
		for other in seen:
			if other.global_position.distance_to(z.global_position) < 3.5:
				count += 1
		if count > best_count:
			best_count = count
			# Aim where they'll be when it goes off, not where they are now.
			best_spot = z.global_position + z.velocity * Vector3(1, 0, 1) * 1.5
	if best_count < GRENADE_CROWD:
		return
	for pid in director.players:
		var p = director.players[pid]
		var node = main.get_player_node(pid)
		if node and not p["dead"] and node.global_position.distance_to(best_spot) < GRENADE_SAFE:
			return
	var aim := _grenade_aim(best_spot)
	if aim == Vector3.ZERO:
		return
	director.bot_grenade(id, _eye(), aim)
	grenade_cooldown = GRENADE_COOLDOWN
	if main.hud:
		main.hud.announce("%s: Grenade out!" % str(director.players[id]["name"]).replace(" (AI)", ""), 1.5)


## Finds a throw angle that lands near `spot` (same flight as director.gd).
func _grenade_aim(spot: Vector3) -> Vector3:
	var eye := _eye()
	var flat := Vector3(spot.x - eye.x, 0, spot.z - eye.z)
	var want := flat.length() * 0.85 # it rolls a little after landing
	flat = flat.normalized()
	var best := Vector3.ZERO
	var best_err := INF
	for i in 21:
		var pitch := lerpf(-0.35, 0.7, i / 20.0)
		var aim := (flat * cos(pitch) + Vector3.UP * sin(pitch)).normalized()
		var pos := eye + aim * 0.4
		var vel := aim * 15.0 + Vector3(0, 3.0, 0)
		var dt := 1.0 / 30.0
		for s in 60:
			vel.y -= 16.0 * dt
			pos += vel * dt
			if pos.y <= spot.y + 0.1 and vel.y < 0.0:
				break
		var err := absf(Vector2(pos.x - eye.x, pos.z - eye.z).length() - want)
		if err < best_err:
			best_err = err
			best = aim
	return best if best_err < 3.0 else Vector3.ZERO


## Zombies other AI teammates are already shooting, and how many on each.
func _claimed_targets() -> Dictionary:
	var out := {}
	for brain in get_tree().get_nodes_in_group("bot_brains"):
		if brain != self and _valid(brain.target):
			out[brain.target] = out.get(brain.target, 0) + 1
	return out


func _closest_zombie(radius: float):
	return _closest_zombie_to(body.global_position, radius)


func _closest_zombie_to(pos: Vector3, radius: float):
	var best = null
	var best_d := radius
	for z in main.zombies_root.get_children():
		if z.dead or z.age < 1.0:
			continue
		var d: float = Vector2(z.global_position.x - pos.x, z.global_position.z - pos.z).length() - 0.3 * (z.size - 1.0)
		if d < best_d:
			best_d = d
			best = z
	return best


func _can_see(eye: Vector3, z) -> bool:
	var space: PhysicsDirectSpaceState3D = body.get_world_3d().direct_space_state
	for h in [1.55, 1.0]:
		var to: Vector3 = z.global_position + Vector3(0, h * z.size, 0)
		if space.intersect_ray(PhysicsRayQueryParameters3D.create(eye, to, 1)).is_empty():
			return true
	return false


## Notices when it's trying to walk but not getting anywhere.
func _check_stuck(delta: float, wants_to_move: bool) -> void:
	if not wants_to_move:
		stuck_time = 0.0
		last_spot = body.global_position
		return
	stuck_time += delta
	if body.global_position.distance_to(last_spot) > 1.0:
		stuck_time = 0.0
		last_spot = body.global_position
	elif stuck_time > 1.5:
		last_goal = Vector3(INF, INF, INF) # ask for a fresh path
		strafe = -strafe


## Stand behind and to the side of the leader, each teammate in its own spot.
func _group_offset(leader: Node3D) -> Vector3:
	var back := leader.global_transform.basis.z
	var right := leader.global_transform.basis.x
	match slot:
		0:
			return back * 3.0 + right * 2.2
		1:
			return back * 3.0 - right * 2.2
		_:
			return back * 4.5


func _leader_pos() -> Vector3:
	var leader = main.get_player_node(1)
	return leader.global_position if leader else body.global_position


## Direction to walk to reach pos, going around walls when the map allows.
func _path_towards(pos: Vector3) -> Vector3:
	var direct := pos - body.global_position
	direct.y = 0.0
	if agent == null or not agent.is_inside_tree():
		return direct.normalized()
	if pos.distance_to(last_goal) > 1.0:
		agent.target_position = pos
		last_goal = pos
	var next := agent.get_next_path_position() - body.global_position
	next.y = 0.0
	if next.length() < 0.05 or direct.length() < 2.0:
		return direct.normalized()
	return next.normalized()


func _eye() -> Vector3:
	return body.global_position + Vector3(0, 1.6, 0)


## The body glides to these on every frame (see player.gd).
func _publish() -> void:
	body.net_pos = body.global_position
	body.net_rot = body.rotation.y
	body.net_pitch = aim_pitch


func _flat_dist(pos: Vector3) -> float:
	return Vector2(pos.x - body.global_position.x, pos.z - body.global_position.z).length()


func _valid(node) -> bool:
	return node != null and is_instance_valid(node) and node.is_inside_tree() and not node.get("dead")
