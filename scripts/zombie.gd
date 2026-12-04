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
var arms: Node3D
var attack_cooldown := 0.8
var repath_time := 0.0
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

	# Body made of boxes; scaled for bigger kinds.
	visual = Node3D.new()
	visual.scale = Vector3.ONE * size
	visual.position.y = -1.9 * size
	add_child(visual)
	var skin: Color = t["color"]
	var cloth := skin.darkened(0.55)
	Fx.add_mesh(visual, Fx.box(Vector3(0.2, 0.8, 0.22)), cloth, Vector3(-0.13, 0.4, 0))
	Fx.add_mesh(visual, Fx.box(Vector3(0.2, 0.8, 0.22)), cloth, Vector3(0.13, 0.4, 0))
	Fx.add_mesh(visual, Fx.box(Vector3(0.56, 0.7, 0.3)), cloth.lightened(0.15), Vector3(0, 1.15, 0))
	Fx.add_mesh(visual, Fx.sphere(0.21), skin, Vector3(0, 1.66, -0.02))
	Fx.add_mesh(visual, Fx.sphere(0.04), Color(1, 0.1, 0.05), Vector3(-0.08, 1.7, -0.19), true)
	Fx.add_mesh(visual, Fx.sphere(0.04), Color(1, 0.1, 0.05), Vector3(0.08, 1.7, -0.19), true)
	arms = Node3D.new()
	arms.position = Vector3(0, 1.4, 0)
	visual.add_child(arms)
	Fx.add_mesh(arms, Fx.box(Vector3(0.13, 0.13, 0.65)), skin, Vector3(-0.35, 0, -0.3))
	Fx.add_mesh(arms, Fx.box(Vector3(0.13, 0.13, 0.65)), skin, Vector3(0.35, 0, -0.3))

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
	for path in [".:position", ".:rotation", ".:attack_count"]:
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
	# Climb up out of the ground when spawned.
	visual.position.y = lerpf(-1.9 * size, 0.0, clampf(age / RISE_TIME, 0.0, 1.0))
	anim_time += delta * speed * 1.6
	swing = maxf(swing - delta * 4.0, 0.0)
	arms.rotation.x = sin(anim_time) * 0.18 + sin(swing * PI) * 0.9
	if attack_count != seen_attacks:
		seen_attacks = attack_count
		swing = 1.0
		Sound.play_at("zombie_attack", global_position + Vector3(0, 1.2, 0), -2.0)
	groan_timer -= delta
	if groan_timer <= 0.0 and age > RISE_TIME:
		groan_timer = randf_range(3.0, 8.0)
		_groan()
	visual.rotation.z = sin(anim_time * 0.5) * 0.08
	visual.rotation.x = 0.12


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

	var current_speed := speed * (0.3 if flinch > 0.0 else 1.0)
	velocity.x = move_dir.x * current_speed
	velocity.z = move_dir.z * current_speed
	move_and_slide()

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