extends RefCounted
## Everything you can spend points on around the map (besides the Mystery
## Crate): doors to new areas, guns on pedestals ("wall-buys") and perk
## machines. Also the power-ups zombies drop.
##
## Change prices and places here. world_builder.gd builds them, director.gd
## (the host) sells them, main.gd shows the "Press E" prompts.

const USE_RANGE := 2.3

## Doors in the town wall. Each opens a new walled yard with its own
## zombie spawn points.
const DOORS := [
	{
		"id": "chapel", "name": "Chapel Yard", "cost": 1000,
		"pos": Vector3(0, 0, -35), "size": Vector3(5, 5, 1.2),
		"spawns": [Vector3(-9, 0.1, -51), Vector3(9, 0.1, -51)],
	},
	{
		"id": "clinic", "name": "Clinic Lot", "cost": 1250,
		"pos": Vector3(0, 0, 35), "size": Vector3(5, 5, 1.2),
		"spawns": [Vector3(-9, 0.1, 51), Vector3(9, 0.1, 51)],
	},
]

## Guns that sit on pedestals. Buy the gun, or ammo for it if you own it.
const WALL_BUYS := [
	{"weapon": "smg", "cost": 1000, "ammo_cost": 500, "pos": Vector3(-10, 0, -2)},
	{"weapon": "rifle", "cost": 1500, "ammo_cost": 750, "pos": Vector3(8, 0, -48)},
	{"weapon": "shotgun", "cost": 1200, "ammo_cost": 600, "pos": Vector3(-8, 0, 46)},
]

## Perk machines. A perk lasts until you go down.
const PERKS := [
	{"id": "quick_hands", "name": "Quick Hands", "cost": 2000, "pos": Vector3(12, 0, -13),
		"color": Color(0.2, 0.8, 0.3), "info": "reload twice as fast"},
	{"id": "fast_feet", "name": "Fast Feet", "cost": 1500, "pos": Vector3(-12, 0, 13),
		"color": Color(0.2, 0.6, 1.0), "info": "run 15% faster"},
	{"id": "rapid_fire", "name": "Rapid Fire", "cost": 2000, "pos": Vector3(-9, 0, -42),
		"color": Color(1.0, 0.55, 0.1), "info": "shoot 33% faster"},
	{"id": "iron_hide", "name": "Iron Hide", "cost": 2500, "pos": Vector3(9, 0, 42),
		"color": Color(0.9, 0.15, 0.15), "info": "+60% health"},
]

## Power-ups zombies can drop when they die.
const POWERUPS := {
	"max_ammo": {"name": "MAX AMMO", "color": Color(0.3, 1.0, 0.4)},
	"double": {"name": "DOUBLE POINTS", "color": Color(1.0, 0.85, 0.2)},
	"insta": {"name": "INSTA-KILL", "color": Color(1.0, 0.2, 0.2)},
	"nuke": {"name": "NUKE", "color": Color(1.0, 0.5, 0.1)},
}
const POWERUP_CHANCE := 0.035
const POWERUP_LIFETIME := 25.0
const POWERUP_DURATION := 30.0

const GRENADES_PER_REFILL := 2
const MAX_GRENADES := 4


static func door(id: String) -> Dictionary:
	for d in DOORS:
		if d["id"] == id:
			return d
	return {}


static func perk(id: String) -> Dictionary:
	for p in PERKS:
		if p["id"] == id:
			return p
	return {}


## The closest thing to buy within reach of pos, or {} if none.
## Returns {"kind": "door" / "wallbuy" / "perk", "data": ...}.
static func nearest(pos: Vector3, open_doors: Array) -> Dictionary:
	var best := {}
	var best_dist := USE_RANGE
	for d in DOORS:
		if d["id"] in open_doors:
			continue
		var dist := _flat_dist(pos, d["pos"]) - 1.5
		if dist < best_dist:
			best_dist = dist
			best = {"kind": "door", "data": d}
	for w in WALL_BUYS:
		var dist := _flat_dist(pos, w["pos"])
		if dist < best_dist:
			best_dist = dist
			best = {"kind": "wallbuy", "data": w}
	for p in PERKS:
		var dist := _flat_dist(pos, p["pos"])
		if dist < best_dist:
			best_dist = dist
			best = {"kind": "perk", "data": p}
	return best


static func _flat_dist(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()
