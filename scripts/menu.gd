extends CanvasLayer
## The main menu, with three tabs:
##   Play      - name, game mode (Endless or a Story chapter), host / join
##   Character - change your look, with a turning 3D preview
##   Upgrades  - spend skill points, see gun levels, pick gun colours

signal host_pressed(mode: String, chapter: int)
signal join_pressed(address: String)
signal solo_pressed(mode: String, chapter: int, bots: int)
signal settings_changed

const CharacterModel = preload("res://scripts/character_model.gd")
const Weapons = preload("res://scripts/weapons.gd")
const Story = preload("res://scripts/story.gd")

const ACCENT := Color(0.75, 0.95, 0.4)
const GUN_ORDER := ["pistol", "smg", "shotgun", "rifle", "lmg", "magnum"]

var root: Control
var tabs: TabContainer

# Play tab
var name_edit: LineEdit
var mode_select: OptionButton
var bots_select: OptionButton
var address_edit: LineEdit
var status_label: Label
var level_label: Label
var xp_bar: ProgressBar
var record_label: Label

# Character tab
var preview_holder: Node3D
var preview_model: Node3D
var look_box: VBoxContainer

# Upgrades tab
var upgrades_box: VBoxContainer
var guns_box: VBoxContainer


func _ready() -> void:
	root = Control.new()
	_full_rect(root)
	add_child(root)
	var bg := ColorRect.new()
	bg.color = Color(0.02, 0.03, 0.03, 0.88)
	_full_rect(bg)
	root.add_child(bg)

	var outer := VBoxContainer.new()
	outer.anchor_left = 0.5
	outer.anchor_right = 0.5
	outer.anchor_top = 0.5
	outer.anchor_bottom = 0.5
	outer.offset_left = -470
	outer.offset_right = 470
	outer.offset_top = -340
	outer.offset_bottom = 340
	outer.add_theme_constant_override("separation", 6)
	root.add_child(outer)

	var title := _label("GODOT ZOMBIE GAME", 46)
	title.add_theme_color_override("font_color", ACCENT)
	outer.add_child(title)

	tabs = TabContainer.new()
	tabs.size_flags_vertical = Control.SIZE_EXPAND_FILL
	outer.add_child(tabs)
	_build_play_tab()
	_build_character_tab()
	_build_upgrades_tab()
	_build_settings_tab()
	tabs.tab_changed.connect(func(_i): refresh())

	Profile.changed.connect(refresh)
	refresh()


func _process(delta: float) -> void:
	if preview_holder and visible:
		preview_holder.rotation.y += delta * 0.6


func set_status(text: String) -> void:
	status_label.text = text


## Redraws everything from the saved profile.
func refresh() -> void:
	if not is_inside_tree() or not visible:
		return
	level_label.text = "Level %d   ·   %d skill point%s to spend" % [
		Profile.level, Profile.skill_points, "" if Profile.skill_points == 1 else "s"]
	xp_bar.max_value = Profile.xp_to_next()
	xp_bar.value = Profile.xp
	record_label.text = "Best endless wave: %d   ·   Story chapters done: %d/%d" % [
		Profile.best_wave, Profile.story_done, Story.CHAPTERS.size()]
	_fill_mode_select()
	_rebuild_preview()
	_rebuild_look_options()
	_rebuild_upgrades()


# ================================================================ Play tab

func _build_play_tab() -> void:
	var box := _tab_page("Play")
	level_label = _label("", 20, HORIZONTAL_ALIGNMENT_LEFT)
	box.add_child(level_label)
	xp_bar = _bar(Color(0.4, 0.7, 1.0))
	box.add_child(xp_bar)
	record_label = _label("", 16, HORIZONTAL_ALIGNMENT_LEFT)
	record_label.modulate = Color(1, 1, 1, 0.75)
	box.add_child(record_label)

	box.add_child(_label("Your name", 18, HORIZONTAL_ALIGNMENT_LEFT))
	name_edit = LineEdit.new()
	name_edit.text = Profile.player_name
	name_edit.max_length = 16
	name_edit.text_changed.connect(func(t): Profile.set_player_name(t))
	box.add_child(name_edit)

	box.add_child(_label("Game mode (for solo, or when you host)", 18, HORIZONTAL_ALIGNMENT_LEFT))
	mode_select = OptionButton.new()
	box.add_child(mode_select)
	var start_row := HBoxContainer.new()
	start_row.add_theme_constant_override("separation", 10)
	var solo_button := _button("Play Solo")
	solo_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	solo_button.pressed.connect(_on_solo)
	start_row.add_child(solo_button)
	bots_select = OptionButton.new()
	for n in 4:
		bots_select.add_item("No AI teammates" if n == 0 else "%d AI teammate%s" % [n, "" if n == 1 else "s"], n)
	bots_select.select(1)
	start_row.add_child(bots_select)
	var host_button := _button("Host online game")
	host_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	host_button.pressed.connect(_on_host)
	start_row.add_child(host_button)
	box.add_child(start_row)

	box.add_child(_label("Friend's address (to join their game; they pick the mode)", 18, HORIZONTAL_ALIGNMENT_LEFT))
	address_edit = LineEdit.new()
	address_edit.text = "127.0.0.1"
	address_edit.placeholder_text = "e.g. 192.168.1.20"
	box.add_child(address_edit)
	var join_button := _button("Join game")
	join_button.pressed.connect(func(): join_pressed.emit(address_edit.text))
	box.add_child(join_button)

	status_label = _label("", 17)
	status_label.add_theme_color_override("font_color", Color(1.0, 0.8, 0.4))
	status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(status_label)

	var controls := _label("WASD move · Shift sprint · Space jump · Left click shoot · Right click aim · R reload · 1-6 / wheel switch gun · G grenade · V knife · F flashlight · E buy / hold to revive · Tab scores · Esc menu", 14)
	controls.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	controls.modulate = Color(1, 1, 1, 0.6)
	box.add_child(controls)
	var quit := _button("Quit")
	quit.pressed.connect(func(): get_tree().quit())
	box.add_child(quit)


func _fill_mode_select() -> void:
	var keep := maxi(mode_select.selected, 0)
	mode_select.clear()
	mode_select.add_item("Endless Waves", 0)
	for i in Story.CHAPTERS.size():
		var locked := i > Profile.story_done
		var label := "Story · Chapter %d: %s" % [i + 1, Story.CHAPTERS[i]["title"]]
		if locked:
			label += "   (finish chapter %d first)" % i
		mode_select.add_item(label, i + 1)
		mode_select.set_item_disabled(i + 1, locked)
	if keep < mode_select.item_count and not mode_select.is_item_disabled(keep):
		mode_select.select(keep)
	else:
		mode_select.select(0)


func _on_solo() -> void:
	var choice := mode_select.get_selected_id()
	var bots := bots_select.get_selected_id()
	if choice <= 0:
		solo_pressed.emit("endless", 0, bots)
	else:
		solo_pressed.emit("story", choice - 1, bots)


func _on_host() -> void:
	var choice := mode_select.get_selected_id()
	if choice <= 0:
		host_pressed.emit("endless", 0)
	else:
		host_pressed.emit("story", choice - 1)


# ================================================================ Character tab

func _build_character_tab() -> void:
	var page := HBoxContainer.new()
	page.name = "Character"
	page.add_theme_constant_override("separation", 16)
	tabs.add_child(page)

	# 3D preview in its own little world
	var view_box := SubViewportContainer.new()
	view_box.stretch = true
	view_box.custom_minimum_size = Vector2(320, 460)
	page.add_child(view_box)
	var view := SubViewport.new()
	view.own_world_3d = true
	view.transparent_bg = true
	view_box.add_child(view)
	var cam := Camera3D.new()
	cam.position = Vector3(0, 1.05, 4.6)
	cam.rotation_degrees.x = -6
	cam.fov = 40
	view.add_child(cam)
	var light := DirectionalLight3D.new()
	light.rotation_degrees = Vector3(-35, 25, 0)
	light.light_energy = 1.3
	view.add_child(light)
	var env := Environment.new()
	env.background_mode = Environment.BG_CLEAR_COLOR
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.6, 0.65, 0.75)
	env.ambient_light_energy = 0.6
	var world_env := WorldEnvironment.new()
	world_env.environment = env
	view.add_child(world_env)
	preview_holder = Node3D.new()
	view.add_child(preview_holder)

	var scroll := ScrollContainer.new()
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	page.add_child(scroll)
	look_box = VBoxContainer.new()
	look_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	look_box.add_theme_constant_override("separation", 8)
	scroll.add_child(look_box)


func _rebuild_preview() -> void:
	if preview_model:
		preview_model.queue_free()
	preview_model = CharacterModel.build(Profile.look_for_network())
	preview_holder.add_child(preview_model)


func _rebuild_look_options() -> void:
	for c in look_box.get_children():
		c.queue_free()
	look_box.add_child(_label("Shirt", 18, HORIZONTAL_ALIGNMENT_LEFT))
	look_box.add_child(_swatches(CharacterModel.SHIRT_COLORS, "shirt"))
	look_box.add_child(_label("Pants", 18, HORIZONTAL_ALIGNMENT_LEFT))
	look_box.add_child(_swatches(CharacterModel.PANTS_COLORS, "pants"))
	look_box.add_child(_label("Skin", 18, HORIZONTAL_ALIGNMENT_LEFT))
	look_box.add_child(_swatches(CharacterModel.SKIN_TONES, "skin"))
	look_box.add_child(_label("Hat", 18, HORIZONTAL_ALIGNMENT_LEFT))
	look_box.add_child(_item_picker(CharacterModel.HATS, "hat"))
	look_box.add_child(_label("Face", 18, HORIZONTAL_ALIGNMENT_LEFT))
	look_box.add_child(_item_picker(CharacterModel.FACES, "face"))
	look_box.add_child(_label("Back", 18, HORIZONTAL_ALIGNMENT_LEFT))
	look_box.add_child(_item_picker(CharacterModel.BACKS, "back"))
	var tip := _label("Level up to unlock more gear.", 15, HORIZONTAL_ALIGNMENT_LEFT)
	tip.modulate = Color(1, 1, 1, 0.6)
	look_box.add_child(tip)


func _swatches(colors: Array, part: String) -> HFlowContainer:
	var row := HFlowContainer.new()
	var current := int(Profile.appearance.get(part, 0))
	for i in colors.size():
		var b := Button.new()
		b.custom_minimum_size = Vector2(34, 34)
		var sb := StyleBoxFlat.new()
		sb.bg_color = colors[i]
		sb.set_corner_radius_all(4)
		if i == current:
			sb.set_border_width_all(3)
			sb.border_color = Color.WHITE
		for style in ["normal", "hover", "pressed"]:
			b.add_theme_stylebox_override(style, sb)
		b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
		b.pressed.connect(func(): Profile.set_look(part, i))
		row.add_child(b)
	return row


func _item_picker(items: Array, part: String) -> OptionButton:
	var picker := OptionButton.new()
	var current := str(Profile.appearance.get(part, "none"))
	for i in items.size():
		var item: Dictionary = items[i]
		var locked: bool = item["level"] > Profile.level
		picker.add_item(item["name"] + ("   (Level %d)" % item["level"] if locked else ""), i)
		picker.set_item_disabled(i, locked)
		if item["id"] == current:
			picker.select(i)
	picker.item_selected.connect(func(index): Profile.set_look(part, items[index]["id"]))
	return picker


# ================================================================ Upgrades tab

func _build_upgrades_tab() -> void:
	var page := HBoxContainer.new()
	page.name = "Upgrades"
	page.add_theme_constant_override("separation", 24)
	tabs.add_child(page)
	upgrades_box = VBoxContainer.new()
	upgrades_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	upgrades_box.add_theme_constant_override("separation", 6)
	page.add_child(upgrades_box)
	var scroll := ScrollContainer.new()
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	page.add_child(scroll)
	guns_box = VBoxContainer.new()
	guns_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	guns_box.add_theme_constant_override("separation", 4)
	scroll.add_child(guns_box)


func _rebuild_upgrades() -> void:
	for c in upgrades_box.get_children():
		c.queue_free()
	for c in guns_box.get_children():
		c.queue_free()

	var head := _label("CHARACTER UPGRADES", 22, HORIZONTAL_ALIGNMENT_LEFT)
	head.add_theme_color_override("font_color", ACCENT)
	upgrades_box.add_child(head)
	upgrades_box.add_child(_label("Skill points: %d   (you get 1 every level)" % Profile.skill_points, 17, HORIZONTAL_ALIGNMENT_LEFT))
	for id in Profile.PERK_ORDER:
		var perk: Dictionary = Profile.PERKS[id]
		var row := HBoxContainer.new()
		var text := _label("%s  %d/%d\n%s" % [perk["name"], Profile.perk_rank(id), perk["max"], perk["desc"]], 16, HORIZONTAL_ALIGNMENT_LEFT)
		text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(text)
		var buy := Button.new()
		buy.text = " + "
		buy.custom_minimum_size = Vector2(44, 36)
		buy.disabled = not Profile.can_buy_perk(id)
		buy.pressed.connect(func(): Profile.buy_perk(id))
		row.add_child(buy)
		upgrades_box.add_child(row)
	var reset := Button.new()
	reset.text = "Reset upgrades (get your points back)"
	reset.pressed.connect(func(): Profile.reset_perks())
	upgrades_box.add_child(reset)

	var gun_head := _label("GUN LEVELS", 22, HORIZONTAL_ALIGNMENT_LEFT)
	gun_head.add_theme_color_override("font_color", ACCENT)
	guns_box.add_child(gun_head)
	var gun_tip := _label("Get kills with a gun to level it up: more damage, bigger magazine, faster reload, new colours.", 14, HORIZONTAL_ALIGNMENT_LEFT)
	gun_tip.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	gun_tip.modulate = Color(1, 1, 1, 0.7)
	guns_box.add_child(gun_tip)
	for w in GUN_ORDER:
		var lvl := Profile.gun_level(w)
		guns_box.add_child(_label("%s   Level %d   (+%d%% damage)" % [Weapons.DATA[w]["name"], lvl, int(round((Profile.gun_damage_mult(w) - 1.0) * 100.0))], 16, HORIZONTAL_ALIGNMENT_LEFT))
		var row := HBoxContainer.new()
		var bar := _bar(Color(1.0, 0.7, 0.25))
		bar.max_value = 1.0
		bar.value = Profile.gun_progress(w)
		bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(bar)
		var skins := OptionButton.new()
		var current := int(Profile.gun_skin.get(w, 0))
		for i in Profile.GUN_SKINS.size():
			var skin: Dictionary = Profile.GUN_SKINS[i]
			var locked: bool = skin["level"] > lvl
			skins.add_item(skin["name"] + ("  (Lv %d)" % skin["level"] if locked else ""), i)
			skins.set_item_disabled(i, locked)
		skins.select(current)
		skins.item_selected.connect(func(index): Profile.set_gun_skin(w, index))
		row.add_child(skins)
		guns_box.add_child(row)


# ================================================================ Settings tab

func _build_settings_tab() -> void:
	var box := _tab_page("Settings")
	box.add_child(_slider_row("Music volume", "music", 0.0, 1.0))
	box.add_child(_slider_row("Sound effects volume", "sfx", 0.0, 1.0))
	box.add_child(_slider_row("Mouse sensitivity", "mouse", 0.3, 2.5))
	box.add_child(_slider_row("Field of view", "fov", 60.0, 100.0, false))
	var quality_row := VBoxContainer.new()
	quality_row.add_child(_label("Graphics quality (lower it if the game is slow)", 18, HORIZONTAL_ALIGNMENT_LEFT))
	var quality := OptionButton.new()
	for q in ["Low: no shadows from lamps, lower resolution", "Medium: moon shadows, fog light beams", "High: all soft shadows, reflections, smooth edges", "Ultra: plus light bouncing around the town (needs a strong PC)"]:
		quality.add_item(q)
	quality.select(int(Profile.settings.get("quality", 2.0)))
	quality.item_selected.connect(func(index: int) -> void:
		Profile.set_setting("quality", float(index))
		settings_changed.emit())
	quality_row.add_child(quality)
	box.add_child(quality_row)
	var rain_toggle := CheckButton.new()
	rain_toggle.text = "Rain and thunder"
	rain_toggle.button_pressed = float(Profile.settings.get("rain", 1.0)) > 0.5
	rain_toggle.toggled.connect(func(on: bool) -> void:
		Profile.set_setting("rain", 1.0 if on else 0.0)
		settings_changed.emit())
	box.add_child(rain_toggle)
	var note := _label("Settings save automatically.", 15, HORIZONTAL_ALIGNMENT_LEFT)
	note.modulate = Color(1, 1, 1, 0.6)
	box.add_child(note)


## percent: show the value as a percentage (volume) or as a plain number (degrees).
func _slider_row(title: String, key: String, low: float, high: float, percent: bool = true) -> VBoxContainer:
	var row := VBoxContainer.new()
	var label := _label("", 18, HORIZONTAL_ALIGNMENT_LEFT)
	row.add_child(label)
	var slider := HSlider.new()
	slider.min_value = low
	slider.max_value = high
	slider.step = 0.05 if percent else 1.0
	slider.value = float(Profile.settings.get(key, 1.0))
	slider.custom_minimum_size = Vector2(0, 28)
	var show_value := func(v: float) -> void:
		if percent:
			label.text = "%s:  %d%%" % [title, int(round(v * 100.0))]
		else:
			label.text = "%s:  %d" % [title, int(round(v))]
	show_value.call(slider.value)
	slider.value_changed.connect(func(v: float) -> void:
		show_value.call(v)
		Profile.set_setting(key, v)
		Sound.apply_settings()
		settings_changed.emit())
	row.add_child(slider)
	return row


# ================================================================ helpers

func _tab_page(page_name: String) -> VBoxContainer:
	var box := VBoxContainer.new()
	box.name = page_name
	box.add_theme_constant_override("separation", 8)
	tabs.add_child(box)
	return box


func _label(text: String, font_size: int, align: HorizontalAlignment = HORIZONTAL_ALIGNMENT_CENTER) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", font_size)
	l.horizontal_alignment = align
	return l


func _button(text: String) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(0, 40)
	b.pressed.connect(func(): Sound.play("ui_click", -8.0, 0.0))
	return b


func _bar(color: Color) -> ProgressBar:
	var bar := ProgressBar.new()
	bar.show_percentage = false
	bar.custom_minimum_size = Vector2(0, 14)
	var bg := StyleBoxFlat.new()
	bg.bg_color = Color(0, 0, 0, 0.5)
	var fill := StyleBoxFlat.new()
	fill.bg_color = color
	bar.add_theme_stylebox_override("background", bg)
	bar.add_theme_stylebox_override("fill", fill)
	return bar


func _full_rect(c: Control) -> void:
	c.set_anchors_preset(Control.PRESET_FULL_RECT)
	c.offset_left = 0
	c.offset_top = 0
	c.offset_right = 0
	c.offset_bottom = 0
