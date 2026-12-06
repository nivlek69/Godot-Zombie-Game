extends RefCounted
## Builds the map: an abandoned town square at night, walled in, with
## houses, wrecked cars, low walls, a small graveyard and flickering lamps.
## The Mystery Crate sits in the middle.
##
## Everything is a plain box for now. Every computer builds the same map,
## so it doesn't need to be sent over the network.

const Surfaces = preload("res://scripts/surfaces.gd")
const Fx = preload("res://scripts/fx.gd")
const Story = preload("res://scripts/story.gd")
const Shop = preload("res://scripts/shop.gd")
const Weapons = preload("res://scripts/weapons.gd")

const CRATE_POS := Vector3(0, 0, 0)

const PLAYER_SPAWNS := [
	Vector3(3, 0.1, 3), Vector3(-3, 0.1, 3), Vector3(3, 0.1, -3), Vector3(-3, 0.1, -3),
	Vector3(4.5, 0.1, 0), Vector3(-4.5, 0.1, 0), Vector3(0, 0.1, 4.5), Vector3(0, 0.1, -4.5),
]

const ZOMBIE_SPAWNS := [
	Vector3(-31, 0.1, -31), Vector3(31, 0.1, -31), Vector3(-31, 0.1, 31), Vector3(31, 0.1, 31),
	Vector3(0, 0.1, -31), Vector3(0, 0.1, 31), Vector3(-31, 0.1, -4), Vector3(31, 0.1, 0),
	Vector3(-31, 0.1, 22), Vector3(10, 0.1, 31),
]

const WALL := Color(0.22, 0.22, 0.24)
const HOUSE := Color(0.28, 0.24, 0.21)
const CAR := Color(0.25, 0.08, 0.07)
const CRATE := Color(0.35, 0.27, 0.16)
const STONE := Color(0.38, 0.38, 0.4)
const GROUND := Color(0.1, 0.1, 0.11)

## Which realistic surface (surfaces.gd) each block colour gets.
## Colours not listed here keep a plain look.
const SURFACE_FOR := {
	WALL: "concrete", HOUSE: "plaster", CAR: "paint", CRATE: "wood", STONE: "stone",
	GROUND: "asphalt", Color(0.11, 0.12, 0.1): "dirt", Color(0.12, 0.11, 0.11): "asphalt",
	Color(0.12, 0.16, 0.25): "paint", Color(0.2, 0.2, 0.18): "paint",
	Color(0.33, 0.31, 0.3): "stone", Color(0.6, 0.62, 0.6): "plaster",
	Color(0.85, 0.85, 0.82): "metal", Color(0.3, 0.2, 0.12): "wood",
	Color(0.15, 0.15, 0.15): "metal", Color(0.2, 0.2, 0.22): "metal",
	Color(0.35, 0.3, 0.12): "metal", Color(0.3, 0.3, 0.32): "metal",
}
## [center, size, colour] for every solid block.
const BLOCKS := [
	# Outer walls
	# (north and south walls have a gap in the middle for the doors in shop.gd)
	[Vector3(-19, 2.5, -35), Vector3(33, 5, 1), WALL],
	[Vector3(19, 2.5, -35), Vector3(33, 5, 1), WALL],
	[Vector3(-19, 2.5, 35), Vector3(33, 5, 1), WALL],
	[Vector3(19, 2.5, 35), Vector3(33, 5, 1), WALL],
	# Chapel Yard (north, behind a door)
	[Vector3(-12.5, 2.5, -44.5), Vector3(1, 5, 19), WALL],
	[Vector3(12.5, 2.5, -44.5), Vector3(1, 5, 19), WALL],
	[Vector3(0, 2.5, -54), Vector3(26, 5, 1), WALL],
	[Vector3(-1, 3, -50), Vector3(8, 6, 6), Color(0.33, 0.31, 0.3)],
	[Vector3(-1, 6.5, -50), Vector3(0.3, 1.6, 0.3), STONE],
	[Vector3(-1, 6.8, -50), Vector3(1.0, 0.3, 0.3), STONE],
	[Vector3(6, 0.5, -42), Vector3(0.7, 1, 0.2), STONE],
	[Vector3(-5, 0.5, -43), Vector3(0.7, 1, 0.2), STONE],
	[Vector3(3, 0.45, -44.5), Vector3(0.7, 0.9, 0.2), STONE],
	# Clinic Lot (south, behind a door)
	[Vector3(-12.5, 2.5, 44.5), Vector3(1, 5, 19), WALL],
	[Vector3(12.5, 2.5, 44.5), Vector3(1, 5, 19), WALL],
	[Vector3(0, 2.5, 54), Vector3(26, 5, 1), WALL],
	[Vector3(1, 3, 50), Vector3(8, 6, 6), Color(0.6, 0.62, 0.6)],
	[Vector3(1, 4, 46.9), Vector3(1.6, 0.4, 0.1), Color(0.7, 0.1, 0.1)],
	[Vector3(1, 4, 46.85), Vector3(0.4, 1.6, 0.1), Color(0.7, 0.1, 0.1)],
	[Vector3(-6, 0.8, 40), Vector3(2.2, 1.6, 5), Color(0.85, 0.85, 0.82)],
	[Vector3(5, 0.6, 39), Vector3(1.2, 1.2, 1.2), CRATE],
	[Vector3(-35, 2.5, 0), Vector3(1, 5, 71), WALL],
	[Vector3(35, 2.5, 0), Vector3(1, 5, 71), WALL],
	# Houses
	[Vector3(-20, 3, -20), Vector3(12, 6, 10), HOUSE],
	[Vector3(20, 3, -22), Vector3(10, 6, 12), HOUSE],
	[Vector3(-22, 3, 20), Vector3(10, 6, 12), HOUSE],
	[Vector3(21, 3, 19), Vector3(12, 6, 10), HOUSE],
	# Wrecked cars
	[Vector3(-6, 0.7, -12), Vector3(2, 1.4, 4.4), CAR],
	[Vector3(9, 0.7, 12.5), Vector3(4.4, 1.4, 2), Color(0.12, 0.16, 0.25)],
	[Vector3(-13, 0.7, 6), Vector3(2, 1.4, 4.4), Color(0.2, 0.2, 0.18)],
	[Vector3(12, 0.7, -8), Vector3(4.4, 1.4, 2), CAR],
	# Low walls you can shoot over
	[Vector3(0, 0.6, -18), Vector3(8, 1.2, 0.5), STONE],
	[Vector3(0, 0.6, 18), Vector3(8, 1.2, 0.5), STONE],
	[Vector3(-18, 0.6, 0), Vector3(0.5, 1.2, 8), STONE],
	[Vector3(18, 0.6, 0), Vector3(0.5, 1.2, 8), STONE],
	# Crates
	[Vector3(6, 0.6, -5), Vector3(1.2, 1.2, 1.2), CRATE],
	[Vector3(6.2, 1.8, -5.1), Vector3(1.1, 1.1, 1.1), CRATE],
	[Vector3(-6, 0.6, 6), Vector3(1.2, 1.2, 1.2), CRATE],
	[Vector3(-7, 0.6, -5), Vector3(1.2, 1.2, 1.2), CRATE],
	[Vector3(25, 0.6, 3), Vector3(1.2, 1.2, 1.2), CRATE],
	[Vector3(-4, 0.6, 26), Vector3(1.2, 1.2, 1.2), CRATE],
	# Graveyard (west side)
	[Vector3(-29, 0.5, 7), Vector3(0.7, 1, 0.2), STONE],
	[Vector3(-31.5, 0.5, 7), Vector3(0.7, 1, 0.2), STONE],
	[Vector3(-29, 0.5, 10), Vector3(0.7, 1, 0.2), STONE],
	[Vector3(-31.5, 0.6, 10), Vector3(0.7, 1.2, 0.2), STONE],
	[Vector3(-29, 0.45, 12.5), Vector3(0.7, 0.9, 0.2), STONE],
]

const LAMPS := [
	Vector3(-8, 0, -8), Vector3(8, 0, -8), Vector3(-8, 0, 8), Vector3(8, 0, 8),
	Vector3(0, 0, -26), Vector3(0, 0, 26), Vector3(-26, 0, 0), Vector3(26, 0, 0),
	Vector3(5, 0, -40), Vector3(-5, 0, 40),
]

## Glowing windows: some houses still have a light on. Who's inside?
const WINDOWS := [
	[Vector3(-20, 3.5, -14.9), Color(1.0, 0.75, 0.35)],
	[Vector3(14.9, 2.0, -20), Color(0.5, 0.8, 1.0)],
	[Vector3(21, 3.8, 13.9), Color(1.0, 0.3, 0.2)],
]


## Builds the map under `parent`. Returns {"region": the navigation region
## that holds the solid parts, "lamps": the street lamp lights}.
static func build(parent: Node3D) -> Dictionary:
	var region := NavigationRegion3D.new()
	region.name = "World"
	var nav := NavigationMesh.new()
	nav.geometry_parsed_geometry_type = NavigationMesh.PARSED_GEOMETRY_STATIC_COLLIDERS
	nav.geometry_collision_mask = 1
	nav.agent_radius = 0.5
	nav.agent_height = 2.0
	nav.agent_max_climb = 0.25
	region.navigation_mesh = nav
	parent.add_child(region)

	# Ground
	solid_box(region, Vector3(0, -0.5, 0), Vector3(80, 1, 80), GROUND)
	solid_box(region, Vector3(0, -0.5, -46), Vector3(26, 1, 18), Color(0.11, 0.12, 0.1))
	solid_box(region, Vector3(0, -0.5, 46), Vector3(26, 1, 18), Color(0.12, 0.11, 0.11))
	for b in BLOCKS:
		solid_box(region, b[0], b[1], b[2])

	# Mystery Crate
	var crate := solid_box(region, CRATE_POS + Vector3(0, 0.5, 0), Vector3(1.6, 1, 1), Color(0.18, 0.1, 0.3))
	Fx.add_mesh(crate, Fx.box(Vector3(1.4, 0.06, 0.8)), Color(0.6, 0.3, 1.0), Vector3(0, 0.52, 0), true)
	var crate_light := OmniLight3D.new()
	crate_light.light_color = Color(0.6, 0.35, 1.0)
	crate_light.light_energy = 1.5
	crate_light.omni_range = 5.0
	crate_light.position = Vector3(0, 1.2, 0)
	crate.add_child(crate_light)
	var crate_label := Label3D.new()
	crate_label.text = "MYSTERY CRATE\n[E]  950 points"
	crate_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	crate_label.font_size = 40
	crate_label.outline_size = 10
	crate_label.pixel_size = 0.006
	crate_label.modulate = Color(0.85, 0.7, 1.0)
	crate_label.position = Vector3(0, 1.4, 0)
	crate.add_child(crate_label)

	# Street lamps
	var lamps := []
	for pos in LAMPS:
		var post := solid_box(region, pos + Vector3(0, 2.25, 0), Vector3(0.2, 4.5, 0.2), Color(0.15, 0.15, 0.15))
		Fx.add_mesh(post, Fx.sphere(0.2), Color(1.0, 0.7, 0.35), Vector3(0, 2.3, 0), true)
		var light := OmniLight3D.new()
		light.light_color = Color(1.0, 0.65, 0.3)
		light.light_energy = 2.0
		light.omni_range = 14.0
		light.shadow_enabled = true
		light.light_size = 0.12            # soft shadow edges
		light.light_volumetric_fog_energy = 1.6 # shines through the fog
		light.shadow_bias = 0.05
		light.distance_fade_enabled = true  # far lamps switch off to save work
		light.distance_fade_begin = 55.0
		light.distance_fade_length = 10.0
		light.position = Vector3(0, 2.1, 0)
		post.add_child(light)
		lamps.append(light)

	for w in WINDOWS:
		Fx.add_mesh(region, Fx.box(Vector3(1.2, 1.0, 1.2)), w[1], w[0], true)

	# Story locations
	var blinkers := []
	var desk := solid_box(region, Story.RADIO + Vector3(0, 0.4, 0), Vector3(1.1, 0.8, 0.7), Color(0.3, 0.2, 0.12))
	Fx.add_mesh(desk, Fx.box(Vector3(0.5, 0.3, 0.3)), Color(0.12, 0.12, 0.1), Vector3(0, 0.55, 0))
	blinkers.append(Fx.add_mesh(desk, Fx.box(Vector3(0.12, 0.08, 0.02)), Color(0.3, 1.0, 0.4), Vector3(0.1, 0.58, -0.16), true))
	var generator := solid_box(region, Story.GENERATOR + Vector3(0, 0.6, 0), Vector3(1.6, 1.2, 1.0), Color(0.35, 0.3, 0.12))
	Fx.add_mesh(generator, Fx.cylinder(0.12, 0.5), Color(0.15, 0.15, 0.15), Vector3(0.5, 0.8, 0))
	var tower := solid_box(region, Story.TOWER + Vector3(0, 6, 0), Vector3(0.6, 12, 0.6), Color(0.3, 0.3, 0.32))
	Fx.add_mesh(tower, Fx.box(Vector3(2.4, 0.15, 0.15)), Color(0.3, 0.3, 0.32), Vector3(0, 4.5, 0))
	Fx.add_mesh(tower, Fx.box(Vector3(0.15, 0.15, 2.4)), Color(0.3, 0.3, 0.32), Vector3(0, 3.0, 0))
	blinkers.append(Fx.add_mesh(tower, Fx.sphere(0.25), Color(1.0, 0.1, 0.05), Vector3(0, 6.2, 0), true))
	Fx.add_mesh(region, Fx.box(Vector3(1.6, 0.08, 1.6)), Color(0.25, 0.27, 0.25), Story.HATCH + Vector3(0, 0.04, 0))
	Fx.add_mesh(region, Fx.box(Vector3(0.3, 4.6, 6)), Color(0.2, 0.22, 0.25), Vector3(34.2, 2.3, Story.GATE.z))
	var gate_label := Label3D.new()
	gate_label.text = "EAST GATE"
	gate_label.font_size = 64
	gate_label.pixel_size = 0.01
	gate_label.modulate = Color(0.8, 0.8, 0.7)
	gate_label.position = Vector3(34.0, 3.8, Story.GATE.z)
	gate_label.rotation_degrees.y = -90
	region.add_child(gate_label)

	# Night sky, fog and moonlight
	# (main.gd's apply_graphics() switches the costly parts on or off
	# depending on the graphics quality setting.)
	var env := Environment.new()
	var sky_mat := ProceduralSkyMaterial.new()
	sky_mat.sky_top_color = Color(0.008, 0.012, 0.025)
	sky_mat.sky_horizon_color = Color(0.05, 0.055, 0.07) # faint glow of a town on the horizon
	sky_mat.ground_bottom_color = Color(0.01, 0.01, 0.012)
	sky_mat.ground_horizon_color = Color(0.05, 0.055, 0.07)
	sky_mat.sun_angle_max = 2.0 # the moon shows as a small soft disc
	sky_mat.sun_curve = 0.05
	var sky := Sky.new()
	sky.sky_material = sky_mat
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.25, 0.3, 0.4)
	env.ambient_light_energy = 0.45
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	# Distance fog (always on) and volumetric fog (light beams and halos).
	env.fog_enabled = true
	env.fog_light_color = Color(0.05, 0.065, 0.085)
	env.fog_density = 0.035
	env.fog_sky_affect = 0.6
	env.volumetric_fog_density = 0.022
	env.volumetric_fog_albedo = Color(0.75, 0.8, 0.9)
	env.volumetric_fog_emission = Color(0.012, 0.016, 0.024) # moonlit haze
	env.volumetric_fog_anisotropy = 0.55 # light scatters forward: halos round lamps
	env.volumetric_fog_length = 60.0
	env.volumetric_fog_sky_affect = 0.3
	env.volumetric_fog_temporal_reprojection_enabled = true
	# Light bounce, contact shadows and reflections.
	env.ssao_radius = 1.2
	env.ssao_intensity = 2.2
	env.ssil_radius = 4.0
	env.ssr_max_steps = 64
	env.ssr_fade_in = 0.1
	env.ssr_fade_out = 2.0
	env.sdfgi_use_occlusion = true
	env.sdfgi_energy = 0.8
	env.sdfgi_cascades = 4
	env.sdfgi_min_cell_size = 0.2
	# Bloom round bright lights, film-like colour.
	env.glow_enabled = true
	env.glow_intensity = 0.7
	env.glow_bloom = 0.04
	env.glow_hdr_threshold = 0.9
	env.glow_blend_mode = Environment.GLOW_BLEND_MODE_SOFTLIGHT
	env.tonemap_mode = Environment.TONE_MAPPER_AGX
	env.tonemap_exposure = 1.1
	env.adjustment_enabled = true
	env.adjustment_contrast = 1.08
	env.adjustment_saturation = 0.85
	var world_env := WorldEnvironment.new()
	world_env.environment = env
	parent.add_child(world_env)

	var moon := DirectionalLight3D.new()
	moon.rotation_degrees = Vector3(-55, 35, 0)
	moon.light_color = Color(0.6, 0.7, 1.0)
	moon.light_energy = 0.3
	moon.shadow_enabled = true
	moon.light_angular_distance = 0.6 # soft moon shadows
	moon.light_volumetric_fog_energy = 0.6
	moon.directional_shadow_max_distance = 70.0
	moon.shadow_blur = 1.5
	parent.add_child(moon)

	var shop := _build_shop(region)
	return {"region": region, "lamps": lamps, "blinkers": blinkers,
		"doors": shop["doors"], "spinners": shop["spinners"], "env": env, "moon": moon,
		"price_labels": shop["price_labels"]}


## Doors, gun pedestals and perk machines (see shop.gd).
static func _build_shop(region: Node3D) -> Dictionary:
	var doors := {}
	var price_labels := []
	for d in Shop.DOORS:
		var size: Vector3 = d["size"]
		var door := solid_box(region, d["pos"] + Vector3(0, size.y / 2.0, 0), size, Color(0.3, 0.2, 0.12))
		for i in 4:
			Fx.add_mesh(door, Fx.box(Vector3(size.x, 0.15, size.z + 0.1)), Color(0.2, 0.2, 0.22), Vector3(0, -1.8 + i * 1.2, 0))
		for side in [-1.0, 1.0]:
			var label := _label(door_text(d, d["cost"]), Color(1.0, 0.85, 0.5))
			price_labels.append([label, "door", d])
			label.billboard = BaseMaterial3D.BILLBOARD_DISABLED
			label.position = Vector3(0, 0.6, side * (size.z / 2.0 + 0.06))
			label.rotation.y = 0.0 if side > 0 else PI
			door.add_child(label)
		doors[d["id"]] = door

	var spinners := []
	for w in Shop.WALL_BUYS:
		var stand := solid_box(region, w["pos"] + Vector3(0, 0.5, 0), Vector3(0.8, 1, 0.8), Color(0.2, 0.2, 0.22))
		Fx.add_mesh(stand, Fx.box(Vector3(0.84, 0.06, 0.84)), Color(0.9, 0.8, 0.4), Vector3(0, 0.5, 0), true)
		var gun: Node3D = load("res://assets/models/gun_%s.glb" % w["weapon"]).instantiate()
		gun.position = Vector3(0, 1.0, 0)
		stand.add_child(gun)
		spinners.append(gun)
		var gun_name: String = Weapons.DATA[w["weapon"]]["name"]
		var label := _label("%s\n%d  (ammo %d)" % [gun_name.to_upper(), w["cost"], w["ammo_cost"]], Color(1.0, 0.9, 0.6))
		label.position = Vector3(0, 1.55, 0)
		stand.add_child(label)

	for pk in Shop.PERKS:
		var col: Color = pk["color"]
		var machine := solid_box(region, pk["pos"] + Vector3(0, 1.1, 0), Vector3(1.1, 2.2, 0.8), col.darkened(0.6))
		Fx.add_mesh(machine, Fx.box(Vector3(0.8, 0.9, 0.05)), col, Vector3(0, 0.35, -0.41), true)
		Fx.add_mesh(machine, Fx.box(Vector3(0.8, 0.9, 0.05)), col, Vector3(0, 0.35, 0.41), true)
		Fx.add_mesh(machine, Fx.box(Vector3(1.15, 0.12, 0.85)), Color(0.8, 0.8, 0.8), Vector3(0, 1.1, 0))
		Fx.add_mesh(machine, Fx.box(Vector3(0.5, 0.15, 0.1)), Color(0.05, 0.05, 0.05), Vector3(0, -0.6, -0.41))
		var glow := OmniLight3D.new()
		glow.light_color = col
		glow.light_energy = 1.2
		glow.omni_range = 4.0
		glow.position = Vector3(0, 0.5, 0)
		machine.add_child(glow)
		var label := _label(perk_text(pk, pk["cost"]), col.lightened(0.4))
		price_labels.append([label, "perk", pk])
		label.position = Vector3(0, 1.6, 0)
		machine.add_child(label)
	return {"doors": doors, "spinners": spinners, "price_labels": price_labels}


static func door_text(d: Dictionary, cost: int) -> String:
	return "%s\n[E]  %d points" % [d["name"].to_upper(), cost]


static func perk_text(pk: Dictionary, cost: int) -> String:
	return "%s\n%s\n[E]  %d points" % [pk["name"].to_upper(), pk["info"], cost]


static func _label(text: String, color: Color) -> Label3D:
	var l := Label3D.new()
	l.text = text
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.font_size = 36
	l.outline_size = 10
	l.pixel_size = 0.0042
	l.modulate = color
	return l


static func solid_box(parent: Node, center: Vector3, size: Vector3, color: Color) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.position = center
	body.collision_layer = 1
	body.collision_mask = 0
	var shape := CollisionShape3D.new()
	var box_shape := BoxShape3D.new()
	box_shape.size = size
	shape.shape = box_shape
	body.add_child(shape)
	Fx.add_mesh(body, Fx.box(size), color, Vector3.ZERO)
	if SURFACE_FOR.has(color):
		Surfaces.apply(body, SURFACE_FOR[color], color)
	parent.add_child(body)
	return body
