extends Node3D
## Rain, splashes, lightning and thunder. Everything is made in code.
##
## The rain only exists in a box around whoever is watching (it follows the
## camera), so it costs the same anywhere on the map. Raindrops are lit by
## the lamps and flashlights, so you mostly see them in the light, like real
## rain at night. Each computer runs its own weather (it's just for looks).
##
## Turn it off in Settings ("Rain and thunder"). The graphics quality decides
## how many drops there are and whether they stop at roofs and splash.

const Surfaces = preload("res://scripts/surfaces.gd")

const AREA := 22.0          # rain falls in a box this wide around the camera
const HEIGHT := 16.0        # drops start this far above the camera
const FALL_SPEED := 20.0
const DROPS := [1200, 3000, 5000, 8000]   # per graphics quality (low..ultra)
const LIGHTNING_EVERY := [18.0, 45.0]     # seconds between flashes (random)

var env: Environment
var moon: DirectionalLight3D
var sky_mat: ProceduralSkyMaterial
var rain: GPUParticles3D
var splashes: GPUParticles3D
var roofs: GPUParticlesCollisionHeightField3D
var rain_sound: AudioStreamPlayer
var enabled := true
var lightning_left := 12.0
var flash := 0.0            # 0..1, how bright the current lightning flash is
var flash_steps := []       # [time, brightness] of the flickers in one strike
var flash_time := 0.0
var base_moon := 0.3
var base_sky := 1.0
var base_ambient := 0.45


func setup(environment: Environment, moon_light: DirectionalLight3D) -> void:
	env = environment
	moon = moon_light
	sky_mat = env.sky.sky_material as ProceduralSkyMaterial if env.sky else null
	base_moon = moon.light_energy
	base_ambient = env.ambient_light_energy
	if sky_mat:
		base_sky = sky_mat.energy_multiplier


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS # rain keeps falling in the menu and when paused
	rain = _make_rain()
	add_child(rain)
	splashes = _make_splashes()
	add_child(splashes)
	roofs = GPUParticlesCollisionHeightField3D.new()
	roofs.size = Vector3(AREA * 2.2, HEIGHT * 2.0 + 4.0, AREA * 2.2)
	roofs.resolution = GPUParticlesCollisionHeightField3D.RESOLUTION_256
	roofs.update_mode = GPUParticlesCollisionHeightField3D.UPDATE_MODE_WHEN_MOVED
	roofs.follow_camera_enabled = true
	add_child(roofs)
	rain_sound = AudioStreamPlayer.new()
	rain_sound.bus = "SFX"
	rain_sound.volume_db = -9.0
	if Sound.streams.has("rain"):
		var stream: AudioStreamWAV = Sound.streams["rain"].duplicate()
		stream.loop_mode = AudioStreamWAV.LOOP_FORWARD
		stream.loop_begin = 0
		stream.loop_end = int(stream.get_length() * stream.mix_rate)
		rain_sound.stream = stream
	add_child(rain_sound)
	lightning_left = randf_range(8.0, 16.0)


## Called from main.gd's apply_graphics() after it sets the base look.
func apply(quality: int, rain_on: bool) -> void:
	enabled = rain_on
	quality = clampi(quality, 0, 3)
	rain.amount = DROPS[quality]
	rain.emitting = enabled
	rain.visible = enabled
	# Drops stop at roofs (medium and up), splashes on the ground (high and up).
	roofs.visible = enabled and quality >= 1
	(rain.process_material as ParticleProcessMaterial).collision_mode = (
			ParticleProcessMaterial.COLLISION_HIDE_ON_CONTACT if quality >= 1 else ParticleProcessMaterial.COLLISION_DISABLED)
	splashes.emitting = enabled and quality >= 2
	splashes.visible = enabled and quality >= 2
	splashes.amount = 260 if quality == 2 else 420
	if enabled and rain_sound.stream and not rain_sound.playing:
		rain_sound.play()
	elif not enabled:
		rain_sound.stop()
	# Rain makes everything wetter and the air thicker.
	Surfaces.set_wetness(1.0 if enabled else 0.0)
	if enabled:
		env.fog_density *= 1.25
		env.volumetric_fog_density = 0.03
	else:
		env.volumetric_fog_density = 0.022


func _process(delta: float) -> void:
	var cam := get_viewport().get_camera_3d()
	if cam:
		# Keep the rain box over the camera, a little ahead of where it's looking.
		var ahead := -cam.global_transform.basis.z
		ahead.y = 0.0
		var spot := cam.global_position + ahead.normalized() * 4.0
		rain.global_position = spot + Vector3(0, HEIGHT, 0)
		splashes.global_position = Vector3(spot.x, 0.03, spot.z)
	_update_lightning(delta)


func _update_lightning(delta: float) -> void:
	lightning_left -= delta
	if lightning_left <= 0.0 and enabled:
		lightning_left = randf_range(LIGHTNING_EVERY[0], LIGHTNING_EVERY[1])
		_strike()
	if not flash_steps.is_empty():
		flash_time += delta
		flash = 0.0
		for s in flash_steps:
			var age: float = flash_time - s[0]
			if age >= 0.0 and age < 0.12:
				flash = maxf(flash, s[1] * (1.0 - age / 0.12))
		if flash_time > 1.5:
			flash_steps.clear()
			flash = 0.0
	moon.light_energy = base_moon + flash * 5.0
	env.ambient_light_energy = base_ambient + flash * 1.5
	if sky_mat:
		sky_mat.energy_multiplier = base_sky + flash * 12.0


## A lightning strike: a few quick flickers, then thunder (later if it's far).
func _strike() -> void:
	flash_steps = [[0.0, 1.0], [0.18, 0.6], [0.32, 0.9]]
	if randf() < 0.5:
		flash_steps.append([0.6, 0.4])
	flash_time = 0.0
	var distance := randf_range(0.2, 1.0) # 0 = close, 1 = far
	var close := distance < 0.45
	get_tree().create_timer(0.3 + distance * 3.0, true, false, true).timeout.connect(func():
		Sound.play("thunder_1" if close else "thunder_2", -2.0 - distance * 8.0, 0.08))


func _make_rain() -> GPUParticles3D:
	var p := GPUParticles3D.new()
	p.amount = DROPS[2]
	p.lifetime = (HEIGHT + 4.0) / FALL_SPEED
	p.preprocess = p.lifetime
	p.local_coords = false
	p.fixed_fps = 0
	p.visibility_aabb = AABB(Vector3(-AREA, -HEIGHT - 6.0, -AREA), Vector3(AREA * 2.0, HEIGHT + 12.0, AREA * 2.0))
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pm.emission_box_extents = Vector3(AREA, 1.0, AREA)
	pm.direction = Vector3(0.08, -1.0, 0.04) # a light wind
	pm.spread = 2.0
	pm.initial_velocity_min = FALL_SPEED * 0.9
	pm.initial_velocity_max = FALL_SPEED * 1.1
	pm.gravity = Vector3.ZERO
	pm.scale_min = 0.7
	pm.scale_max = 1.3
	pm.collision_mode = ParticleProcessMaterial.COLLISION_HIDE_ON_CONTACT
	p.process_material = pm
	var quad := QuadMesh.new()
	quad.size = Vector2(0.022, 0.85)
	var mat := StandardMaterial3D.new()
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_FIXED_Y
	mat.billboard_keep_scale = true
	mat.albedo_color = Color(0.85, 0.9, 1.0, 0.38)
	mat.roughness = 0.2
	mat.emission_enabled = true # just visible in the dark; bright in lamp light
	mat.emission = Color(0.1, 0.12, 0.15)
	# Drops right in front of your eyes fade out instead of looking huge.
	mat.distance_fade_mode = BaseMaterial3D.DISTANCE_FADE_PIXEL_ALPHA
	mat.distance_fade_min_distance = 0.6
	mat.distance_fade_max_distance = 3.0
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	quad.material = mat
	p.draw_pass_1 = quad
	return p


func _make_splashes() -> GPUParticles3D:
	var p := GPUParticles3D.new()
	p.amount = 260
	p.lifetime = 0.3
	p.local_coords = false
	p.visibility_aabb = AABB(Vector3(-14, -1, -14), Vector3(28, 3, 28))
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pm.emission_box_extents = Vector3(12, 0, 12)
	pm.direction = Vector3.UP
	pm.spread = 50.0
	pm.initial_velocity_min = 0.6
	pm.initial_velocity_max = 1.6
	pm.gravity = Vector3(0, -9.8, 0)
	var curve := Curve.new()
	curve.add_point(Vector2(0.0, 0.4))
	curve.add_point(Vector2(0.3, 1.0))
	curve.add_point(Vector2(1.0, 0.0))
	var scale_tex := CurveTexture.new()
	scale_tex.curve = curve
	pm.scale_curve = scale_tex
	p.process_material = pm
	var quad := QuadMesh.new()
	quad.size = Vector2(0.05, 0.05)
	var mat := StandardMaterial3D.new()
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	mat.billboard_keep_scale = true
	mat.albedo_color = Color(0.85, 0.9, 1.0, 0.45)
	mat.emission_enabled = true
	mat.emission = Color(0.04, 0.05, 0.06)
	quad.material = mat
	p.draw_pass_1 = quad
	return p
