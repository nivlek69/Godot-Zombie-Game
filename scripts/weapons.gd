extends RefCounted
## Every gun in the game. Change these numbers to rebalance weapons.
##   damage  - per bullet (headshots do double)
##   rate    - seconds between shots
##   auto    - true = hold the mouse button to keep firing
##   pellets - bullets per shot (shotgun fires many)
##   spread  - how inaccurate it is (0 = perfect)
##   reload  - seconds to reload
##   recoil  - how much the view kicks up per shot

const DATA := {
	"pistol": {
		"name": "Pistol", "damage": 30.0, "rate": 0.2, "mag": 12, "reserve": 96,
		"auto": false, "pellets": 1, "spread": 0.006, "range": 80.0, "reload": 1.2,
		"recoil": 0.015, "color": Color(0.25, 0.25, 0.28), "size": Vector3(0.07, 0.14, 0.3),
	},
	"smg": {
		"name": "SMG", "damage": 22.0, "rate": 0.075, "mag": 32, "reserve": 256,
		"auto": true, "pellets": 1, "spread": 0.03, "range": 60.0, "reload": 1.6,
		"recoil": 0.008, "color": Color(0.2, 0.3, 0.25), "size": Vector3(0.08, 0.16, 0.5),
	},
	"shotgun": {
		"name": "Shotgun", "damage": 18.0, "rate": 0.75, "mag": 6, "reserve": 48,
		"auto": false, "pellets": 9, "spread": 0.075, "range": 30.0, "reload": 2.4,
		"recoil": 0.07, "color": Color(0.4, 0.25, 0.15), "size": Vector3(0.09, 0.13, 0.8),
	},
	"rifle": {
		"name": "Assault Rifle", "damage": 42.0, "rate": 0.11, "mag": 30, "reserve": 240,
		"auto": true, "pellets": 1, "spread": 0.012, "range": 100.0, "reload": 1.9,
		"recoil": 0.012, "color": Color(0.18, 0.2, 0.15), "size": Vector3(0.08, 0.16, 0.75),
	},
	"lmg": {
		"name": "LMG", "damage": 38.0, "rate": 0.09, "mag": 80, "reserve": 320,
		"auto": true, "pellets": 1, "spread": 0.035, "range": 90.0, "reload": 3.5,
		"recoil": 0.01, "color": Color(0.15, 0.15, 0.15), "size": Vector3(0.12, 0.2, 0.9),
	},
	"magnum": {
		"name": "Hand Cannon", "damage": 160.0, "rate": 0.5, "mag": 6, "reserve": 54,
		"auto": false, "pellets": 1, "spread": 0.004, "range": 100.0, "reload": 2.0,
		"recoil": 0.09, "color": Color(0.6, 0.6, 0.65), "size": Vector3(0.08, 0.16, 0.42),
	},
}

## Guns the Mystery Crate can give out.
const CRATE_POOL := ["smg", "shotgun", "rifle", "lmg", "magnum"]
