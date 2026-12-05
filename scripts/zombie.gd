extends CharacterBody3D
## A zombie. Only the host runs the zombie's brain (find the nearest
## survivor, walk to them around obstacles, attack). Everyone else just sees
## where it is through the MultiplayerSynchronizer.

const Fx = preload("res://scripts/fx.gd")

## Zombie kinds. Change numbers here to rebalance.
const TYPES := {
	"walker": {"hp": 100.0, "speed": 2.4, "damage": 20.0, "size": 1.0, "color": Color(0.35, 0.48, 0.3)},
	"runner": {"hp": 55.0, "speed": 5.2, "damage": 12.0, "size": 0.9, "color": Color(0.55, 0.47, 0.33)},
	"brute": {"hp": 550.0, "speed": 1.9, "damage": 45.0, "size": 1.45, "color": Color(0.3, 0.33, 0.45)},
	# Story bosses
	"butcher": {"hp": 2500.0, "speed": 2.6, "damage": 40.0, "size": 1.75, "color": Color(0.5, 0.12, 0.1)},
	"patient_zero": {"hp": 4500.0, "speed": 3.0, "damage": 55.0, "size": 1.9, "color": Color(0.75, 0.75, 0.68)},
}
## 3D models for each kind (walkers pick one of two looks).
const MODELS := {
	"walker": [preload("res://assets/models/zombie_walker_a.glb"), preload("res://assets/models/zombie_walker_b.glb")],
	"runner": [preload("res://assets/models/zombie_runner.glb")],
	"brute": [preload("res://assets/models/zombie_brute.glb")],
	"butcher": [preload("res://assets/models/zombie_butcher.glb")],
	"patient_zero": [preload("res://assets/models/zombie_patient_zero.glb")],
}
## Joints in the models that get animated.
const JOINTS := ["Hips", "Spine", "Head", "ArmL", "ForearmL", "ArmR", "ForearmR", "LegL", "ShinL", "LegR", "ShinR"]
const GRAVITY := 16.0
const RISE_TIME := 1.2

var main
var ztype := "walker"
var hp := 100.0
var max_hp := 100.0
var title := ""
var speed := 2.4
var damage := 20.0
var size := 1.0
var dead := false
## Goes up by one every attack; synced so everyone hears the swipe.
var attack_count := 0
var seen_attacks := 0
var groan_timer := 0.0
var swing := 0.0

var agent: NavigationAgent3D
var visual: Node3D
var joints := {}
var base_rot := {}
var last_pos := Vector3.ZERO
var walk := 0.0
## Jerks back when shot (0..1), shown on every computer.
var hit_jolt := 0.0
var hit_twist := 0.0
## Where the body is in the world (kept for the falling corpse).
var body_xf := Transform3D()
## Where the host says this zombie is; other computers glide towards it.
var net_pos := Vector3.ZERO
var net_rot := 0.0
var attack_cooldown := 0.8
var repath_time := 0.0
var stuck_time := 0.0      # walking into a wall without getting anywhere
var unstick_left := 0.0
var unstick_dir := Vector3.ZERO
var unstick_side := 1.0
var flinch := 0.0
var age := 0.0
var anim_time := 0.0


func setup(data: Dictionary) -> void:
	name = "Zombie%d" % data["id"]
	ztype = data["type"]
	var t = TYPES[ztype]
	var wave: int = data["wave"]
	hp = t["hp"] * (1.0 + 0.15 * (wave - 1)) * float(data.get("hp_mult", 1.0))
	max_hp = hp
	title = str(data.get("title", ""))
	speed = t["speed"] + minf(wave * 0.07, 1.2)
	damage = t["damage"]
	size = t["size"]
	position = data["pos"]
	net_pos = position
	anim_time = float(data["id"])
	collision_layer = 4
	collision_mask = 1
	add_to_group("zombies")

	var shape := CollisionShape3D.new()
	var capsule := CapsuleShape3D.new()
	capsule.radius = 0.35 * size
	capsule.height = 1.8 * size
	shape.shape = capsule
	shape.position.y = 0.9 * size
	add_child(shape)

	# 3D model (made by tools/make_models.gd); scaled for bigger kinds.
	visual = Node3D.new()
	visual.scale = Vector3.ONE * size
	visual.position.y = -1.9 * size
	add_child(visual)
	var variants: Array = MODELS[ztype]
	var model: Node3D = variants[int(data["id"]) % variants.size()].instantiate()
	visual.add_child(model)
	for joint_name in JOINTS:
		var j := model.find_child(joint_name, true, false) as Node3D
		if j:
			joints[joint_name] = j
			base_rot[joint_name] = j.rotation
	if ztype == "runner" and joints.has("Spine"):
		base_rot["Spine"].x -= 0.25
	if title != "":
		var tag := Label3D.new()
		tag.text = title
		tag.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		tag.font_size = 56
		tag.outline_size = 10
		tag.pixel_size = 0.006
		tag.modulate = Color(1.0, 0.35, 0.3)
		tag.position.y = 2.1 * size
		add_child(tag)

	agent = NavigationAgent3D.new()
	agent.path_desired_distance = 1.0
	agent.target_desired_distance = 1.0
	agent.radius = 0.4
	add_child(agent)

	var sync := MultiplayerSynchronizer.new()
	sync.name = "Sync"
	var config := SceneReplicationConfig.new()
	sync.replication_interval = 0.05 # 20 times a second; others smooth between updates
	for path in [".:net_pos", ".:net_rot", ".:attack_count"]:
		var np := NodePath(path)
		config.add_property(np)
		config.property_set_spawn(np, true)
		if path == ".:attack_count":
			config.property_set_replication_mode(np, SceneReplicationConfig.REPLICATION_MODE_ON_CHANGE)
		else:
			config.property_set_replication_mode(np, SceneReplicationConfig.REPLICATION_MODE_ALWAYS)
	sync.replication_config = config
	add_child(sync)


func _ready() -> void:
	groan_timer = randf_range(1.5, 5.0)
	seen_attacks = attack_count
	last_pos = global_position
	if title != "":
		Sound.play_at("boss_roar", global_position, 6.0, 0.0)
	else:
		Sound.play_at("zombie_rise", global_position, -6.0)


func is_headshot(hit_position: Vector3) -> bool:
	return hit_position.y - global_position.y > 1.45 * size


## Host only. Returns true if this hit killed the zombie.
func take_damage(amount: float) -> bool:
	if dead:
		return false
	hp -= amount
	flinch = 0.15
	if hp <= 0.0:
		dead = true
		queue_free()
		return true
	return false


func _process(delta: float) -> void:
	age += delta
	if multiplayer.is_server():
		net_pos = global_position
		net_rot = rotation.y
	else:
		var t := 1.0 - exp(-12.0 * delta)
		if global_position.distance_to(net_pos) > 5.0:
			global_position = net_pos
		else:
			global_position = global_position.lerp(net_pos, t)
		rotation.y = lerp_angle(rotation.y, net_rot, t)	# Climb up out of the ground when spawned.
	visual.position.y = lerpf(-1.9 * size, 0.0, clampf(age / RISE_TIME, 0.0, 1.0))
	# How fast we're moving (works on every PC, not just the host).
	var moved := Vector3(global_position.x - last_pos.x, 0, global_position.z - last_pos.z).length()
	last_pos = global_position
	var target_walk := clampf(moved / maxf(delta, 0.001) / maxf(speed, 0.1), 0.0, 1.0)
	walk = move_toward(walk, target_walk, delta * 4.0)
	anim_time += delta * (2.0 + speed * 1.5 * walk) / size
	swing = maxf(swing - delta * 3.0, 0.0)
	hit_jolt = maxf(hit_jolt - delta * 5.0, 0.0)
	_animate()
	if attack_count != seen_attacks:
		seen_attacks = attack_count
		swing = 1.0
		Sound.play_at("zombie_attack", global_position + Vector3(0, 1.2, 0), -2.0)
	groan_timer -= delta
	if groan_timer <= 0.0 and age > RISE_TIME:
		groan_timer = randf_range(3.0, 8.0)
		_groan()
	visual.rotation.z = sin(anim_time * 0.5) * 0.05
	body_xf = visual.global_transform


## Shambling walk, swaying arms and the attack swipe.
func _animate() -> void:
	var t := anim_time
	var s := sin(t)
	var limp := 0.55 if ztype == "walker" else 1.0
	var reach_up := sin(swing * PI) * 1.0 # arms go up, then slam down
	_pose("LegL", Vector3(s * 0.55 * walk, 0, 0))
	_pose("LegR", Vector3(-s * 0.55 * walk * limp, 0, 0))
	_pose("ShinL", Vector3(-maxf(0.0, cos(t)) * 0.8 * walk, 0, 0))
	_pose("ShinR", Vector3(-maxf(0.0, -cos(t)) * 0.8 * walk * limp, 0, 0))
	_pose("Hips", Vector3(0, s * 0.12 * walk, sin(t) * 0.05))
	var j := hit_jolt * hit_jolt
	_pose("Spine", Vector3(sin(t * 2.0) * 0.04 * walk - reach_up * 0.25 + j * 0.45, -s * 0.1 * walk + j * hit_twist, sin(t * 0.7) * 0.06))
	_pose("Head", Vector3(sin(t * 0.9) * 0.12 + j * 0.4, sin(t * 0.43) * 0.3, sin(t * 0.6) * 0.15 + j * hit_twist))
	_pose("ArmL", Vector3(sin(t * 0.8) * 0.15 - s * 0.15 * walk + reach_up * 0.9, 0, sin(t * 0.5) * 0.08))
	_pose("ArmR", Vector3(cos(t * 0.7) * 0.15 + s * 0.15 * walk + reach_up * 0.9, 0, -sin(t * 0.6) * 0.08))
	_pose("ForearmL", Vector3(sin(t * 1.3) * 0.15 - reach_up * 0.3, 0, 0))
	_pose("ForearmR", Vector3(cos(t * 1.1) * 0.15 - reach_up * 0.3, 0, 0))
	if joints.has("Hips"):
		joints["Hips"].position.y = 0.95 - absf(cos(t)) * 0.04 * walk


func _pose(joint_name: String, offset: Vector3) -> void:
	if joints.has(joint_name):
		joints[joint_name].rotation = base_rot[joint_name] + offset


## When a zombie dies (or is removed) leave a body that falls over and sinks.
func _exit_tree() -> void:
	if visual == null or age < 0.3 or not is_inside_tree():
		return
	var scene := get_tree().current_scene
	if scene == null or scene.is_queued_for_deletion() or not scene.is_inside_tree():
		return
	var corpse := visual.duplicate() as Node3D
	corpse.transform = body_xf
	scene.add_child.call_deferred(corpse)
	var fall_dir := 1.0 if randf() < 0.7 else -1.0
	var tw := get_tree().create_tween()
	tw.tween_property(corpse, "rotation:x", corpse.rotation.x + fall_dir * 1.45, 0.55).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tw.parallel().tween_property(corpse, "rotation:z", corpse.rotation.z + randf_range(-0.3, 0.3), 0.55)
	tw.tween_interval(2.5)
	tw.tween_property(corpse, "position:y", corpse.position.y - 0.8 * size, 1.5)
	tw.tween_callback(corpse.queue_free)


func _physics_process(delta: float) -> void:
	if dead or not multiplayer.is_server():
		return
	if not is_on_floor():
		velocity.y -= GRAVITY * delta
	attack_cooldown -= delta
	flinch = maxf(flinch - delta, 0.0)
	if age < RISE_TIME:
		move_and_slide()
		return

	var target = main.director.nearest_player_node(global_position)
	if target == null:
		velocity.x = 0.0
		velocity.z = 0.0
		move_and_slide()
		return

	var to_target: Vector3 = target.global_position - global_position
	var flat := Vector3(to_target.x, 0, to_target.z)
	var dist := flat.length()
	var reach := 1.3 * size

	repath_time -= delta
	if repath_time <= 0.0:
		agent.target_position = target.global_position
		repath_time = 0.3

	var move_dir := Vector3.ZERO
	if dist > reach * 0.8:
		var next := agent.get_next_path_position()
		move_dir = next - global_position
		move_dir.y = 0
		if dist < 3.0 or move_dir.length() < 0.1:
			move_dir = flat
		move_dir = move_dir.normalized()

	# Caught on a corner? Side-step for a moment, then try the path again.
	if unstick_left > 0.0:
		unstick_left -= delta
		move_dir = (move_dir * 0.3 + unstick_dir).normalized()
	var current_speed := speed * (0.3 if flinch > 0.0 else 1.0)
	velocity.x = move_dir.x * current_speed
	velocity.z = move_dir.z * current_speed
	var before := global_position
	move_and_slide()
	if move_dir.length() > 0.1 and flinch <= 0.0 and before.distance_to(global_position) < current_speed * delta * 0.2:
		stuck_time += delta
		if stuck_time > 0.5:
			stuck_time = 0.0
			unstick_side = -unstick_side
			unstick_dir = move_dir.cross(Vector3.UP).normalized() * unstick_side
			unstick_left = 0.6
			repath_time = 0.0
	else:
		stuck_time = maxf(stuck_time - delta, 0.0)

	var look := move_dir if move_dir.length() > 0.1 else flat.normalized()
	if look.length() > 0.1:
		rotation.y = lerp_angle(rotation.y, atan2(-look.x, -look.z), 8.0 * delta)

	if dist <= reach and absf(to_target.y) < 1.8 and attack_cooldown <= 0.0:
		attack_cooldown = 1.1
		attack_count += 1
		main.director.damage_player(target.peer_id, damage)


func _groan() -> void:
	var pos := global_position + Vector3(0, 1.5 * size, 0)
	match ztype:
		"runner":
			Sound.play_at("screech", pos, -6.0, 0.12)
		"brute":
			Sound.play_at("roar", pos, -2.0, 0.08, 0.9)
		"butcher", "patient_zero":
			Sound.play_at("boss_roar", pos, 2.0, 0.05)
		_:
			Sound.play_at("groan_%d" % randi_range(1, 3), pos, -4.0, 0.15)

## Called when a bullet hits this zombie (for the flinch).
func hit_react(_dir: Vector3) -> void:
	hit_jolt = 1.0
	hit_twist = randf_range(-0.35, 0.35)