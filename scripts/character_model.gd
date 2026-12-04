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


static func build(look: Dictionary) -> Node3D:
	var root := Node3D.new()
	root.name = "Body"
	var shirt: Color = SHIRT_COLORS[int(look.get("shirt", 0)) % SHIRT_COLORS.size()]
	var pants: Color = PANTS_COLORS[int(look.get("pants", 0)) % PANTS_COLORS.size()]
	var skin: Color = SKIN_TONES[int(look.get("skin", 1)) % SKIN_TONES.size()]
	var boots := Color(0.1, 0.08, 0.07)

	Fx.add_mesh(root, Fx.box(Vector3(0.2, 0.8, 0.24)), pants, Vector3(-0.12, 0.48, 0))
	Fx.add_mesh(root, Fx.box(Vector3(0.2, 0.8, 0.24)), pants, Vector3(0.12, 0.48, 0))
	Fx.add_mesh(root, Fx.box(Vector3(0.22, 0.12, 0.3)), boots, Vector3(-0.12, 0.06, -0.03))
	Fx.add_mesh(root, Fx.box(Vector3(0.22, 0.12, 0.3)), boots, Vector3(0.12, 0.06, -0.03))
	Fx.add_mesh(root, Fx.box(Vector3(0.5, 0.62, 0.28)), shirt, Vector3(0, 1.18, 0))
	Fx.add_mesh(root, Fx.box(Vector3(0.14, 0.58, 0.16)), shirt, Vector3(-0.33, 1.17, 0))
	Fx.add_mesh(root, Fx.box(Vector3(0.14, 0.58, 0.16)), shirt, Vector3(0.33, 1.17, 0))
	Fx.add_mesh(root, Fx.sphere(0.075), skin, Vector3(-0.33, 0.83, 0))
	Fx.add_mesh(root, Fx.sphere(0.075), skin, Vector3(0.33, 0.83, 0))
	Fx.add_mesh(root, Fx.box(Vector3(0.12, 0.1, 0.12)), skin, Vector3(0, 1.52, 0))
	Fx.add_mesh(root, Fx.sphere(0.2), skin, Vector3(0, 1.66, 0))
	Fx.add_mesh(root, Fx.sphere(0.03), Color(0.05, 0.05, 0.05), Vector3(-0.07, 1.69, -0.185))
	Fx.add_mesh(root, Fx.sphere(0.03), Color(0.05, 0.05, 0.05), Vector3(0.07, 1.69, -0.185))

	_add_hat(root, str(look.get("hat", "none")), shirt)
	_add_face(root, str(look.get("face", "none")))
	_add_back(root, str(look.get("back", "none")))
	return root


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
