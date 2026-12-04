extends CanvasLayer
## Everything drawn on top of the 3D world: the main menu, the pause menu
## and the in-game HUD (health, points, ammo, wave, prompts, scoreboard).

signal host_pressed(player_name: String)
signal join_pressed(player_name: String, address: String)
signal resume_pressed
signal leave_pressed

const ACCENT := Color(0.75, 0.95, 0.4)
const DANGER := Color(1.0, 0.35, 0.3)

var menu: Control
var name_edit: LineEdit
var address_edit: LineEdit
var status_label: Label
var best_label: Label

var pause_panel: Control
var pause_info: Label

var game: Control
var wave_label: Label
var announce_label: Label
var crosshair: Label
var hitmarker: Label
var health_bar: ProgressBar
var points_label: Label
var ammo_label: Label
var weapon_label: Label
var prompt_label: Label
var down_label: Label
var damage_flash: ColorRect
var scoreboard: PanelContainer
var scoreboard_text: Label

var announce_left := 0.0
var hitmarker_left := 0.0


func _ready() -> void:
	_build_game_hud()
	_build_menu()
	_build_pause()
	show_menu()


func _process(delta: float) -> void:
	announce_left -= delta
	announce_label.modulate.a = clampf(announce_left, 0.0, 1.0)
	hitmarker_left -= delta
	hitmarker.visible = hitmarker_left > 0.0
	damage_flash.color.a = maxf(damage_flash.color.a - delta * 1.2, 0.0)


# ================================================================ called by main.gd

func show_menu() -> void:
	menu.visible = true
	game.visible = false
	pause_panel.visible = false


func show_game() -> void:
	menu.visible = false
	game.visible = true
	pause_panel.visible = false
	get_viewport().gui_release_focus()


func show_pause(on: bool, info: String = "") -> void:
	pause_panel.visible = on
	pause_info.text = info


func set_status(text: String) -> void:
	status_label.text = text


func set_best(best_wave: int) -> void:
	best_label.text = "Your best: wave %d" % best_wave if best_wave > 0 else ""


func announce(text: String, seconds: float = 3.0) -> void:
	announce_label.text = text
	announce_left = seconds


func show_hitmarker(kill: bool) -> void:
	hitmarker_left = 0.12
	hitmarker.modulate = DANGER if kill else Color.WHITE


func flash_damage() -> void:
	damage_flash.color.a = 0.35


func show_scoreboard(on: bool) -> void:
	scoreboard.visible = on


func update_game(state: Dictionary, me: Dictionary, gun: Dictionary, prompt: String) -> void:
	var wave: int = state.get("wave", 0)
	var break_left: float = state.get("break_left", 0.0)
	if state.get("game_over", false):
		wave_label.text = "GAME OVER"
	elif break_left > 0.0:
		wave_label.text = "Wave %d starts in %d" % [wave + 1, ceili(break_left)]
	else:
		wave_label.text = "WAVE %d     Zombies left: %d" % [wave, state.get("zombies_left", 0)]

	var hp: float = me.get("hp", 100.0)
	health_bar.value = hp
	points_label.text = "%d pts" % me.get("points", 0)

	if not gun.is_empty():
		weapon_label.text = "%s   [%d/%d]" % [gun["weapon"], gun["slot"], gun["slots"]]
		ammo_label.text = "RELOADING" if gun["reloading"] else "%d / %d" % [gun["mag"], gun["reserve"]]
		ammo_label.modulate = DANGER if gun["mag"] == 0 else Color.WHITE

	prompt_label.text = prompt
	if me.get("dead", false):
		down_label.text = "You're out!\nYou'll be back when the next wave starts."
	elif me.get("downed", false):
		var revive: float = me.get("revive", 0.0)
		if revive > 0.0:
			down_label.text = "Being revived... %d%%" % int(revive * 100.0)
		else:
			down_label.text = "YOU'RE DOWN!\nA teammate can revive you (hold E).  %d s left" % ceili(me.get("bleed", 0.0))
	else:
		down_label.text = ""
	crosshair.visible = not me.get("dead", false)

	# Scoreboard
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


## Puts a label in a full-width strip at a height on the screen.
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
	_strip(game, wave_label, 0.0, 14, 44)

	announce_label = _make_label(44)
	announce_label.add_theme_color_override("font_color", ACCENT)
	_strip(game, announce_label, 0.2, 0, 130)

	down_label = _make_label(28)
	down_label.add_theme_color_override("font_color", DANGER)
	_strip(game, down_label, 0.55, 0, 90)

	prompt_label = _make_label(22)
	_strip(game, prompt_label, 0.62, 30, 36)

	weapon_label = _make_label(22, HORIZONTAL_ALIGNMENT_RIGHT)
	_strip(game, weapon_label, 1.0, -100, 32)
	ammo_label = _make_label(40, HORIZONTAL_ALIGNMENT_RIGHT)
	_strip(game, ammo_label, 1.0, -70, 54)

	points_label = _make_label(30, HORIZONTAL_ALIGNMENT_LEFT)
	points_label.add_theme_color_override("font_color", Color(1.0, 0.85, 0.3))
	_strip(game, points_label, 1.0, -100, 40)

	health_bar = ProgressBar.new()
	health_bar.max_value = 100.0
	health_bar.value = 100.0
	health_bar.show_percentage = false
	var bg := StyleBoxFlat.new()
	bg.bg_color = Color(0, 0, 0, 0.6)
	var fill := StyleBoxFlat.new()
	fill.bg_color = Color(0.75, 0.15, 0.12)
	health_bar.add_theme_stylebox_override("background", bg)
	health_bar.add_theme_stylebox_override("fill", fill)
	health_bar.anchor_left = 0.0
	health_bar.anchor_right = 0.0
	health_bar.anchor_top = 1.0
	health_bar.anchor_bottom = 1.0
	health_bar.offset_left = 24
	health_bar.offset_right = 324
	health_bar.offset_top = -54
	health_bar.offset_bottom = -26
	game.add_child(health_bar)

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


func _build_menu() -> void:
	menu = Control.new()
	_full_rect(menu)
	add_child(menu)
	var bg := ColorRect.new()
	bg.color = Color(0.02, 0.03, 0.03, 0.8)
	_full_rect(bg)
	menu.add_child(bg)
	var center := CenterContainer.new()
	_full_rect(center)
	menu.add_child(center)
	var box := VBoxContainer.new()
	box.custom_minimum_size = Vector2(420, 0)
	box.add_theme_constant_override("separation", 10)
	center.add_child(box)

	var title := _make_label(54)
	title.text = "GODOT ZOMBIE GAME"
	title.add_theme_color_override("font_color", ACCENT)
	box.add_child(title)
	var subtitle := _make_label(20)
	subtitle.text = "Survive the night. Together."
	box.add_child(subtitle)
	best_label = _make_label(18)
	box.add_child(best_label)

	var name_title := _make_label(18, HORIZONTAL_ALIGNMENT_LEFT)
	name_title.text = "Your name"
	box.add_child(name_title)
	name_edit = LineEdit.new()
	name_edit.text = "Survivor"
	name_edit.max_length = 16
	box.add_child(name_edit)

	var host_button := Button.new()
	host_button.text = "Host a game"
	host_button.custom_minimum_size = Vector2(0, 44)
	host_button.pressed.connect(func(): host_pressed.emit(_player_name()))
	box.add_child(host_button)

	var addr_title := _make_label(18, HORIZONTAL_ALIGNMENT_LEFT)
	addr_title.text = "Friend's address (to join their game)"
	box.add_child(addr_title)
	address_edit = LineEdit.new()
	address_edit.text = "127.0.0.1"
	address_edit.placeholder_text = "e.g. 192.168.1.20"
	box.add_child(address_edit)
	var join_button := Button.new()
	join_button.text = "Join game"
	join_button.custom_minimum_size = Vector2(0, 44)
	join_button.pressed.connect(func(): join_pressed.emit(_player_name(), address_edit.text))
	box.add_child(join_button)

	var quit_button := Button.new()
	quit_button.text = "Quit"
	quit_button.pressed.connect(func(): get_tree().quit())
	box.add_child(quit_button)

	status_label = _make_label(18)
	status_label.add_theme_color_override("font_color", Color(1.0, 0.8, 0.4))
	status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(status_label)

	var controls := _make_label(15)
	controls.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	controls.modulate = Color(1, 1, 1, 0.7)
	controls.text = "WASD move · Shift sprint · Space jump · Mouse aim/shoot · R reload\n1-6 or mouse wheel: switch gun · E: Mystery Crate / hold to revive\nTab: scoreboard · Esc: menu"
	box.add_child(controls)


func _build_pause() -> void:
	pause_panel = Control.new()
	_full_rect(pause_panel)
	add_child(pause_panel)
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
	var note := _make_label(15)
	note.text = "(The game keeps going while this is open!)"
	box.add_child(note)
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


func _player_name() -> String:
	var n := name_edit.text.strip_edges()
	return n if n != "" else "Survivor"
