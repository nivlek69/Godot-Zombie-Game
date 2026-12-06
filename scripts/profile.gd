extends Node
## Always loaded (an "autoload"). Your saved progress on THIS computer:
## name, character look, level, XP, skill upgrades, gun levels, gun colours,
## story progress and best wave. Saved in user://profile.cfg.

signal changed
signal leveled_up(new_level: int)
signal gun_leveled_up(weapon: String, new_level: int)

## Testing: run with "-- --profile=NAME" to use a separate save file.
var save_path := "user://profile.cfg"
const MAX_LEVEL := 50

## Character upgrades bought with skill points (1 point per level).
const PERKS := {
	"vitality": {"name": "Vitality", "desc": "+15 max health", "max": 5},
	"swift": {"name": "Swift Feet", "desc": "+5% move speed", "max": 5},
	"hands": {"name": "Quick Hands", "desc": "-8% reload time", "max": 5},
	"tough": {"name": "Thick Skin", "desc": "-6% damage taken", "max": 5},
	"medic": {"name": "Field Medic", "desc": "Revive teammates 20% faster", "max": 3},
	"wallet": {"name": "Deep Pockets", "desc": "+150 starting points", "max": 4},
}
const PERK_ORDER := ["vitality", "swift", "hands", "tough", "medic", "wallet"]

## Gun XP needed to reach gun level 1, 2, 3 ... 10.
const GUN_LEVEL_XP := [0, 100, 250, 500, 850, 1300, 1900, 2600, 3500, 4600]

## Gun colours, unlocked by gun level.
const GUN_SKINS := [
	{"name": "Factory", "level": 1, "color": null},
	{"name": "Desert", "level": 3, "color": Color(0.72, 0.6, 0.4)},
	{"name": "Forest", "level": 5, "color": Color(0.22, 0.38, 0.2)},
	{"name": "Crimson", "level": 7, "color": Color(0.6, 0.07, 0.07)},
	{"name": "Gold", "level": 10, "color": Color(1.0, 0.78, 0.2)},
]

var player_name := "Survivor"
var appearance := {"shirt": 0, "pants": 0, "skin": 1, "hat": "none", "face": "none", "back": "none"}
var level := 1
var xp := 0                 # XP towards the next level
var skill_points := 0
var perks := {}             # perk id -> rank
var gun_xp := {}            # weapon id -> XP
var gun_skin := {}          # weapon id -> index into GUN_SKINS
var story_done := 0         # how many story chapters are finished
var best_wave := 0
## music / sfx: volume 0..1, mouse: sensitivity multiplier
## quality: 0 = low, 1 = medium, 2 = high, 3 = ultra. rain: 1 = on, 0 = off.
var settings := {"music": 0.6, "sfx": 0.9, "mouse": 1.0, "fov": 80.0, "quality": 2.0, "rain": 1.0}

var _dirty := false
var _save_timer := 0.0


func _ready() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--profile="):
			save_path = "user://profile_%s.cfg" % arg.get_slice("=", 1)
	load_profile()


func _process(delta: float) -> void:
	_save_timer -= delta
	if _dirty and _save_timer <= 0.0:
		save_profile()


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST or what == NOTIFICATION_PREDELETE:
		if _dirty:
			save_profile()


# ================================================================ saving

func load_profile() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(save_path) != OK:
		return
	player_name = cfg.get_value("profile", "name", player_name)
	var saved_look: Dictionary = cfg.get_value("profile", "appearance", {})
	for key in saved_look:
		appearance[key] = saved_look[key]
	level = cfg.get_value("profile", "level", 1)
	xp = cfg.get_value("profile", "xp", 0)
	skill_points = cfg.get_value("profile", "skill_points", 0)
	perks = cfg.get_value("profile", "perks", {})
	gun_xp = cfg.get_value("profile", "gun_xp", {})
	gun_skin = cfg.get_value("profile", "gun_skin", {})
	story_done = cfg.get_value("profile", "story_done", 0)
	best_wave = cfg.get_value("profile", "best_wave", 0)
	var saved_settings: Dictionary = cfg.get_value("profile", "settings", {})
	for key in saved_settings:
		settings[key] = saved_settings[key]


func save_profile() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("profile", "name", player_name)
	cfg.set_value("profile", "appearance", appearance)
	cfg.set_value("profile", "level", level)
	cfg.set_value("profile", "xp", xp)
	cfg.set_value("profile", "skill_points", skill_points)
	cfg.set_value("profile", "perks", perks)
	cfg.set_value("profile", "gun_xp", gun_xp)
	cfg.set_value("profile", "gun_skin", gun_skin)
	cfg.set_value("profile", "story_done", story_done)
	cfg.set_value("profile", "best_wave", best_wave)
	cfg.set_value("profile", "settings", settings)
	cfg.save(save_path)
	_dirty = false


## Saves soon (within a few seconds) instead of on every kill.
func _mark_dirty() -> void:
	if not _dirty:
		_save_timer = 3.0
	_dirty = true
	changed.emit()


# ================================================================ level and XP

func xp_to_next() -> int:
	return 200 + (level - 1) * 100


func add_xp(amount: int) -> void:
	xp += amount
	while level < MAX_LEVEL and xp >= xp_to_next():
		xp -= xp_to_next()
		level += 1
		skill_points += 1
		leveled_up.emit(level)
	_mark_dirty()


func perk_rank(id: String) -> int:
	return int(perks.get(id, 0))


func can_buy_perk(id: String) -> bool:
	return skill_points > 0 and perk_rank(id) < int(PERKS[id]["max"])


func buy_perk(id: String) -> void:
	if not can_buy_perk(id):
		return
	perks[id] = perk_rank(id) + 1
	skill_points -= 1
	save_profile()
	changed.emit()


## Gives back all spent skill points.
func reset_perks() -> void:
	for id in perks:
		skill_points += int(perks[id])
	perks = {}
	save_profile()
	changed.emit()


func max_health() -> float:
	return 100.0 + 15.0 * perk_rank("vitality")


func speed_mult() -> float:
	return 1.0 + 0.05 * perk_rank("swift")


func reload_mult() -> float:
	return 1.0 - 0.08 * perk_rank("hands")


func damage_taken_mult() -> float:
	return 1.0 - 0.06 * perk_rank("tough")


func revive_mult() -> float:
	return 1.0 + 0.2 * perk_rank("medic")


func start_points_bonus() -> int:
	return 150 * perk_rank("wallet")


# ================================================================ guns

func gun_level(weapon: String) -> int:
	var amount := int(gun_xp.get(weapon, 0))
	var lvl := 1
	for i in GUN_LEVEL_XP.size():
		if amount >= GUN_LEVEL_XP[i]:
			lvl = i + 1
	return lvl


## 0..1 progress towards the next gun level (1 when maxed).
func gun_progress(weapon: String) -> float:
	var lvl := gun_level(weapon)
	if lvl >= GUN_LEVEL_XP.size():
		return 1.0
	var start: int = GUN_LEVEL_XP[lvl - 1]
	var end: int = GUN_LEVEL_XP[lvl]
	return float(int(gun_xp.get(weapon, 0)) - start) / float(end - start)


func add_gun_xp(weapon: String, amount: int) -> void:
	var before := gun_level(weapon)
	gun_xp[weapon] = int(gun_xp.get(weapon, 0)) + amount
	var after := gun_level(weapon)
	if after > before:
		gun_leveled_up.emit(weapon, after)
	_mark_dirty()


func gun_damage_mult(weapon: String) -> float:
	return 1.0 + 0.06 * (gun_level(weapon) - 1)


func gun_mag(weapon: String, base_mag: int) -> int:
	return int(round(base_mag * (1.0 + 0.05 * (gun_level(weapon) - 1))))


func gun_reload_mult(weapon: String) -> float:
	return 1.0 - 0.03 * (gun_level(weapon) - 1)


func set_gun_skin(weapon: String, index: int) -> void:
	if GUN_SKINS[index]["level"] <= gun_level(weapon):
		gun_skin[weapon] = index
		save_profile()
		changed.emit()


# ================================================================ look and story

func set_look(part: String, value) -> void:
	appearance[part] = value
	save_profile()
	changed.emit()


func set_setting(key: String, value: float) -> void:
	settings[key] = value
	# Saved shortly; no "changed" signal so sliders aren't rebuilt mid-drag.
	if not _dirty:
		_save_timer = 1.0
	_dirty = true


func set_player_name(new_name: String) -> void:
	player_name = new_name.strip_edges().substr(0, 16)
	if player_name == "":
		player_name = "Survivor"
	_mark_dirty()


func complete_chapter(chapters_done: int) -> void:
	if chapters_done > story_done:
		story_done = chapters_done
		save_profile()
		changed.emit()


func record_wave(wave: int) -> void:
	if wave > best_wave:
		best_wave = wave
		save_profile()
		changed.emit()


## What other players need to draw your character.
func look_for_network() -> Dictionary:
	var look := appearance.duplicate()
	look["gun_skins"] = gun_skin.duplicate()
	return look


## Sent to the host when you join: your look and what your upgrades do.
func server_summary(weapon_ids: Array) -> Dictionary:
	var dmg := {}
	for w in weapon_ids:
		dmg[w] = gun_damage_mult(w)
	return {
		"name": player_name,
		"look": look_for_network(),
		"max_hp": max_health(),
		"damage_taken": damage_taken_mult(),
		"revive_mult": revive_mult(),
		"start_bonus": start_points_bonus(),
		"gun_dmg": dmg,
	}
