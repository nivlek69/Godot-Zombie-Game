extends CanvasLayer
## Everything drawn on top of the game while playing: health, points,
## level, ammo, wave / story objective, boss health, radio messages,
## XP popups, prompts, scoreboard and the in-game menu.

signal resume_pressed
signal leave_pressed

const Shop = preload("res://scripts/shop.gd")

const ACCENT := Color(0.75, 0.95, 0.4)
const DANGER := Color(1.0, 0.35, 0.3)
const SPEAKER_COLORS := {
	"Ranger Hale": Color(0.55, 0.85, 1.0),
	"Dr. Marlow": Color(1.0, 0.6, 0.85),
	"Radio": Color(0.7, 0.7, 0.7),
	"???": Color(1.0, 0.4, 0.4),
}

var pause_panel: Control
var pause_info: Label
var pause_note: Label

var game: Control
var wave_label: Label
var objective_label: Label
var boss_box: VBoxContainer
var boss_name: Label
var boss_bar: ProgressBar
var announce_label: Label
var crosshair: Label
var hitmarker: Label
var health_bar: ProgressBar
var points_label: Label
var level_label: Label
var xp_label: Label
var ammo_label: Label
var weapon_label: Label
var prompt_label: Label
var down_label: Label
var damage_flash: ColorRect
var scoreboard: PanelContainer
var scoreboard_text: Label
var radio_panel: PanelContainer
var radio_speaker: Label
var radio_text: Label
var gear_label: Label
var perks_label: Label
var powerup_label: Label
## Name of the teammate you're watching after bleeding out (empty if none).
var spectating := ""

var announce_left := 0.0
var hitmarker_left := 0.0
var xp_left := 0.0
var xp_total := 0
var radio_queue := []
var radio_left := 0.0


func _ready() -> void:
	_build_game_hud()
	_build_pause()
	visible = false


func _process(delta: float) -> void:
	announce_left -= delta
	announce_label.modulate.a = clampf(announce_left, 0.0, 1.0)
	hitmarker_left -= delta
	hitmarker.visible = hitmarker_left > 0.0
	damage_flash.color.a = maxf(damage_flash.color.a - delta * 1.2, 0.0)
	if damage_flash.color.a <= 0.0:
		damage_flash.color = Color(0.7, 0.0, 0.0, 0.0)
	xp_left -= delta
	xp_label.modulate.a = clampf(xp_left, 0.0, 1.0)
	if xp_left <= 0.0:
		xp_total = 0
	# Radio messages, one after another.
	radio_left -= delta
	if radio_left <= 0.0:
		if radio_queue.is_empty():
			radio_panel.visible = false
		else:
			var line: Array = radio_queue.pop_front()
			var speaker := str(line[0])
			radio_speaker.text = speaker if speaker != "" else "..."
			radio_speaker.add_theme_color_override("font_color", SPEAKER_COLORS.get(speaker, ACCENT))
			radio_text.text = str(line[1])
			radio_panel.visible = true
			Sound.play("radio_static", -14.0)
			radio_left = 2.0 + str(line[1]).length() / 22.0


# ================================================================ called by main.gd

func show_pause(on: bool, info: String = "", paused: bool = false) -> void:
	pause_panel.visible = on
	pause_note.text = "(Solo: the game is paused)" if paused else "(The game keeps going while this is open!)"
	pause_info.text = info


func announce(text: String, seconds: float = 3.0) -> void:
	announce_label.text = text
	announce_left = seconds


func queue_dialogue(lines: Array) -> void:
	for line in lines:
		radio_queue.append(line)


func show_xp(amount: int) -> void:
	xp_total += amount
	xp_label.text = "+%d XP" % xp_total
	xp_left = 1.5


func show_hitmarker(kill: bool) -> void:
	hitmarker_left = 0.12
	hitmarker.modulate = DANGER if kill else Color.WHITE


func flash_damage() -> void:
	damage_flash.color.a = 0.35


## Big white flash (Nuke power-up).
func flash_white() -> void:
	damage_flash.color = Color(1.0, 0.95, 0.85, 0.8)


func show_scoreboard(on: bool) -> void:
	scoreboard.visible = on


func update_game(state: Dictionary, me: Dictionary, gun: Dictionary, prompt: String) -> void:
	# Top of the screen: wave, or story chapter and objective
	objective_label.text = ""
	if state.get("mode", "endless") == "story":
		wave_label.text = "CHAPTER %d · %s" % [int(state.get("chapter", 0)) + 1, state.get("chapter_title", "")]
		objective_label.text = state.get("objective", "")
		if state.get("game_over", false):
			objective_label.text = "Mission failed... restarting from the checkpoint"
	else:
		var wave: int = state.get("wave", 0)
		var break_left: float = state.get("break_left", 0.0)
		if state.get("game_over", false):
			wave_label.text = "GAME OVER"
		elif break_left > 0.0:
			wave_label.text = "Wave %d starts in %d" % [wave + 1, ceili(break_left)]
		else:
			wave_label.text = "WAVE %d     Zombies left: %d" % [wave, state.get("zombies_left", 0)]

	var boss: Dictionary = state.get("boss", {})
	boss_box.visible = not boss.is_empty()
	if not boss.is_empty():
		boss_name.text = boss["name"]
		boss_bar.value = boss["frac"]

	health_bar.max_value = me.get("max_hp", 100.0)
	health_bar.value = me.get("hp", 100.0)
	points_label.text = "%d pts" % me.get("points", 0)
	level_label.text = "Lv %d   %d / %d XP" % [Profile.level, Profile.xp, Profile.xp_to_next()]

	if not gun.is_empty():
		weapon_label.text = "%s  Lv %d   [%d/%d]" % [gun["weapon"], gun["level"], gun["slot"], gun["slots"]]
		ammo_label.text = "RELOADING" if gun["reloading"] else "%d / %d" % [gun["mag"], gun["reserve"]]
		ammo_label.modulate = DANGER if gun["mag"] == 0 else Color.WHITE
		gear_label.text = "Grenades: %d [G]     Knife [V]" % int(me.get("grenades", 0))
		if state.get("solo", false):
			gear_label.text = "Self-revives: %d     " % int(me.get("self_revives", 0)) + gear_label.text

	var perk_names := []
	for id in me.get("perks", []):
		perk_names.append(Shop.perk(id).get("name", id))
	perks_label.text = ("Perks: " + ", ".join(perk_names)) if not perk_names.is_empty() else ""

	var active := []
	if state.get("double_left", 0.0) > 0.0:
		active.append("DOUBLE POINTS %d" % ceili(state["double_left"]))
	if state.get("insta_left", 0.0) > 0.0:
		active.append("INSTA-KILL %d" % ceili(state["insta_left"]))
	powerup_label.text = "\n".join(active)
	prompt_label.text = prompt
	if me.get("dead", false):
		down_label.text = "You're out! You'll be back soon."
		if spectating != "":
			down_label.text += "\nWatching %s  (click to switch)" % spectating
	elif me.get("downed", false):
		var revive: float = me.get("revive", 0.0)
		if me.get("self_reviving", false):
			var after := int(me.get("self_revives", 1)) - 1
			down_label.text = "YOU'RE DOWN!\nGetting back up... %d%%   (%d self-revive%s left after this)" % [
				int(revive * 100.0), after, "" if after == 1 else "s"]
		elif revive > 0.0:
			down_label.text = "Being revived... %d%%" % int(revive * 100.0)
		else:
			down_label.text = "YOU'RE DOWN!\nA teammate can revive you (hold E).  %d s left" % ceili(me.get("bleed", 0.0))
	else:
		down_label.text = ""
	crosshair.visible = not me.get("dead", false) and not gun.get("aiming", false)

	var rows := []
	var ps: Dictionary = state.get("players", {})
	for id in ps:
		rows.append(ps[id])
	rows.sort_custom(func(a, b): return a["points"] > b["points"])
	var text := "SURVIVORS                  KILLS     POINTS\n"
	for r in rows:
		var status := ""
		if r["dead"]:
			status = "  (out)"
		elif r["downed"]:
			status = "  (down)"
		text += "%-24s %6d %10d%s\n" % [r["name"], r["kills"], r["points"], status]
	scoreboard_text.text = text


# ================================================================ building the UI

func _make_label(font_size: int, align: HorizontalAlignment = HORIZONTAL_ALIGNMENT_CENTER) -> Label:
	var l := Label.new()
	l.add_theme_font_size_override("font_size", font_size)
	l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
	l.add_theme_constant_override("outline_size", maxi(4, font_size / 5))
	l.horizontal_alignment = align
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


## Puts a control in a full-width strip at a height on the screen.
## anchor_y: 0 = top, 1 = bottom. offset_y moves it in pixels.
func _strip(parent: Control, c: Control, anchor_y: float, offset_y: float, height: float) -> void:
	c.anchor_left = 0.0
	c.anchor_right = 1.0
	c.anchor_top = anchor_y
	c.anchor_bottom = anchor_y
	c.offset_left = 24
	c.offset_right = -24
	c.offset_top = offset_y
	c.offset_bottom = offset_y + height
	parent.add_child(c)


func _full_rect(c: Control) -> void:
	c.set_anchors_preset(Control.PRESET_FULL_RECT)
	c.offset_left = 0
	c.offset_top = 0
	c.offset_right = 0
	c.offset_bottom = 0


func _bar(color: Color) -> ProgressBar:
	var bar := ProgressBar.new()
	bar.show_percentage = false
	var bg := StyleBoxFlat.new()
	bg.bg_color = Color(0, 0, 0, 0.6)
	var fill := StyleBoxFlat.new()
	fill.bg_color = color
	bar.add_theme_stylebox_override("background", bg)
	bar.add_theme_stylebox_override("fill", fill)
	return bar


func _build_game_hud() -> void:
	game = Control.new()
	_full_rect(game)
	game.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(game)

	damage_flash = ColorRect.new()
	damage_flash.color = Color(0.7, 0.0, 0.0, 0.0)
	damage_flash.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_full_rect(damage_flash)
	game.add_child(damage_flash)

	crosshair = _make_label(26)
	crosshair.text = "+"
	crosshair.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_full_rect(crosshair)
	game.add_child(crosshair)

	hitmarker = _make_label(42)
	hitmarker.text = "x"
	hitmarker.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_full_rect(hitmarker)
	game.add_child(hitmarker)

	wave_label = _make_label(28)
	_strip(game, wave_label, 0.0, 12, 42)
	objective_label = _make_label(22)
	objective_label.add_theme_color_override("font_color", Color(1.0, 0.9, 0.5))
	_strip(game, objective_label, 0.0, 52, 34)

	boss_box = VBoxContainer.new()
	boss_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	boss_box.anchor_left = 0.5
	boss_box.anchor_right = 0.5
	boss_box.offset_left = -260
	boss_box.offset_right = 260
	boss_box.offset_top = 92
	boss_box.offset_bottom = 150
	game.add_child(boss_box)
	boss_name = _make_label(22)
	boss_name.add_theme_color_override("font_color", DANGER)
	boss_box.add_child(boss_name)
	boss_bar = _bar(Color(0.7, 0.05, 0.05))
	boss_bar.max_value = 1.0
	boss_bar.custom_minimum_size = Vector2(0, 16)
	boss_box.add_child(boss_bar)

	announce_label = _make_label(42)
	announce_label.add_theme_color_override("font_color", ACCENT)
	_strip(game, announce_label, 0.22, 0, 130)

	xp_label = _make_label(26, HORIZONTAL_ALIGNMENT_RIGHT)
	xp_label.add_theme_color_override("font_color", Color(0.5, 0.8, 1.0))
	_strip(game, xp_label, 0.45, 0, 36)

	down_label = _make_label(28)
	down_label.add_theme_color_override("font_color", DANGER)
	_strip(game, down_label, 0.55, 0, 90)

	prompt_label = _make_label(22)
	_strip(game, prompt_label, 0.62, 30, 36)

	weapon_label = _make_label(22, HORIZONTAL_ALIGNMENT_RIGHT)
	_strip(game, weapon_label, 1.0, -100, 32)
	ammo_label = _make_label(40, HORIZONTAL_ALIGNMENT_RIGHT)
	_strip(game, ammo_label, 1.0, -70, 54)

	gear_label = _make_label(17, HORIZONTAL_ALIGNMENT_RIGHT)
	gear_label.add_theme_color_override("font_color", Color(0.8, 0.85, 0.8))
	_strip(game, gear_label, 1.0, -128, 26)

	perks_label = _make_label(17, HORIZONTAL_ALIGNMENT_LEFT)
	perks_label.add_theme_color_override("font_color", Color(1.0, 0.7, 0.4))
	_strip(game, perks_label, 0.0, 16, 26)

	powerup_label = _make_label(24, HORIZONTAL_ALIGNMENT_RIGHT)
	powerup_label.add_theme_color_override("font_color", Color(1.0, 0.85, 0.2))
	_strip(game, powerup_label, 0.0, 70, 70)

	level_label = _make_label(18, HORIZONTAL_ALIGNMENT_LEFT)
	level_label.add_theme_color_override("font_color", Color(0.5, 0.8, 1.0))
	_strip(game, level_label, 1.0, -126, 28)
	points_label = _make_label(30, HORIZONTAL_ALIGNMENT_LEFT)
	points_label.add_theme_color_override("font_color", Color(1.0, 0.85, 0.3))
	_strip(game, points_label, 1.0, -98, 40)

	health_bar = _bar(Color(0.75, 0.15, 0.12))
	health_bar.max_value = 100.0
	health_bar.anchor_top = 1.0
	health_bar.anchor_bottom = 1.0
	health_bar.offset_left = 24
	health_bar.offset_right = 324
	health_bar.offset_top = -54
	health_bar.offset_bottom = -26
	game.add_child(health_bar)

	# Radio messages (story), above the health bar
	radio_panel = PanelContainer.new()
	radio_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var radio_style := StyleBoxFlat.new()
	radio_style.bg_color = Color(0.02, 0.05, 0.04, 0.75)
	radio_style.set_content_margin_all(12)
	radio_style.set_corner_radius_all(6)
	radio_panel.add_theme_stylebox_override("panel", radio_style)
	radio_panel.anchor_top = 1.0
	radio_panel.anchor_bottom = 1.0
	radio_panel.offset_left = 24
	radio_panel.offset_right = 560
	radio_panel.offset_top = -260
	radio_panel.offset_bottom = -140
	radio_panel.visible = false
	game.add_child(radio_panel)
	var radio_box := VBoxContainer.new()
	radio_panel.add_child(radio_box)
	radio_speaker = _make_label(18, HORIZONTAL_ALIGNMENT_LEFT)
	radio_box.add_child(radio_speaker)
	radio_text = _make_label(19, HORIZONTAL_ALIGNMENT_LEFT)
	radio_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	radio_text.custom_minimum_size = Vector2(500, 0)
	radio_box.add_child(radio_text)

	scoreboard = PanelContainer.new()
	scoreboard.anchor_left = 0.5
	scoreboard.anchor_right = 0.5
	scoreboard.anchor_top = 0.5
	scoreboard.anchor_bottom = 0.5
	scoreboard.offset_left = -300
	scoreboard.offset_right = 300
	scoreboard.offset_top = -180
	scoreboard.offset_bottom = 180
	scoreboard.visible = false
	game.add_child(scoreboard)
	scoreboard_text = _make_label(20, HORIZONTAL_ALIGNMENT_LEFT)
	scoreboard.add_child(scoreboard_text)


func _build_pause() -> void:
	pause_panel = Control.new()
	_full_rect(pause_panel)
	add_child(pause_panel)
	pause_panel.visible = false
	var bg := ColorRect.new()
	bg.color = Color(0, 0, 0, 0.6)
	_full_rect(bg)
	pause_panel.add_child(bg)
	var center := CenterContainer.new()
	_full_rect(center)
	pause_panel.add_child(center)
	var box := VBoxContainer.new()
	box.custom_minimum_size = Vector2(380, 0)
	box.add_theme_constant_override("separation", 10)
	center.add_child(box)
	var title := _make_label(40)
	title.text = "MENU"
	box.add_child(title)
	pause_note = _make_label(15)
	pause_note.text = "(The game keeps going while this is open!)"
	box.add_child(pause_note)
	pause_info = _make_label(17)
	pause_info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(pause_info)
	var resume := Button.new()
	resume.text = "Resume"
	resume.custom_minimum_size = Vector2(0, 44)
	resume.pressed.connect(func(): resume_pressed.emit())
	box.add_child(resume)
	var leave := Button.new()
	leave.text = "Leave game"
	leave.custom_minimum_size = Vector2(0, 44)
	leave.pressed.connect(func(): leave_pressed.emit())
	box.add_child(leave)
