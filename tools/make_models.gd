extends SceneTree
## Builds the zombie and gun 3D models and saves them as .glb files in
## res://assets/models/ (a standard 3D format: Godot and Blender can open them).
##
## Run it again after changing anything here:
##   C:\Godot\Godot_v4.7.2-stable_win64_console.exe --headless --path . --script res://tools/make_models.gd
##
## Zombies are built from named "joints" (Hips, Spine, Head, ArmL, ForearmL,
## LegL, ShinL, ...) which zombie.gd rotates to animate them. A replacement
## model needs joints with the same names.
## Guns have a "Muzzle" point (where bullets come out) and a "Foregrip"
## point (where the left hand goes). Parts whose name contains "finish"
## get recoloured by gun colours.

const OUT := "res://assets/models/"


## Collects shapes per joint and per material, then merges them into one
## mesh per joint+material (fast to draw).
class Builder:
	var root: Node3D
	var joints := {}
	var parts := {}
	var mats := {}

	func _init(root_name: String) -> void:
		root = Node3D.new()
		root.name = root_name
		joints[""] = root

	func joint(joint_name: String, parent: String, pos: Vector3, rot: Vector3 = Vector3.ZERO) -> void:
		var j := Node3D.new()
		j.name = joint_name
		j.position = pos
		j.rotation = rot
		joints[parent].add_child(j)
		joints[joint_name] = j

	func add(joint_name: String, mesh: Mesh, mat: StandardMaterial3D, pos: Vector3, rot: Vector3 = Vector3.ZERO, scl: Vector3 = Vector3.ONE) -> void:
		var xf := Transform3D(Basis.from_euler(rot) * Basis.from_scale(scl), pos)
		if not parts.has(joint_name):
			parts[joint_name] = {}
		if not parts[joint_name].has(mat.resource_name):
			parts[joint_name][mat.resource_name] = []
		parts[joint_name][mat.resource_name].append([mesh, xf])
		mats[mat.resource_name] = mat

	func finish() -> Node3D:
		for joint_name in parts:
			for mat_name in parts[joint_name]:
				var st := SurfaceTool.new()
				for item in parts[joint_name][mat_name]:
					st.append_from(item[0], 0, item[1])
				var mesh := st.commit()
				mesh.surface_set_material(0, mats[mat_name])
				var mi := MeshInstance3D.new()
				mi.name = "%s_%s" % [joint_name if joint_name != "" else "Body", mat_name]
				mi.mesh = mesh
				joints[joint_name].add_child(mi)
		return root


func _initialize() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT))
	print("Making zombie models...")
	_zombie("zombie_walker_a", {
		"skin": Color(0.48, 0.56, 0.42), "shirt": Color(0.27, 0.33, 0.42), "pants": Color(0.2, 0.24, 0.35),
		"hair": Color(0.2, 0.14, 0.1), "eyes": Color(1.0, 0.15, 0.05), "width": 1.0, "arm": 1.0})
	_zombie("zombie_walker_b", {
		"skin": Color(0.55, 0.55, 0.45), "shirt": Color(0.42, 0.13, 0.12), "pants": Color(0.38, 0.33, 0.24),
		"hair": null, "eyes": Color(1.0, 0.4, 0.05), "width": 1.05, "arm": 1.0, "torn_leg": true})
	_zombie("zombie_runner", {
		"skin": Color(0.6, 0.55, 0.45), "shirt": null, "pants": Color(0.22, 0.22, 0.2),
		"hair": null, "eyes": Color(1.0, 0.1, 0.1), "width": 0.82, "arm": 0.8, "ribs": true, "barefoot": true, "torn_leg": true})
	_zombie("zombie_brute", {
		"skin": Color(0.42, 0.47, 0.5), "shirt": Color(0.72, 0.7, 0.62), "pants": Color(0.15, 0.15, 0.17),
		"hair": null, "eyes": Color(1.0, 0.25, 0.05), "width": 1.5, "arm": 1.6, "tank_top": true, "belly": true})
	_zombie("zombie_butcher", {
		"skin": Color(0.55, 0.42, 0.38), "shirt": Color(0.3, 0.25, 0.22), "pants": Color(0.2, 0.17, 0.15),
		"hair": null, "eyes": Color(1.0, 0.05, 0.0), "width": 1.45, "arm": 1.6, "belly": true, "apron": true, "cleaver": true})
	_zombie("zombie_patient_zero", {
		"skin": Color(0.8, 0.8, 0.74), "shirt": null, "pants": Color(0.6, 0.72, 0.78),
		"hair": Color(0.15, 0.15, 0.15), "eyes": Color(1.0, 0.9, 0.2), "width": 0.95, "arm": 0.95,
		"ribs": true, "barefoot": true, "gown": true, "veins": true})
	print("Making gun models...")
	_pistol()
	_smg()
	_shotgun()
	_rifle()
	_lmg()
	_magnum()
	print("Done.")
	quit()


# ================================================================ helpers

func mat(mat_name: String, color: Color, metallic: float = 0.0, rough: float = 0.85, glow: bool = false) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.resource_name = mat_name
	m.albedo_color = color
	m.metallic = metallic
	m.roughness = rough
	if glow:
		m.emission_enabled = true
		m.emission = color
		m.emission_energy_multiplier = 2.5
	return m


func box(size: Vector3) -> BoxMesh:
	var m := BoxMesh.new()
	m.size = size
	return m


func sphere(radius: float, segments: int = 16) -> SphereMesh:
	var m := SphereMesh.new()
	m.radius = radius
	m.height = radius * 2.0
	m.radial_segments = segments
	m.rings = segments / 2
	return m


func capsule(radius: float, height: float) -> CapsuleMesh:
	var m := CapsuleMesh.new()
	m.radius = radius
	m.height = maxf(height, radius * 2.0)
	m.radial_segments = 14
	m.rings = 4
	return m


func cyl(top: float, bottom: float, height: float, segments: int = 16) -> CylinderMesh:
	var m := CylinderMesh.new()
	m.top_radius = top
	m.bottom_radius = bottom
	m.height = height
	m.radial_segments = segments
	return m


## A cylinder lying along the Z axis (for barrels).
const ALONG_Z := Vector3(PI / 2.0, 0, 0)


func save_glb(node: Node3D, file_name: String) -> void:
	get_root().add_child(node)
	var doc := GLTFDocument.new()
	var state := GLTFState.new()
	var err := doc.append_from_scene(node, state)
	if err == OK:
		err = doc.write_to_filesystem(state, ProjectSettings.globalize_path(OUT + file_name + ".glb"))
	print("  %s.glb %s" % [file_name, "ok" if err == OK else "FAILED (%d)" % err])
	node.queue_free()


# ================================================================ zombies

func _zombie(file_name: String, p: Dictionary) -> void:
	var w: float = p["width"]
	var arm_size: float = p["arm"]
	var skin := mat("skin", p["skin"], 0.0, 0.75)
	var skin_dark := mat("skinDark", (p["skin"] as Color).darkened(0.4), 0.0, 0.8)
	var torso_mat := skin if p["shirt"] == null else mat("shirt", p["shirt"], 0.0, 0.95)
	var rag := skin_dark if p["shirt"] == null else mat("rag", (p["shirt"] as Color).darkened(0.3), 0.0, 0.95)
	var pants := mat("pants", p["pants"], 0.0, 0.95)
	var blood := mat("blood", Color(0.28, 0.02, 0.02), 0.0, 0.35)
	var bone := mat("bone", Color(0.86, 0.82, 0.7), 0.0, 0.6)
	var eye := mat("eye", p["eyes"], 0.0, 0.4, true)
	var shoe := mat("shoe", Color(0.12, 0.1, 0.09), 0.0, 0.7)
	var b := Builder.new(file_name)

	# ---- joints (the zombie stands with feet at y=0, facing -Z)
	b.joint("Hips", "", Vector3(0, 0.95, 0))
	b.joint("Spine", "Hips", Vector3(0, 0.04, 0), Vector3(-0.28, 0, 0))
	b.joint("Head", "Spine", Vector3(0, 0.62, -0.02), Vector3(0.2, 0, 0))
	var shoulder := 0.2 * w + 0.02
	b.joint("ArmL", "Spine", Vector3(-shoulder, 0.5, 0), Vector3(1.25, 0, -0.12))
	b.joint("ForearmL", "ArmL", Vector3(0, -0.3, 0), Vector3(0.3, 0, 0))
	b.joint("ArmR", "Spine", Vector3(shoulder, 0.5, 0), Vector3(1.1, 0, 0.12))
	b.joint("ForearmR", "ArmR", Vector3(0, -0.3, 0), Vector3(0.4, 0, 0))
	b.joint("LegL", "Hips", Vector3(-0.1 * w, -0.02, 0))
	b.joint("ShinL", "LegL", Vector3(0, -0.44, 0))
	b.joint("LegR", "Hips", Vector3(0.1 * w, -0.02, 0))
	b.joint("ShinR", "LegR", Vector3(0, -0.44, 0))

	# ---- hips and torso
	b.add("Hips", cyl(0.15 * w, 0.14 * w, 0.2), pants, Vector3(0, 0, 0), Vector3.ZERO, Vector3(1, 1, 0.75))
	b.add("Spine", cyl(0.2 * w, 0.16 * w, 0.56), torso_mat, Vector3(0, 0.29, 0), Vector3.ZERO, Vector3(1.15, 1, 0.72))
	if p.get("tank_top", false):
		b.add("Spine", sphere(0.085 * arm_size), skin, Vector3(-shoulder + 0.01, 0.5, 0))
		b.add("Spine", sphere(0.085 * arm_size), skin, Vector3(shoulder - 0.01, 0.5, 0))
	else:
		b.add("Spine", sphere(0.075 * arm_size), torso_mat, Vector3(-shoulder + 0.01, 0.5, 0))
		b.add("Spine", sphere(0.075 * arm_size), torso_mat, Vector3(shoulder - 0.01, 0.5, 0))
	if p.get("belly", false):
		b.add("Spine", sphere(0.21 * w), torso_mat, Vector3(0, 0.17, -0.07), Vector3.ZERO, Vector3(1, 0.9, 0.85))
	# Torn hem: rags hanging off the bottom of the shirt
	for i in 5:
		var x := (i - 2) * 0.07 * w
		b.add("Spine", box(Vector3(0.05, 0.08 + 0.03 * (i % 2), 0.02)), rag, Vector3(x, 0.02, -0.12 * w), Vector3(0.1, 0, 0.15 * (i - 2)))
	# Wounds
	b.add("Spine", sphere(0.06), blood, Vector3(0.08 * w, 0.36, -0.135 * w), Vector3.ZERO, Vector3(1, 1.3, 0.25))
	b.add("Spine", sphere(0.045), blood, Vector3(-0.11 * w, 0.18, -0.13 * w), Vector3.ZERO, Vector3(1.2, 0.8, 0.25))
	if p.get("ribs", false):
		b.add("Spine", box(Vector3(0.2 * w, 0.2, 0.02)), skin_dark, Vector3(-0.02, 0.34, -0.137 * w))
		for r in 4:
			b.add("Spine", box(Vector3(0.18 * w, 0.018, 0.025)), bone, Vector3(-0.02, 0.27 + r * 0.045, -0.143 * w))
	if p.get("apron", false):
		var apron := mat("apron", Color(0.78, 0.75, 0.68), 0.0, 0.9)
		b.add("Spine", box(Vector3(0.34 * w, 0.62, 0.02)), apron, Vector3(0, 0.15, -0.155 * w))
		b.add("Spine", sphere(0.09), blood, Vector3(0.05, 0.1, -0.165 * w), Vector3.ZERO, Vector3(1.4, 1.8, 0.15))
		b.add("Spine", sphere(0.06), blood, Vector3(-0.1, 0.32, -0.165 * w), Vector3.ZERO, Vector3(1, 1.4, 0.15))
	if p.get("gown", false):
		var gown := mat("gown", Color(0.62, 0.75, 0.8), 0.0, 0.95)
		b.add("Spine", cyl(0.21 * w, 0.27 * w, 0.85), gown, Vector3(0, 0.12, 0), Vector3.ZERO, Vector3(1.1, 1, 0.8))
		b.add("Spine", sphere(0.05), blood, Vector3(0.1, 0.3, -0.16), Vector3.ZERO, Vector3(1, 1.5, 0.2))
	b.add("Spine", cyl(0.055, 0.06, 0.12), skin, Vector3(0, 0.58, 0))

	# ---- head
	b.add("Head", sphere(0.13, 20), skin, Vector3(0, 0.12, 0), Vector3.ZERO, Vector3(0.95, 1.12, 1.05))
	b.add("Head", box(Vector3(0.14, 0.05, 0.11)), skin_dark, Vector3(0, 0.02, -0.05), Vector3(0.35, 0, 0))
	b.add("Head", box(Vector3(0.11, 0.015, 0.02)), bone, Vector3(0, 0.055, -0.115))
	b.add("Head", box(Vector3(0.1, 0.015, 0.02)), bone, Vector3(0, 0.025, -0.1), Vector3(0.35, 0, 0))
	b.add("Head", box(Vector3(0.14, 0.03, 0.045)), skin_dark, Vector3(0, 0.165, -0.11))
	b.add("Head", sphere(0.024), eye, Vector3(-0.045, 0.135, -0.112))
	b.add("Head", sphere(0.024), eye, Vector3(0.045, 0.135, -0.112))
	b.add("Head", box(Vector3(0.025, 0.04, 0.03)), skin, Vector3(0, 0.1, -0.135), Vector3(-0.3, 0, 0))
	b.add("Head", sphere(0.035), skin, Vector3(-0.125, 0.12, 0), Vector3.ZERO, Vector3(0.4, 1, 0.8))
	b.add("Head", sphere(0.035), skin, Vector3(0.125, 0.12, 0), Vector3.ZERO, Vector3(0.4, 1, 0.8))
	b.add("Head", sphere(0.04), blood, Vector3(0.07, 0.2, -0.08), Vector3.ZERO, Vector3(1, 1, 0.3))
	if p["hair"] != null:
		var hair := mat("hair", p["hair"], 0.0, 1.0)
		b.add("Head", sphere(0.135), hair, Vector3(0.01, 0.17, 0.02), Vector3(0.2, 0, 0.1), Vector3(1, 0.62, 1.05))

	# ---- arms
	for side in ["L", "R"]:
		var arm_mat := skin if (p["shirt"] == null or p.get("tank_top", false)) else torso_mat
		b.add("Arm" + side, capsule(0.055 * arm_size, 0.34), arm_mat, Vector3(0, -0.15, 0))
		b.add("Forearm" + side, capsule(0.046 * arm_size, 0.3), skin, Vector3(0, -0.14, 0))
		b.add("Forearm" + side, box(Vector3(0.08, 0.1, 0.035) * arm_size), skin, Vector3(0, -0.32, 0))
		for f in 3:
			b.add("Forearm" + side, box(Vector3(0.016, 0.08, 0.016) * arm_size), skin_dark,
				Vector3((f - 1) * 0.026 * arm_size, -0.4, -0.012), Vector3(0.45, 0, 0))
		if p.get("veins", false):
			var vein := mat("vein", Color(0.3, 1.0, 0.4), 0.0, 0.5, true)
			b.add("Forearm" + side, box(Vector3(0.008, 0.22, 0.008)), vein, Vector3(0.02, -0.14, -0.044))
			b.add("Arm" + side, box(Vector3(0.008, 0.2, 0.008)), vein, Vector3(-0.015, -0.15, -0.054))
	b.add("ForearmL", sphere(0.04), blood, Vector3(0.0, -0.1, -0.045), Vector3.ZERO, Vector3(1, 1.4, 0.3))
	if p.get("cleaver", false):
		var steel := mat("steel", Color(0.7, 0.72, 0.75), 0.9, 0.3)
		var wood := mat("wood", Color(0.3, 0.18, 0.1), 0.0, 0.7)
		b.add("ForearmR", cyl(0.016, 0.016, 0.14), wood, Vector3(0, -0.36, -0.03), Vector3(PI / 2.0, 0, 0))
		b.add("ForearmR", box(Vector3(0.012, 0.13, 0.22)), steel, Vector3(0, -0.42, -0.2))
		b.add("ForearmR", sphere(0.04), blood, Vector3(0.008, -0.44, -0.24), Vector3.ZERO, Vector3(0.3, 1.2, 1.5))

	# ---- legs
	for side in ["L", "R"]:
		b.add("Leg" + side, capsule(0.075 * w, 0.48), pants, Vector3(0, -0.21, 0))
		var shin_mat := skin if (side == "R" and p.get("torn_leg", false)) else pants
		b.add("Shin" + side, capsule(0.058 * minf(w, 1.25), 0.46), shin_mat, Vector3(0, -0.21, 0))
		if side == "R" and p.get("torn_leg", false):
			b.add("Shin" + side, cyl(0.07, 0.065, 0.06), rag, Vector3(0, -0.02, 0))
		var foot_mat := skin_dark if p.get("barefoot", false) else shoe
		b.add("Shin" + side, box(Vector3(0.1, 0.07, 0.24)), foot_mat, Vector3(0, -0.46, -0.05))

	save_glb(b.finish(), file_name)


# ================================================================ guns
# Guns point down -Z. The origin is where the right hand holds the grip.

func _gun_mats() -> Dictionary:
	return {
		"finish": mat("finish", Color(0.16, 0.16, 0.17), 0.65, 0.4),
		"metal": mat("metal", Color(0.1, 0.1, 0.1), 0.8, 0.35),
		"polymer": mat("polymer", Color(0.08, 0.08, 0.08), 0.0, 0.75),
		"wood": mat("wood", Color(0.36, 0.2, 0.1), 0.0, 0.6),
		"glow": mat("glow", Color(0.2, 1.0, 0.4), 0.0, 0.3, true),
		"lens": mat("lens", Color(0.2, 0.5, 0.9), 0.3, 0.1, true),
		"brass": mat("brass", Color(0.75, 0.6, 0.25), 0.9, 0.35),
	}


func _grip(b: Builder, m: Dictionary, material: String, at: Vector3 = Vector3.ZERO) -> void:
	b.add("", box(Vector3(0.03, 0.11, 0.045)), m[material], at + Vector3(0, -0.05, 0.015), Vector3(0.25, 0, 0))
	b.add("", box(Vector3(0.026, 0.006, 0.055)), m["polymer"], at + Vector3(0, -0.015, -0.04))
	b.add("", box(Vector3(0.026, 0.025, 0.006)), m["polymer"], at + Vector3(0, -0.005, -0.066))
	b.add("", box(Vector3(0.006, 0.02, 0.006)), m["metal"], at + Vector3(0, -0.004, -0.03), Vector3(0.3, 0, 0))


func _markers(b: Builder, muzzle: Vector3, foregrip: Vector3) -> void:
	b.joint("Muzzle", "", muzzle)
	b.joint("Foregrip", "", foregrip)


func _pistol() -> void:
	var m := _gun_mats()
	var b := Builder.new("gun_pistol")
	b.add("", box(Vector3(0.032, 0.04, 0.2)), m["finish"], Vector3(0, 0.045, -0.07))
	for i in 5:
		b.add("", box(Vector3(0.034, 0.03, 0.004)), m["metal"], Vector3(0, 0.048, 0.0 + i * 0.006))
	b.add("", box(Vector3(0.03, 0.025, 0.17)), m["polymer"], Vector3(0, 0.012, -0.06))
	b.add("", cyl(0.008, 0.008, 0.02), m["metal"], Vector3(0, 0.045, -0.175), ALONG_Z)
	b.add("", box(Vector3(0.006, 0.012, 0.01)), m["metal"], Vector3(0, 0.071, -0.16))
	b.add("", sphere(0.003, 8), m["glow"], Vector3(0, 0.077, -0.164))
	b.add("", box(Vector3(0.024, 0.012, 0.01)), m["metal"], Vector3(0, 0.071, 0.02))
	_grip(b, m, "polymer")
	b.add("", box(Vector3(0.032, 0.012, 0.048)), m["metal"], Vector3(0, -0.105, 0.03), Vector3(0.25, 0, 0))
	_markers(b, Vector3(0, 0.045, -0.19), Vector3(-0.012, -0.055, 0.02))
	save_glb(b.finish(), "gun_pistol")


func _smg() -> void:
	var m := _gun_mats()
	var b := Builder.new("gun_smg")
	b.add("", box(Vector3(0.05, 0.07, 0.28)), m["finish"], Vector3(0, 0.03, -0.08))
	b.add("", box(Vector3(0.02, 0.012, 0.22)), m["metal"], Vector3(0, 0.072, -0.08))
	for i in 8:
		b.add("", box(Vector3(0.024, 0.006, 0.008)), m["metal"], Vector3(0, 0.08, -0.17 + i * 0.025))
	b.add("", cyl(0.022, 0.022, 0.15), m["metal"], Vector3(0, 0.035, -0.29), ALONG_Z)
	for i in 4:
		b.add("", cyl(0.024, 0.024, 0.008), m["polymer"], Vector3(0, 0.035, -0.24 - i * 0.03), ALONG_Z)
	b.add("", box(Vector3(0.03, 0.17, 0.045)), m["metal"], Vector3(0, -0.08, -0.12), Vector3(-0.12, 0, 0))
	b.add("", cyl(0.017, 0.015, 0.09), m["polymer"], Vector3(0, -0.04, -0.25))
	_grip(b, m, "polymer", Vector3(0, -0.005, 0.03))
	b.add("", cyl(0.006, 0.006, 0.22), m["metal"], Vector3(-0.02, 0.02, 0.17), ALONG_Z)
	b.add("", cyl(0.006, 0.006, 0.22), m["metal"], Vector3(0.02, 0.02, 0.17), ALONG_Z)
	b.add("", box(Vector3(0.05, 0.1, 0.018)), m["polymer"], Vector3(0, 0.0, 0.29))
	b.add("", box(Vector3(0.012, 0.02, 0.012)), m["metal"], Vector3(0, 0.09, -0.19))
	b.add("", box(Vector3(0.022, 0.018, 0.012)), m["metal"], Vector3(0, 0.09, 0.03))
	_markers(b, Vector3(0, 0.035, -0.38), Vector3(0, -0.06, -0.25))
	save_glb(b.finish(), "gun_smg")


func _shotgun() -> void:
	var m := _gun_mats()
	var b := Builder.new("gun_shotgun")
	b.add("", box(Vector3(0.05, 0.07, 0.22)), m["finish"], Vector3(0, 0.035, -0.05))
	b.add("", box(Vector3(0.052, 0.03, 0.08)), m["metal"], Vector3(0, 0.03, -0.04))
	b.add("", cyl(0.014, 0.014, 0.56), m["metal"], Vector3(0, 0.058, -0.44), ALONG_Z)
	b.add("", cyl(0.013, 0.013, 0.45), m["metal"], Vector3(0, 0.026, -0.38), ALONG_Z)
	b.add("", cyl(0.024, 0.024, 0.18), m["wood"], Vector3(0, 0.026, -0.35), ALONG_Z)
	for i in 5:
		b.add("", cyl(0.026, 0.026, 0.008), m["wood"], Vector3(0, 0.026, -0.29 - i * 0.03), ALONG_Z)
	b.add("", sphere(0.005, 8), m["brass"], Vector3(0, 0.075, -0.71))
	b.add("", box(Vector3(0.036, 0.09, 0.06)), m["wood"], Vector3(0, -0.035, 0.04), Vector3(0.45, 0, 0))
	b.add("", box(Vector3(0.042, 0.085, 0.3)), m["wood"], Vector3(0, -0.02, 0.22), Vector3(-0.14, 0, 0))
	b.add("", box(Vector3(0.044, 0.095, 0.025)), m["polymer"], Vector3(0, -0.04, 0.37), Vector3(-0.14, 0, 0))
	b.add("", box(Vector3(0.026, 0.006, 0.055)), m["metal"], Vector3(0, -0.012, -0.03))
	b.add("", box(Vector3(0.006, 0.02, 0.006)), m["metal"], Vector3(0, -0.003, -0.02), Vector3(0.3, 0, 0))
	for i in 3:
		b.add("", cyl(0.007, 0.007, 0.03), m["brass"], Vector3(0.028, 0.03, -0.06 + i * 0.022), Vector3(0, 0, PI / 2.0))
	_markers(b, Vector3(0, 0.058, -0.72), Vector3(0, 0.0, -0.35))
	save_glb(b.finish(), "gun_shotgun")


func _rifle() -> void:
	var m := _gun_mats()
	var b := Builder.new("gun_rifle")
	b.add("", box(Vector3(0.05, 0.08, 0.3)), m["finish"], Vector3(0, 0.035, -0.05))
	b.add("", box(Vector3(0.056, 0.065, 0.26)), m["polymer"], Vector3(0, 0.038, -0.33))
	for i in 9:
		b.add("", box(Vector3(0.03, 0.008, 0.012)), m["metal"], Vector3(0, 0.074, -0.44 + i * 0.028))
	for i in 5:
		b.add("", box(Vector3(0.058, 0.012, 0.03)), m["metal"], Vector3(0, 0.04, -0.24 - i * 0.045))
	b.add("", cyl(0.01, 0.01, 0.2), m["metal"], Vector3(0, 0.04, -0.55), ALONG_Z)
	b.add("", cyl(0.014, 0.012, 0.05), m["metal"], Vector3(0, 0.04, -0.66), ALONG_Z)
	b.add("", box(Vector3(0.03, 0.07, 0.05)), m["metal"], Vector3(0, -0.04, -0.1), Vector3(-0.1, 0, 0))
	b.add("", box(Vector3(0.03, 0.07, 0.05)), m["metal"], Vector3(0, -0.1, -0.08), Vector3(-0.3, 0, 0))
	b.add("", box(Vector3(0.03, 0.06, 0.05)), m["metal"], Vector3(0, -0.15, -0.05), Vector3(-0.55, 0, 0))
	_grip(b, m, "polymer", Vector3(0, -0.005, 0.06))
	b.add("", cyl(0.014, 0.014, 0.2), m["polymer"], Vector3(0, 0.03, 0.2), ALONG_Z)
	b.add("", box(Vector3(0.045, 0.085, 0.16)), m["polymer"], Vector3(0, 0.0, 0.27), Vector3(-0.08, 0, 0))
	b.add("", cyl(0.018, 0.018, 0.13), m["metal"], Vector3(0, 0.105, -0.07), ALONG_Z)
	b.add("", cyl(0.022, 0.018, 0.03), m["metal"], Vector3(0, 0.105, -0.14), ALONG_Z)
	b.add("", cyl(0.02, 0.02, 0.003), m["lens"], Vector3(0, 0.105, -0.155), ALONG_Z)
	b.add("", box(Vector3(0.012, 0.03, 0.015)), m["metal"], Vector3(0, 0.085, -0.03))
	b.add("", box(Vector3(0.012, 0.03, 0.015)), m["metal"], Vector3(0, 0.085, -0.11))
	_markers(b, Vector3(0, 0.04, -0.69), Vector3(0, -0.01, -0.34))
	save_glb(b.finish(), "gun_rifle")


func _lmg() -> void:
	var m := _gun_mats()
	var b := Builder.new("gun_lmg")
	b.add("", box(Vector3(0.07, 0.1, 0.36)), m["finish"], Vector3(0, 0.04, -0.05))
	b.add("", box(Vector3(0.075, 0.03, 0.2)), m["metal"], Vector3(0, 0.1, -0.05))
	b.add("", cyl(0.032, 0.032, 0.26), m["metal"], Vector3(0, 0.045, -0.36), ALONG_Z)
	for i in 6:
		b.add("", cyl(0.034, 0.034, 0.012), m["polymer"], Vector3(0, 0.045, -0.26 - i * 0.04), ALONG_Z)
	b.add("", cyl(0.016, 0.016, 0.24), m["metal"], Vector3(0, 0.045, -0.58), ALONG_Z)
	b.add("", cyl(0.02, 0.02, 0.05), m["metal"], Vector3(0, 0.045, -0.71), ALONG_Z)
	b.add("", box(Vector3(0.1, 0.11, 0.09)), m["polymer"], Vector3(-0.02, -0.06, -0.08))
	for i in 4:
		b.add("", cyl(0.005, 0.005, 0.02), m["brass"], Vector3(0.04, 0.02, -0.11 + i * 0.015), Vector3(0, 0, PI / 2.0))
	b.add("", cyl(0.006, 0.006, 0.25), m["metal"], Vector3(-0.02, 0.0, -0.45), ALONG_Z)
	b.add("", cyl(0.006, 0.006, 0.25), m["metal"], Vector3(0.02, 0.0, -0.45), ALONG_Z)
	b.add("", box(Vector3(0.015, 0.05, 0.015)), m["metal"], Vector3(0, 0.14, -0.1))
	b.add("", box(Vector3(0.015, 0.05, 0.015)), m["metal"], Vector3(0, 0.14, 0.0))
	b.add("", box(Vector3(0.015, 0.015, 0.12)), m["polymer"], Vector3(0, 0.165, -0.05))
	_grip(b, m, "polymer", Vector3(0, -0.01, 0.07))
	b.add("", box(Vector3(0.05, 0.1, 0.26)), m["polymer"], Vector3(0, 0.0, 0.25), Vector3(-0.06, 0, 0))
	_markers(b, Vector3(0, 0.045, -0.74), Vector3(0, -0.01, -0.36))
	save_glb(b.finish(), "gun_lmg")


func _magnum() -> void:
	var m := _gun_mats()
	var b := Builder.new("gun_magnum")
	b.add("", box(Vector3(0.034, 0.06, 0.11)), m["finish"], Vector3(0, 0.035, -0.02))
	b.add("", cyl(0.031, 0.031, 0.05, 6), m["metal"], Vector3(0, 0.035, -0.035), ALONG_Z)
	for i in 6:
		var a := TAU * i / 6.0
		b.add("", cyl(0.006, 0.006, 0.052), m["polymer"], Vector3(sin(a) * 0.022, 0.035 + cos(a) * 0.022, -0.035), ALONG_Z)
	b.add("", cyl(0.013, 0.013, 0.17), m["finish"], Vector3(0, 0.052, -0.16), ALONG_Z)
	b.add("", box(Vector3(0.02, 0.022, 0.15)), m["finish"], Vector3(0, 0.03, -0.155))
	b.add("", box(Vector3(0.006, 0.014, 0.02)), m["metal"], Vector3(0, 0.072, -0.23))
	b.add("", box(Vector3(0.012, 0.02, 0.015)), m["metal"], Vector3(0, 0.07, 0.035), Vector3(-0.5, 0, 0))
	b.add("", box(Vector3(0.036, 0.1, 0.05)), m["wood"], Vector3(0, -0.045, 0.04), Vector3(0.35, 0, 0))
	b.add("", box(Vector3(0.026, 0.006, 0.05)), m["metal"], Vector3(0, -0.012, -0.03))
	b.add("", box(Vector3(0.006, 0.02, 0.006)), m["metal"], Vector3(0, -0.003, -0.025), Vector3(0.3, 0, 0))
	_markers(b, Vector3(0, 0.052, -0.25), Vector3(-0.012, -0.06, 0.03))
	save_glb(b.finish(), "gun_magnum")
