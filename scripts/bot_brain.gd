extends Node
## The brain of an AI teammate (solo mode only). It sits inside a survivor
## (player.gd, the same body real players have) and drives it:
##
##   1. If a teammate is down, run over and hold "revive" next to them.
##   2. Otherwise stay near you, in a loose group.
##   3. Shoot the nearest zombie it can see, with a short reaction time,
##      a bit of inaccuracy, and reloads.
##   4. Back away from zombies that get too close.
##
## Tweak how good they are with the numbers below.

const Weapons = preload("res://scripts/weapons.gd")

const GRAVITY := 16.0
const RUN_SPEED := 5.0
const SPRINT_SPEED := 7.5
const SIGHT_RANGE := 30.0
const REACTION_TIME := 0.35   # seconds before shooting a new target
const AIM_ERROR := 0.03       # bigger = misses more
const FIRE_SLOWDOWN := 1.4    # shoots this much slower than a person could
const TOO_CLOSE := 3.0        # backs away from zombies closer than this
const REVIVE_SEARCH := 35.0   # runs to downed teammates within this distance

var main
var body: CharacterBody3D
var id := 0
var weapon := "rifle"
var slot := 0

var agent: NavigationAgent3D
var mag := 0
var reload_left := 0.0
var fire_cooldown := 0.0
var think_left := 0.0
var target = null
var target_time := 0.0
var revive_target = null
var aim_pitch := 0.0
var last_goal := Vector3(INF, INF, INF)


func setup(main_node, survivor: CharacterBody3D, bot_id: int, gun: String, index: int) -> void:
	main = main_node
	body = survivor
	id = bot_id
	weapon = gun
	slot = index
	mag = int(Weapons.DATA[gun]["mag"])


func _ready() -> void:
	agent = NavigationAgent3D.new()
	agent.path_desired_distance = 0.8
	agent.target_desired_distance = 1.0
	agent.radius = 0.4
	body.add_child.call_deferred(agent)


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
		_publish()
		return

	fire_cooldown -= delta
	if reload_left > 0.0:
		reload_left -= delta
		if reload_left <= 0.0:
			mag = int(Weapons.DATA[weapon]["mag"])
	think_left -= delta
	if think_left <= 0.0:
		think_left = 0.2
		_think(director)

	# ---- where to go
	var move := Vector3.ZERO
	var speed := RUN_SPEED
	var reviving := false
	if _valid(revive_target):
		if _flat_dist(revive_target.global_position) <= director.REVIVE_RANGE - 0.5:
			reviving = true
			me["interact"] = true
		else:
			move = _path_towards(revive_target.global_position)
			speed = SPRINT_SPEED
	else:
		var leader = main.get_player_node(1)
		if leader and not director.players.get(1, {}).get("dead", false):
			var spot: Vector3 = leader.global_position + _group_offset(leader)
			var dist := _flat_dist(spot)
			if dist > 2.5:
				move = _path_towards(spot)
				speed = SPRINT_SPEED if dist > 12.0 else RUN_SPEED
		if _valid(target) and _flat_dist(target.global_position) < TOO_CLOSE * target.size:
			var away: Vector3 = body.global_position - target.global_position
			away.y = 0.0
			move = away.normalized()
			speed = RUN_SPEED * 0.8
	body.velocity.x = move.x * speed
	body.velocity.z = move.z * speed
	body.move_and_slide()

	# ---- where to look, and shooting
	var look := Vector3.ZERO
	if reviving:
		look = revive_target.global_position - body.global_position
	elif _valid(target):
		look = target.global_position - body.global_position
	elif move.length() > 0.1:
		look = move
	look.y = 0.0
	if look.length() > 0.1:
		body.rotation.y = lerp_angle(body.rotation.y, atan2(-look.x, -look.z), minf(1.0, 10.0 * delta))
	if _valid(target) and not reviving:
		_shoot(director, delta)
	else:
		aim_pitch = lerpf(aim_pitch, 0.0, minf(1.0, 5.0 * delta))
	_publish()


## Every 0.2 s: who needs reviving, and which zombie to shoot.
func _think(director) -> void:
	revive_target = null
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

	var eye := body.global_position + Vector3(0, 1.6, 0)
	var best_zombie = null
	var best_dist := SIGHT_RANGE
	for z in main.zombies_root.get_children():
		if z.dead or z.age < 1.0:
			continue
		var d: float = z.global_position.distance_to(body.global_position)
		if d < best_dist and _can_see(eye, z):
			best_dist = d
			best_zombie = z
	if best_zombie != target:
		target = best_zombie
		target_time = 0.0


func _shoot(director, delta: float) -> void:
	target_time += delta
	var eye := body.global_position + Vector3(0, 1.6, 0)
	var aim_at: Vector3 = target.global_position + Vector3(0, 1.15 * target.size, 0)
	var dir := (aim_at - eye).normalized()
	aim_pitch = lerpf(aim_pitch, asin(clampf(dir.y, -1.0, 1.0)), minf(1.0, 10.0 * delta))
	if target_time < REACTION_TIME or fire_cooldown > 0.0 or reload_left > 0.0:
		return
	if randf() < 0.3:
		aim_at.y = target.global_position.y + 1.6 * target.size # go for the head sometimes
		dir = (aim_at - eye).normalized()
	var wobble := Vector3(randf_range(-1, 1), randf_range(-1, 1), randf_range(-1, 1)) * AIM_ERROR
	var d = Weapons.DATA[weapon]
	director.bot_shoot(id, eye, (dir + wobble).normalized(), weapon)
	fire_cooldown = float(d["rate"]) * FIRE_SLOWDOWN
	mag -= 1
	if mag <= 0:
		reload_left = float(d["reload"]) * 1.2
		Sound.play_at("reload", body.global_position + Vector3(0, 1.2, 0), -10.0, 0.0)


func _can_see(eye: Vector3, z) -> bool:
	var to: Vector3 = z.global_position + Vector3(0, 1.2 * z.size, 0)
	var space: PhysicsDirectSpaceState3D = body.get_world_3d().direct_space_state
	return space.intersect_ray(PhysicsRayQueryParameters3D.create(eye, to, 1)).is_empty()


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


## The body glides to these on every frame (see player.gd).
func _publish() -> void:
	body.net_pos = body.global_position
	body.net_rot = body.rotation.y
	body.net_pitch = aim_pitch


func _flat_dist(pos: Vector3) -> float:
	return Vector2(pos.x - body.global_position.x, pos.z - body.global_position.z).length()


func _valid(node) -> bool:
	return node != null and is_instance_valid(node) and node.is_inside_tree() and not node.get("dead")
