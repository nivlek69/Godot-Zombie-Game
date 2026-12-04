extends RefCounted
## Small helpers for making simple shapes, and the bullet effects
## (tracers and impact puffs). Everything here is placeholder art made
## from boxes and spheres, until real models are added.


static func box(size: Vector3) -> BoxMesh:
	var m := BoxMesh.new()
	m.size = size
	return m


static func sphere(radius: float) -> SphereMesh:
	var m := SphereMesh.new()
	m.radius = radius
	m.height = radius * 2.0
	m.radial_segments = 16
	m.rings = 8
	return m


static func cylinder(radius: float, height: float) -> CylinderMesh:
	var m := CylinderMesh.new()
	m.top_radius = radius
	m.bottom_radius = radius
	m.height = height
	m.radial_segments = 20
	return m


static func capsule(radius: float, height: float) -> CapsuleMesh:
	var m := CapsuleMesh.new()
	m.radius = radius
	m.height = height
	return m


static func add_mesh(parent: Node, mesh: Mesh, color: Color, pos: Vector3, glow: bool = false) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.roughness = 0.85
	if glow:
		mat.emission_enabled = true
		mat.emission = color
		mat.emission_energy_multiplier = 3.0
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = pos
	parent.add_child(mi)
	return mi


## A quick streak of light from the gun to where the bullet landed.
static func tracer(parent: Node, from: Vector3, to: Vector3) -> void:
	var length := from.distance_to(to)
	if length < 0.3:
		return
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = Color(1.0, 0.85, 0.5, 0.7)
	var mi := MeshInstance3D.new()
	mi.mesh = box(Vector3(0.012, 0.012, length))
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	var direction := (to - from).normalized()
	var up := Vector3.UP if absf(direction.dot(Vector3.UP)) < 0.99 else Vector3.RIGHT
	mi.look_at_from_position((from + to) * 0.5, to, up)
	var tween := mi.create_tween()
	tween.tween_property(mat, "albedo_color:a", 0.0, 0.07)
	tween.tween_callback(mi.queue_free)


## kind: 0 = hit a wall, 1 = hit a zombie, 2 = killed a zombie.
## dir is the way the bullet was going (blood sprays out that way).
static func impact(parent: Node, pos: Vector3, kind: int, dir: Vector3 = Vector3.ZERO) -> void:
	if kind == 0:
		var back := -dir if dir != Vector3.ZERO else Vector3.UP
		particles(parent, pos, back, 10, Color(0.55, 0.52, 0.48), 0.035, 1.2, 0.5, 45.0, false)
		particles(parent, pos, back, 4, Color(1.0, 0.75, 0.3), 0.012, 5.0, 0.18, 60.0, true)
		return
	var spray := dir if dir != Vector3.ZERO else Vector3.UP
	if kind == 1:
		particles(parent, pos, spray, 10, Color(0.42, 0.0, 0.0), 0.035, 3.0, 0.6, 35.0, false)
		particles(parent, pos, -spray, 4, Color(0.5, 0.02, 0.02), 0.03, 1.5, 0.4, 50.0, false)
	else:
		particles(parent, pos, spray, 26, Color(0.38, 0.0, 0.0), 0.045, 4.0, 0.8, 45.0, false)
		particles(parent, pos, Vector3.UP, 10, Color(0.3, 0.0, 0.0), 0.06, 2.0, 0.7, 70.0, false)
		blood_pool(parent, Vector3(pos.x, 0.015, pos.z))


## A one-off burst of little pieces (blood, dust, sparks).
static func particles(parent: Node, pos: Vector3, dir: Vector3, count: int, color: Color, piece: float,
		speed: float, life: float, spread: float, glow: bool) -> void:
	var p := CPUParticles3D.new()
	p.one_shot = true
	p.amount = count
	p.lifetime = life
	p.explosiveness = 0.95
	p.direction = dir.normalized()
	p.spread = spread
	p.initial_velocity_min = speed * 0.4
	p.initial_velocity_max = speed
	p.gravity = Vector3(0, -12.0, 0)
	p.scale_amount_min = 0.5
	p.scale_amount_max = 1.3
	var mesh := BoxMesh.new()
	mesh.size = Vector3.ONE * piece
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.roughness = 0.3
	if glow:
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.emission_enabled = true
		mat.emission = color
		mat.emission_energy_multiplier = 4.0
	mesh.material = mat
	p.mesh = mesh
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	p.position = pos
	parent.add_child(p)
	p.emitting = true
	p.finished.connect(p.queue_free)


## A dark puddle on the ground that fades away.
static func blood_pool(parent: Node, pos: Vector3) -> void:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.22, 0.0, 0.0, 0.9)
	mat.roughness = 0.15
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	var mi := MeshInstance3D.new()
	var disc := CylinderMesh.new()
	disc.top_radius = randf_range(0.35, 0.6)
	disc.bottom_radius = disc.top_radius
	disc.height = 0.01
	disc.radial_segments = 12
	mi.mesh = disc
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.position = pos
	mi.scale = Vector3(randf_range(0.8, 1.3), 1, randf_range(0.8, 1.3))
	mi.rotation.y = randf() * TAU
	parent.add_child(mi)
	var tween := mi.create_tween()
	tween.tween_interval(12.0)
	tween.tween_property(mat, "albedo_color:a", 0.0, 3.0)
	tween.tween_callback(mi.queue_free)


## Muzzle flash: a bright core, a flame pointing forward and a few spikes.
## Shown for a moment after each shot.
static func muzzle_flash() -> Node3D:
	var f := Node3D.new()
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	mat.albedo_color = Color(1.0, 0.7, 0.3)
	var core := MeshInstance3D.new()
	core.mesh = sphere(0.04)
	core.material_override = mat
	f.add_child(core)
	var flame := MeshInstance3D.new()
	flame.mesh = sphere(0.035)
	flame.material_override = mat
	flame.scale = Vector3(0.8, 0.8, 3.0)
	flame.position.z = -0.08
	f.add_child(flame)
	for i in 4:
		var spike := MeshInstance3D.new()
		spike.mesh = box(Vector3(0.008, 0.11, 0.008))
		spike.material_override = mat
		spike.rotation.z = i * PI / 4.0 + PI / 8.0
		spike.position.z = -0.02
		f.add_child(spike)
	for c in f.get_children():
		c.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var light := OmniLight3D.new()
	light.light_color = Color(1.0, 0.75, 0.4)
	light.light_energy = 4.0
	light.omni_range = 7.0
	f.add_child(light)
	f.visible = false
	return f