extends RefCounted
## Builds a survivor's body from their chosen look. Used for players in the
## game and for the preview on the Character screen.
##
## To add a new hat / face item / back item: add it to the list below
## (with the level that unlocks it), then add how to build it in _add_hat,
## _add_face or _add_back.

const Fx = preload("res://scripts/fx.gd")

const SHIRT_COLORS := [
	Color(0.2, 0.35, 0.6), Color(0.55, 0.12, 0.1), Color(0.2, 0.45, 0.22), Color(0.85, 0.65, 0.15),
	Color(0.45, 0.25, 0.55), Color(0.15, 0.15, 0.17), Color(0.8, 0.8, 0.78), Color(0.9, 0.4, 0.1),
	Color(0.1, 0.55, 0.55), Color(0.75, 0.3, 0.5),
]
const PANTS_COLORS := [
	Color(0.18, 0.22, 0.35), Color(0.12, 0.12, 0.13), Color(0.35, 0.3, 0.2),
	Color(0.25, 0.3, 0.2), Color(0.45, 0.42, 0.4), Color(0.35, 0.15, 0.12),
]
const SKIN_TONES := [
	Color(0.96, 0.8, 0.69), Color(0.87, 0.68, 0.53), Color(0.76, 0.57, 0.42),
	Color(0.6, 0.42, 0.29), Color(0.45, 0.3, 0.2), Color(0.32, 0.21, 0.14),
]
const HATS := [
	{"id": "none", "name": "None", "level": 1},
	{"id": "cap", "name": "Cap", "level": 1},
	{"id": "beanie", "name": "Beanie", "level": 3},
	{"id": "hardhat", "name": "Hard Hat", "level": 5},
	{"id": "ranger", "name": "Ranger Hat", "level": 8},
	{"id": "helmet", "name": "Combat Helmet", "level": 12},
	{"id": "crown", "name": "Survivor's Crown", "level": 20},
]
const FACES := [
	{"id": "none", "name": "None", "level": 1},
	{"id": "glasses", "name": "Glasses", "level": 2},
	{"id": "bandana", "name": "Bandana", "level": 4},
	{"id": "goggles", "name": "Night Goggles", "level": 7},
	{"id": "gasmask", "name": "Gas Mask", "level": 10},
]
const BACKS := [
	{"id": "none", "name": "None", "level": 1},
	{"id": "backpack", "name": "Backpack", "level": 3},
	{"id": "radio", "name": "Radio Pack", "level": 9},
]


## Joint heights when standing (feet at y=0). Hats, face items and back
## items are placed in standing-pose coordinates, then attached to the joint
## so they move with the head / body.
const HIP_Y := 0.95
const SPINE_Y := 1.05
const HEAD_Y := 1.57
const SHOULDER_X := 0.27
const UPPER_ARM := 0.29
const FOREARM := 0.3
const HAIR_COLORS := [
	Color(0.12, 0.08, 0.05), Color(0.3, 0.18, 0.08), Color(0.06, 0.05, 0.05),
	Color(0.55, 0.4, 0.2), Color(0.18, 0.12, 0.08), Color(0.08, 0.06, 0.05),
]


## Builds a survivor with joints (Hips, Spine, Head, ArmL, ForearmL, ArmR,
## ForearmR, LegL, ShinL, LegR, ShinR, GunAnchor) that player.gd animates.
static func build(look: Dictionary) -> Node3D:
	var root := Node3D.new()
	root.name = "Body"
	var shirt: Color = SHIRT_COLORS[int(look.get("shirt", 0)) % SHIRT_COLORS.size()]
	var pants: Color = PANTS_COLORS[int(look.get("pants", 0)) % PANTS_COLORS.size()]
	var skin_index := int(look.get("skin", 1)) % SKIN_TONES.size()
	var skin: Color = SKIN_TONES[skin_index]
	var hair: Color = HAIR_COLORS[skin_index]
	var boots := Color(0.12, 0.09, 0.07)
	var sole := Color(0.05, 0.05, 0.05)
	var belt := Color(0.2, 0.13, 0.08)
	var trim := shirt.darkened(0.3)

	var hips := _joint(root, "Hips", Vector3(0, HIP_Y, 0))
	var spine := _joint(hips, "Spine", Vector3(0, SPINE_Y - HIP_Y, 0))
	var head := _joint(spine, "Head", Vector3(0, HEAD_Y - SPINE_Y, 0))
	_joint(spine, "GunAnchor", Vector3(0, 0.36, 0))

	# Hips and belt
	Fx.add_mesh(hips, Fx.box(Vector3(0.36, 0.2, 0.22)), pants, Vector3(0, -0.02, 0))
	Fx.add_mesh(hips, Fx.box(Vector3(0.38, 0.05, 0.24)), belt, Vector3(0, 0.08, 0))
	Fx.add_mesh(hips, Fx.box(Vector3(0.06, 0.04, 0.012)), Color(0.75, 0.62, 0.3), Vector3(0, 0.08, -0.125))

	# Torso: tapered shirt, collar, chest pockets, buttons
	var torso := Fx.add_mesh(spine, _cyl(0.235, 0.19, 0.5), shirt, Vector3(0, 0.25, 0))
	torso.scale = Vector3(1, 1, 0.62)
	var collar := Fx.add_mesh(spine, _cyl(0.1, 0.12, 0.05), trim, Vector3(0, 0.49, 0))
	collar.scale = Vector3(1, 1, 0.8)
	Fx.add_mesh(spine, Fx.box(Vector3(0.1, 0.09, 0.02)), trim, Vector3(-0.1, 0.34, -0.135))
	Fx.add_mesh(spine, Fx.box(Vector3(0.1, 0.09, 0.02)), trim, Vector3(0.1, 0.34, -0.135))
	for i in 4:
		Fx.add_mesh(spine, Fx.box(Vector3(0.018, 0.018, 0.012)), trim.darkened(0.3), Vector3(0, 0.12 + i * 0.1, -0.13 + i * 0.003))
	Fx.add_mesh(spine, _cyl(0.055, 0.06, 0.1), skin, Vector3(0, 0.53, 0))

	# Head and face
	var skull := Fx.add_mesh(head, Fx.sphere(0.19), skin, Vector3(0, 0.11, 0))
	skull.scale = Vector3(0.95, 1.08, 1.0)
	var jaw := Fx.add_mesh(head, Fx.box(Vector3(0.2, 0.08, 0.16)), skin, Vector3(0, 0.0, -0.05))
	jaw.rotation.x = 0.25
	for side in [-1.0, 1.0]:
		Fx.add_mesh(head, Fx.sphere(0.03), Color(0.95, 0.95, 0.92), Vector3(side * 0.065, 0.13, -0.158))
		Fx.add_mesh(head, Fx.sphere(0.017), Color(0.08, 0.06, 0.05), Vector3(side * 0.065, 0.13, -0.183))
		var brow := Fx.add_mesh(head, Fx.box(Vector3(0.07, 0.016, 0.02)), hair, Vector3(side * 0.065, 0.175, -0.172))
		brow.rotation.z = side * -0.12
		var ear := Fx.add_mesh(head, Fx.sphere(0.04), skin.darkened(0.05), Vector3(side * 0.178, 0.1, 0.0))
		ear.scale = Vector3(0.45, 1, 0.8)
	var nose := Fx.add_mesh(head, Fx.box(Vector3(0.04, 0.06, 0.05)), skin.darkened(0.06), Vector3(0, 0.09, -0.19))
	nose.rotation.x = -0.25
	Fx.add_mesh(head, Fx.box(Vector3(0.07, 0.014, 0.01)), Color(0.35, 0.15, 0.12), Vector3(0, 0.03, -0.17))
	var hair_cap := Fx.add_mesh(head, Fx.sphere(0.2), hair, Vector3(0, 0.19, 0.02))
	hair_cap.scale = Vector3(0.98, 0.66, 1.03)
	Fx.add_mesh(head, Fx.box(Vector3(0.3, 0.16, 0.1)), hair, Vector3(0, 0.12, 0.14))

	# Arms (rest pose: hanging down, a little away from the body)
	for side in [-1.0, 1.0]:
		var suffix := "L" if side < 0 else "R"
		var arm := _joint(spine, "Arm" + suffix, Vector3(side * SHOULDER_X, 0.44, 0), Vector3(0, 0, side * 0.12))
		var fore := _joint(arm, "Forearm" + suffix, Vector3(0, -UPPER_ARM, 0), Vector3(0.15, 0, 0))
		Fx.add_mesh(arm, Fx.sphere(0.085), shirt, Vector3(0, -0.01, 0))
		Fx.add_mesh(arm, Fx.capsule(0.068, 0.32), shirt, Vector3(0, -0.14, 0))
		Fx.add_mesh(arm, _cyl(0.072, 0.072, 0.04), trim, Vector3(0, -0.27, 0))
		Fx.add_mesh(fore, Fx.capsule(0.056, 0.28), skin, Vector3(0, -0.13, 0))
		Fx.add_mesh(fore, Fx.box(Vector3(0.075, 0.1, 0.05)), skin, Vector3(0, -FOREARM, 0))
		Fx.add_mesh(fore, Fx.box(Vector3(0.025, 0.05, 0.025)), skin, Vector3(side * -0.04, -0.28, -0.025))
		if side < 0:
			Fx.add_mesh(fore, _cyl(0.06, 0.06, 0.03), Color(0.1, 0.1, 0.1), Vector3(0, -0.22, 0))

	# Legs
	for side in [-1.0, 1.0]:
		var suffix := "L" if side < 0 else "R"
		var leg := _joint(hips, "Leg" + suffix, Vector3(side * 0.11, -0.05, 0))
		var shin := _joint(leg, "Shin" + suffix, Vector3(0, -0.43, 0))
		Fx.add_mesh(leg, Fx.capsule(0.09, 0.48), pants, Vector3(0, -0.2, 0))
		Fx.add_mesh(leg, Fx.box(Vector3(0.05, 0.1, 0.1)), pants.darkened(0.2), Vector3(side * 0.085, -0.2, 0))
		Fx.add_mesh(shin, Fx.capsule(0.075, 0.42), pants, Vector3(0, -0.18, 0))
		Fx.add_mesh(shin, _cyl(0.08, 0.085, 0.14), boots, Vector3(0, -0.36, 0))
		Fx.add_mesh(shin, Fx.box(Vector3(0.13, 0.1, 0.25)), boots, Vector3(0, -0.4, -0.05))
		Fx.add_mesh(shin, Fx.box(Vector3(0.14, 0.03, 0.27)), sole, Vector3(0, -0.455, -0.05))

	# Gear. These were designed in standing coordinates, so they sit on an
	# anchor that undoes the joint's height.
	var head_gear := _joint(head, "HeadGear", Vector3(0, -HEAD_Y, 0))
	var back_gear := _joint(spine, "BackGear", Vector3(0, -SPINE_Y, 0))
	_add_hat(head_gear, str(look.get("hat", "none")), shirt)
	_add_face(head_gear, str(look.get("face", "none")))
	_add_back(back_gear, str(look.get("back", "none")))
	return root


static func _joint(parent: Node3D, joint_name: String, pos: Vector3, rot: Vector3 = Vector3.ZERO) -> Node3D:
	var j := Node3D.new()
	j.name = joint_name
	j.position = pos
	j.rotation = rot
	parent.add_child(j)
	return j


static func _cyl(top: float, bottom: float, height: float) -> CylinderMesh:
	var m := CylinderMesh.new()
	m.top_radius = top
	m.bottom_radius = bottom
	m.height = height
	m.radial_segments = 16
	return m

static func _add_hat(root: Node3D, id: String, shirt: Color) -> void:
	match id:
		"cap":
			Fx.add_mesh(root, Fx.cylinder(0.205, 0.12), shirt.darkened(0.2), Vector3(0, 1.8, 0))
			Fx.add_mesh(root, Fx.box(Vector3(0.3, 0.03, 0.2)), shirt.darkened(0.3), Vector3(0, 1.76, -0.22))
		"beanie":
			var b := Fx.add_mesh(root, Fx.sphere(0.215), Color(0.6, 0.12, 0.12), Vector3(0, 1.72, 0.01))
			b.scale = Vector3(1, 0.85, 1)
			Fx.add_mesh(root, Fx.sphere(0.06), Color(0.9, 0.9, 0.9), Vector3(0, 1.92, 0.01))
		"hardhat":
			Fx.add_mesh(root, Fx.cylinder(0.22, 0.14), Color(0.95, 0.75, 0.1), Vector3(0, 1.83, 0))
			Fx.add_mesh(root, Fx.cylinder(0.28, 0.03), Color(0.95, 0.75, 0.1), Vector3(0, 1.77, 0))
		"ranger":
			Fx.add_mesh(root, Fx.cylinder(0.36, 0.03), Color(0.45, 0.32, 0.18), Vector3(0, 1.79, 0))
			Fx.add_mesh(root, Fx.cylinder(0.18, 0.17), Color(0.45, 0.32, 0.18), Vector3(0, 1.88, 0))
			Fx.add_mesh(root, Fx.cylinder(0.185, 0.04), Color(0.2, 0.14, 0.08), Vector3(0, 1.82, 0))
		"helmet":
			var h := Fx.add_mesh(root, Fx.sphere(0.24), Color(0.3, 0.35, 0.22), Vector3(0, 1.74, 0))
			h.scale = Vector3(1, 0.78, 1.05)
		"crown":
			Fx.add_mesh(root, Fx.cylinder(0.19, 0.1), Color(1.0, 0.78, 0.2), Vector3(0, 1.87, 0), true)
			for i in 5:
				var angle := TAU * i / 5.0
				Fx.add_mesh(root, Fx.box(Vector3(0.05, 0.1, 0.05)), Color(1.0, 0.78, 0.2),
					Vector3(sin(angle) * 0.17, 1.96, cos(angle) * 0.17), true)


static func _add_face(root: Node3D, id: String) -> void:
	match id:
		"glasses":
			Fx.add_mesh(root, Fx.box(Vector3(0.3, 0.06, 0.04)), Color(0.05, 0.05, 0.05), Vector3(0, 1.69, -0.195))
		"bandana":
			Fx.add_mesh(root, Fx.box(Vector3(0.36, 0.15, 0.08)), Color(0.65, 0.1, 0.1), Vector3(0, 1.58, -0.16))
		"goggles":
			Fx.add_mesh(root, Fx.box(Vector3(0.34, 0.08, 0.06)), Color(0.2, 1.0, 0.4), Vector3(0, 1.7, -0.19), true)
			Fx.add_mesh(root, Fx.box(Vector3(0.42, 0.04, 0.4)), Color(0.1, 0.1, 0.1), Vector3(0, 1.7, 0))
		"gasmask":
			Fx.add_mesh(root, Fx.box(Vector3(0.3, 0.24, 0.1)), Color(0.15, 0.17, 0.15), Vector3(0, 1.62, -0.17))
			var filter := Fx.add_mesh(root, Fx.cylinder(0.07, 0.1), Color(0.3, 0.3, 0.28), Vector3(0, 1.55, -0.25))
			filter.rotation.x = PI / 2.0


static func _add_back(root: Node3D, id: String) -> void:
	match id:
		"backpack":
			Fx.add_mesh(root, Fx.box(Vector3(0.4, 0.5, 0.2)), Color(0.4, 0.28, 0.16), Vector3(0, 1.15, 0.24))
		"radio":
			Fx.add_mesh(root, Fx.box(Vector3(0.34, 0.52, 0.2)), Color(0.2, 0.26, 0.18), Vector3(0, 1.15, 0.24))
			Fx.add_mesh(root, Fx.box(Vector3(0.02, 0.7, 0.02)), Color(0.1, 0.1, 0.1), Vector3(0.12, 1.65, 0.3))
			Fx.add_mesh(root, Fx.sphere(0.03), Color(1, 0.2, 0.1), Vector3(0.12, 2.0, 0.3), true)


## Is this item unlocked at this player level?
static func unlocked(list: Array, id: String, player_level: int) -> bool:
	for item in list:
		if item["id"] == id:
			return item["level"] <= player_level
	return false
