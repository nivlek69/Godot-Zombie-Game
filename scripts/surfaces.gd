extends RefCounted
## Realistic-looking surfaces made entirely in code (no downloaded textures).
##
## Each surface is a StandardMaterial3D whose textures are generated from
## noise by Godot itself: colour variation (dirt and stains), roughness
## (shiny wet puddles on the road), and bumps (a normal map). The textures
## are "triplanar": they're projected from the world, so boxes of any size
## get the same scale of detail without stretching.
##
## To add a surface: add an entry to KINDS, then use it in world_builder.gd.

## For each surface:
##   roughness: [smoothest, roughest]. Puddles use the smooth end.
##   scale: how often the pattern repeats (smaller = bigger patches)
##   grit: how fine the bumps are (bigger = finer)
##   stretch: makes the pattern long in one direction (wood grain, planks).
const KINDS := {
	"asphalt": {"rough": [0.06, 0.9], "bump": 0.35, "scale": 0.08, "grit": 0.12, "metal": 0.0, "stretch": Vector3.ONE, "puddles": true},
	"dirt": {"rough": [0.2, 0.95], "bump": 0.6, "scale": 0.1, "grit": 0.12, "metal": 0.0, "stretch": Vector3.ONE, "puddles": true},
	"concrete": {"rough": [0.7, 0.95], "bump": 0.7, "scale": 0.25, "grit": 0.2, "metal": 0.0, "stretch": Vector3.ONE, "puddles": false},
	"plaster": {"rough": [0.65, 0.95], "bump": 0.6, "scale": 0.25, "grit": 0.12, "metal": 0.0, "stretch": Vector3(1, 6, 1), "puddles": false},
	"stone": {"rough": [0.5, 0.9], "bump": 1.4, "scale": 0.6, "grit": 0.12, "metal": 0.0, "stretch": Vector3.ONE, "puddles": false},
	"wood": {"rough": [0.55, 0.85], "bump": 0.9, "scale": 0.7, "grit": 0.08, "metal": 0.0, "stretch": Vector3(1, 10, 1), "puddles": false},
	"paint": {"rough": [0.18, 0.7], "bump": 0.3, "scale": 0.5, "grit": 0.1, "metal": 0.45, "stretch": Vector3.ONE, "puddles": false},
	"metal": {"rough": [0.3, 0.75], "bump": 0.3, "scale": 0.6, "grit": 0.1, "metal": 0.8, "stretch": Vector3.ONE, "puddles": false},
}

static var _textures := {}
static var _materials := {}
static var _wetness := 0.0


## A material for `kind`, tinted `color`. Same kind + colour = shared material.
static func material(kind: String, color: Color) -> StandardMaterial3D:
	var key := "%s/%s" % [kind, color.to_html()]
	if _materials.has(key):
		return _materials[key]
	var k: Dictionary = KINDS[kind]
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color.lightened(0.15)
	mat.albedo_texture = _texture(kind, "albedo")
	mat.roughness = 1.0
	mat.roughness_texture = _texture(kind, "rough")
	mat.metallic = float(k["metal"])
	mat.metallic_specular = 0.5
	mat.normal_enabled = true
	mat.normal_texture = _texture(kind, "normal")
	mat.normal_scale = float(k["bump"])
	mat.uv1_triplanar = true
	mat.uv1_world_triplanar = true
	mat.uv1_triplanar_sharpness = 4.0
	mat.uv1_scale = Vector3.ONE * float(k["scale"]) / Vector3(k["stretch"])
	mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	mat.set_meta("dry_color", mat.albedo_color)
	_materials[key] = mat
	_wet(mat)
	return mat


## Puts a realistic surface on every mesh directly under `node`.
static func apply(node: Node, kind: String, color: Color) -> void:
	for child in node.get_children():
		if child is MeshInstance3D:
			child.material_override = material(kind, color)


static func _texture(kind: String, layer: String) -> Texture2D:
	var key := kind + "/" + layer
	if _textures.has(key):
		return _textures[key]
	var k: Dictionary = KINDS[kind]
	var noise := FastNoiseLite.new()
	noise.seed = hash(kind) % 10000
	noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	noise.fractal_type = FastNoiseLite.FRACTAL_FBM
	var tex := NoiseTexture2D.new()
	tex.width = 512
	tex.height = 512
	tex.seamless = true
	tex.generate_mipmaps = true
	match layer:
		"albedo":
			# Light and dark patches: dirt, stains, worn spots.
			noise.frequency = 0.012
			noise.fractal_octaves = 6
			tex.color_ramp = _ramp([0.0, 1.0], [0.6, 1.0])
		"rough":
			noise.frequency = 0.006
			noise.fractal_octaves = 4
			var smooth: float = k["rough"][0]
			var rough: float = k["rough"][1]
			if k["puddles"]:
				# Low spots are puddles: a sharp edge from mirror-smooth to rough.
				tex.color_ramp = _ramp([0.0, 0.27, 0.34, 1.0], [smooth, smooth, rough, rough])
			else:
				tex.color_ramp = _ramp([0.0, 1.0], [smooth, rough])
		"normal":
			# Fine bumps: grit in the road, pits in stone, grain in wood.
			noise.frequency = float(k["grit"])
			noise.fractal_octaves = 5
			tex.as_normal_map = true
			tex.bump_strength = 4.0
	tex.noise = noise
	_textures[key] = tex
	return tex


static func _ramp(offsets: Array, values: Array) -> Gradient:
	var g := Gradient.new()
	var colors := PackedColorArray()
	for v in values:
		colors.append(Color(v, v, v))
	g.offsets = PackedFloat32Array(offsets)
	g.colors = colors
	return g


## 0 = dry, 1 = soaked by rain: darker and shinier everywhere (puddles are
## always shiny). Called by weather.gd.
static func set_wetness(amount: float) -> void:
	_wetness = clampf(amount, 0.0, 1.0)
	for mat in _materials.values():
		_wet(mat)


static func _wet(mat: StandardMaterial3D) -> void:
	var dry: Color = mat.get_meta("dry_color", mat.albedo_color)
	mat.albedo_color = dry.darkened(0.18 * _wetness)
	mat.roughness = lerpf(1.0, 0.62, _wetness)