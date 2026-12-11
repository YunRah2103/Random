class_name MainMenu
extends UiPanel
## Start menu: choose a game mode, difficulty and city, then start the shift.
##
## Built entirely in code like the other UI widgets. The lead adds it to the
## scene tree (optionally calling `set_city_name`) and boots the simulation
## when `start_requested` fires.

signal start_requested(mode: String, difficulty: String)

const GAME_TITLE := "SIGNAL 112"
const SUBTITLE := "Emergency dispatch simulator"
const DEFAULT_CITY := "Berlin - Mitte"

const CARD_WIDTH := 560.0
const CARD_WIDTH_MEDIUM := 480.0
const CARD_WIDTH_NARROW_MAX := 420.0
const CARD_WIDTH_NARROW_MIN := 280.0
const CARD_PADDING_H := 32
const CARD_PADDING_V := 28
const TITLE_FONT_SIZE := 42
const TITLE_FONT_SIZE_NARROW := 30
const START_BUTTON_HEIGHT := 48.0

var _mode: String = GameModes.CAREER
var _difficulty_id: String = Difficulty.NORMAL
var _city_name: String = DEFAULT_CITY
var _cities: Array[Dictionary] = []
var _pending_city_id := ""

var _card: PanelContainer
var _title_label: Label
var _subtitle_label: Label
var _mode_buttons: Dictionary = {}
var _mode_hint: Label
var _sandbox_hint: Label
var _difficulty_option: OptionButton
var _city_label: Label
var _city_option: OptionButton
var _how_to_label: Label
var _start_button: Button


func _build_ui() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var backdrop := _MenuBackdrop.new()
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	backdrop.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(backdrop)

	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(center)

	_card = PanelContainer.new()
	_card.custom_minimum_size = Vector2(CARD_WIDTH, 0.0)
	_card.mouse_filter = Control.MOUSE_FILTER_STOP
	center.add_child(_card)

	var content := VBoxContainer.new()
	content.add_theme_constant_override("separation", UiTheme.SPACE_MD)
	_card.add_child(content)

	_build_header(content)
	_build_mode_section(content)
	_build_difficulty_row(content)
	_build_city_row(content)
	_build_footer(content)

	_apply_mode()
	_apply_difficulty()
	_apply_city()
	_apply_cities()


func _build_header(parent: VBoxContainer) -> void:
	var brand := HBoxContainer.new()
	brand.alignment = BoxContainer.ALIGNMENT_CENTER
	brand.add_theme_constant_override("separation", UiTheme.SPACE_SM)
	parent.add_child(brand)

	var accent := ColorRect.new()
	accent.color = UiTheme.DANGER
	accent.custom_minimum_size = Vector2(5.0, 0.0)
	accent.mouse_filter = Control.MOUSE_FILTER_IGNORE
	brand.add_child(accent)

	_title_label = _label(GAME_TITLE, TITLE_FONT_SIZE, UiTheme.TEXT)
	brand.add_child(_title_label)

	_subtitle_label = _label(SUBTITLE, UiTheme.FONT_SIZE_SM, UiTheme.MUTED)
	_subtitle_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	parent.add_child(_subtitle_label)

	parent.add_child(_service_legend())
	parent.add_child(_rule())


## Small POLICE / FIRE / MEDICAL legend that gives the title a game identity.
func _service_legend() -> HBoxContainer:
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", UiTheme.SPACE_LG)
	for service in ["police", "fire", "ambulance"]:
		var chip := HBoxContainer.new()
		chip.add_theme_constant_override("separation", UiTheme.SPACE_SM)
		var dot := ColorRect.new()
		dot.color = UiTheme.service_color(service)
		dot.custom_minimum_size = Vector2(8.0, 8.0)
		dot.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		dot.mouse_filter = Control.MOUSE_FILTER_IGNORE
		chip.add_child(dot)
		var label := _label(
			UiTheme.service_short_name(service).replace("POL", "POLICE").replace("MED", "MEDICAL"),
			UiTheme.FONT_SIZE_XS,
			UiTheme.MUTED
		)
		chip.add_child(label)
		row.add_child(chip)
	return row


func _build_mode_section(parent: VBoxContainer) -> void:
	parent.add_child(_section_label("Game mode"))

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", UiTheme.SPACE_SM)
	parent.add_child(row)

	var group := ButtonGroup.new()
	group.allow_unpress = false
	var modes: Array[String] = [GameModes.CAREER, GameModes.SANDBOX]
	for mode_id in modes:
		var button := Button.new()
		button.text = _mode_display_name(mode_id)
		button.tooltip_text = _mode_tooltip(mode_id)
		button.toggle_mode = true
		button.button_group = group
		button.focus_mode = Control.FOCUS_ALL
		button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		button.custom_minimum_size = Vector2(0.0, MIN_TOUCH_SIZE)
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.add_theme_font_size_override("font_size", UiTheme.FONT_SIZE_MD)
		button.add_theme_color_override("font_pressed_color", UiTheme.POLICE)
		button.pressed.connect(select_mode.bind(mode_id))
		row.add_child(button)
		_mode_buttons[mode_id] = button

	_mode_hint = _label("", UiTheme.FONT_SIZE_SM, UiTheme.MUTED)
	_mode_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	parent.add_child(_mode_hint)

	_sandbox_hint = _label(
		"Free play: the spawn rate and other sandbox options can be adjusted later.",
		UiTheme.FONT_SIZE_XS,
		UiTheme.AMBULANCE
	)
	_sandbox_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	parent.add_child(_sandbox_hint)


func _build_difficulty_row(parent: VBoxContainer) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", UiTheme.SPACE_MD)
	parent.add_child(row)

	var caption := _section_label("Difficulty")
	caption.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(caption)
	row.add_child(_spacer())

	_difficulty_option = OptionButton.new()
	_difficulty_option.custom_minimum_size = Vector2(180.0, MIN_TOUCH_SIZE)
	_difficulty_option.focus_mode = Control.FOCUS_ALL
	_difficulty_option.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_difficulty_option.fit_to_longest_item = true
	_difficulty_option.item_selected.connect(_on_difficulty_selected)
	for preset_id in Difficulty.preset_ids():
		var preset := Difficulty.preset(preset_id)
		var index := _difficulty_option.item_count
		_difficulty_option.add_item(preset.display_name)
		_difficulty_option.set_item_metadata(index, preset_id)
		_difficulty_option.set_item_tooltip(index, _difficulty_tooltip(preset))
	row.add_child(_difficulty_option)
	_style_difficulty_option()


func _build_city_row(parent: VBoxContainer) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", UiTheme.SPACE_MD)
	parent.add_child(row)

	var caption := _section_label("City")
	caption.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(caption)

	_city_label = _label(_city_text(), UiTheme.FONT_SIZE_MD, UiTheme.TEXT)
	_city_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_city_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_city_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_city_label.clip_text = true
	row.add_child(_city_label)

	_city_option = OptionButton.new()
	_city_option.custom_minimum_size = Vector2(180.0, MIN_TOUCH_SIZE)
	_city_option.focus_mode = Control.FOCUS_ALL
	_city_option.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_city_option.fit_to_longest_item = true
	_city_option.item_selected.connect(_on_city_selected)
	row.add_child(_city_option)


func _build_footer(parent: VBoxContainer) -> void:
	parent.add_child(_rule())

	_how_to_label = _label(
		"Answer calls, dispatch police, fire and medical units, and keep the city safe.",
		UiTheme.FONT_SIZE_SM,
		UiTheme.MUTED
	)
	_how_to_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	parent.add_child(_how_to_label)

	_start_button = Button.new()
	_start_button.text = "START SHIFT"
	_start_button.tooltip_text = "Begin the shift with the selected mode and difficulty"
	_start_button.custom_minimum_size = Vector2(0.0, START_BUTTON_HEIGHT)
	_start_button.focus_mode = Control.FOCUS_ALL
	_start_button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_start_button.add_theme_font_size_override("font_size", UiTheme.FONT_SIZE_LG)
	_start_button.pressed.connect(_on_start_pressed)
	UiTheme.style_primary_button(_start_button)
	parent.add_child(_start_button)


func _style_difficulty_option() -> void:
	_difficulty_option.add_theme_stylebox_override(
		"normal", UiTheme.padded(UiTheme.box(UiTheme.BACKGROUND, UiTheme.BORDER, 1), UiTheme.SPACE_MD, UiTheme.SPACE_SM)
	)
	_difficulty_option.add_theme_stylebox_override(
		"hover", UiTheme.padded(UiTheme.box(UiTheme.PANEL_HOVER, UiTheme.BORDER_STRONG, 1), UiTheme.SPACE_MD, UiTheme.SPACE_SM)
	)
	_difficulty_option.add_theme_stylebox_override(
		"pressed", UiTheme.padded(UiTheme.box(UiTheme.BACKGROUND, UiTheme.POLICE, 1), UiTheme.SPACE_MD, UiTheme.SPACE_SM)
	)
	_difficulty_option.add_theme_stylebox_override(
		"focus", UiTheme.padded(UiTheme.box(Color.TRANSPARENT, UiTheme.POLICE, 1), UiTheme.SPACE_MD, UiTheme.SPACE_SM)
	)
	_difficulty_option.add_theme_color_override("font_color", UiTheme.TEXT)
	_difficulty_option.add_theme_color_override("font_hover_color", UiTheme.TEXT)
	_difficulty_option.add_theme_color_override("font_pressed_color", UiTheme.TEXT)
	_difficulty_option.add_theme_color_override("font_focus_color", UiTheme.TEXT)
	_difficulty_option.add_theme_font_size_override("font_size", UiTheme.FONT_SIZE_MD)

	var popup := _difficulty_option.get_popup()
	var popup_theme := Theme.new()
	popup_theme.set_stylebox(
		"panel",
		"PopupMenu",
		UiTheme.padded(UiTheme.box(UiTheme.PANEL_ALT, UiTheme.BORDER, 1), UiTheme.SPACE_SM, UiTheme.SPACE_SM)
	)
	popup_theme.set_stylebox("hover", "PopupMenu", UiTheme.box(UiTheme.PANEL_HOVER, Color.TRANSPARENT, 0, 3))
	popup_theme.set_color("font_color", "PopupMenu", UiTheme.TEXT)
	popup_theme.set_color("font_hover_color", "PopupMenu", UiTheme.TEXT)
	popup_theme.set_color("font_disabled_color", "PopupMenu", UiTheme.MUTED)
	popup_theme.set_font_size("font_size", "PopupMenu", UiTheme.FONT_SIZE_SM)
	popup.theme = popup_theme


## Updates the city shown on the menu (also safe before the widget enters the tree).
func set_city_name(city_name: String) -> void:
	_city_name = city_name.strip_edges()
	_apply_city()


## Fills the city selector. Rows are `{id, display_name, enabled, reason}`; the
## list is cached so this is safe before the widget enters the tree.
func set_cities(rows: Array[Dictionary]) -> void:
	_cities.clear()
	for row in rows:
		_cities.append(row.duplicate(true))
	_apply_cities()


## Id of the selected city; before `_ready` this is the cached selection or the
## first registered city.
func selected_city_id() -> String:
	if _city_option != null and _city_option.item_count > 0:
		var index := _city_option.selected
		if index < 0:
			index = 0
		return str(_city_option.get_item_metadata(index))
	if not _pending_city_id.is_empty():
		return _pending_city_id
	if not _cities.is_empty():
		return str(_cities[0].get("id", ""))
	return ""


## Selects a city by id. Unknown or locked ids are ignored; safe before `_ready`.
func select_city(id: String) -> void:
	var wanted := id.strip_edges()
	if wanted.is_empty():
		return
	if _cities.is_empty() and (_city_option == null or _city_option.item_count == 0):
		_pending_city_id = wanted
		return
	var known := false
	var enabled := false
	for row in _cities:
		if str(row.get("id", "")) == wanted:
			known = true
			enabled = bool(row.get("enabled", true))
			break
	if _city_option != null:
		for index in _city_option.item_count:
			if str(_city_option.get_item_metadata(index)) != wanted:
				continue
			known = true
			enabled = not _city_option.is_item_disabled(index)
			break
	if not known or not enabled:
		return
	_pending_city_id = wanted
	if _city_option == null:
		return
	for index in _city_option.item_count:
		if str(_city_option.get_item_metadata(index)) == wanted:
			_city_option.select(index)
			set_city_name(_city_option.get_item_text(index))
			return


func selected_mode() -> String:
	return _mode


func selected_difficulty() -> String:
	return _difficulty_id


## Switches between `GameModes.CAREER` and `GameModes.SANDBOX`; unknown ids are ignored.
func select_mode(mode: String) -> void:
	var normalised := mode.strip_edges().to_lower()
	if normalised != GameModes.CAREER and normalised != GameModes.SANDBOX:
		return
	_mode = normalised
	_apply_mode()


## Selects a `Difficulty` preset by id; unknown ids are ignored.
func select_difficulty(id: String) -> void:
	var normalised := id.strip_edges().to_lower()
	if not Difficulty.preset_ids().has(normalised):
		return
	_difficulty_id = normalised
	_apply_difficulty()


func _apply_mode() -> void:
	for key in _mode_buttons:
		var button: Button = _mode_buttons[key]
		button.set_pressed_no_signal(str(key) == _mode)
	if _mode_hint != null:
		if _mode == GameModes.SANDBOX:
			_mode_hint.text = "Free play: no shift goals, tune the sandbox to your liking."
		else:
			_mode_hint.text = "Build your career shift by shift and meet the daily goals."
	if _sandbox_hint != null:
		_sandbox_hint.visible = _mode == GameModes.SANDBOX


func _apply_difficulty() -> void:
	if _difficulty_option == null:
		return
	for index in _difficulty_option.item_count:
		if str(_difficulty_option.get_item_metadata(index)) == _difficulty_id:
			_difficulty_option.select(index)
			return


func _apply_city() -> void:
	if _city_label == null:
		return
	_city_label.text = _city_text()
	_city_label.tooltip_text = _city_text()


func _apply_cities() -> void:
	if _city_option == null:
		return
	_city_option.clear()
	for row in _cities:
		var id := str(row.get("id", ""))
		var enabled := bool(row.get("enabled", true))
		var index := _city_option.item_count
		_city_option.add_item(str(row.get("display_name", id)))
		_city_option.set_item_metadata(index, id)
		_city_option.set_item_disabled(index, not enabled)
		var reason := str(row.get("reason", "")).strip_edges()
		if not enabled and not reason.is_empty():
			_city_option.set_item_tooltip(index, reason)
	if _city_option.item_count > 0 and _city_option.selected < 0:
		_city_option.select(0)
	if not _pending_city_id.is_empty():
		var wanted := _pending_city_id
		_pending_city_id = ""
		select_city(wanted)


func _on_difficulty_selected(index: int) -> void:
	var id := str(_difficulty_option.get_item_metadata(index))
	if id.is_empty():
		return
	_difficulty_id = id


func _on_city_selected(index: int) -> void:
	if _city_option == null or index < 0 or index >= _city_option.item_count:
		return
	_pending_city_id = str(_city_option.get_item_metadata(index))
	set_city_name(_city_option.get_item_text(index))


func _on_start_pressed() -> void:
	start_requested.emit(selected_mode(), selected_difficulty())


func _on_layout_mode_changed(mode: String) -> void:
	if _card == null:
		return
	var narrow := mode == "narrow"
	var padding_h := CARD_PADDING_H
	var padding_v := CARD_PADDING_V
	var card_width := CARD_WIDTH
	if mode == "medium":
		card_width = CARD_WIDTH_MEDIUM
		padding_h = 24
	elif narrow:
		var available := size.x - 24.0
		var target := available if available > 0.0 else CARD_WIDTH_NARROW_MAX
		card_width = clampf(target, CARD_WIDTH_NARROW_MIN, CARD_WIDTH_NARROW_MAX)
		padding_h = 16
		padding_v = 16
	_card.custom_minimum_size.x = card_width
	_card.add_theme_stylebox_override(
		"panel",
		UiTheme.padded(UiTheme.box(UiTheme.PANEL, UiTheme.BORDER, 1, 8), padding_h, padding_v)
	)
	_title_label.add_theme_font_size_override(
		"font_size", TITLE_FONT_SIZE_NARROW if narrow else TITLE_FONT_SIZE
	)
	_subtitle_label.add_theme_font_size_override(
		"font_size", UiTheme.FONT_SIZE_XS if narrow else UiTheme.FONT_SIZE_SM
	)
	_how_to_label.add_theme_font_size_override(
		"font_size", UiTheme.FONT_SIZE_XS if narrow else UiTheme.FONT_SIZE_SM
	)
	for key in _mode_buttons:
		var mode_button: Button = _mode_buttons[key]
		mode_button.custom_minimum_size.y = MIN_TOUCH_SIZE
		mode_button.add_theme_font_size_override(
			"font_size", UiTheme.FONT_SIZE_SM if narrow else UiTheme.FONT_SIZE_MD
		)
	_difficulty_option.custom_minimum_size = Vector2(
		160.0 if narrow else 180.0, MIN_TOUCH_SIZE
	)
	_start_button.custom_minimum_size.y = MIN_TOUCH_SIZE if narrow else START_BUTTON_HEIGHT
	_start_button.add_theme_font_size_override(
		"font_size", UiTheme.FONT_SIZE_MD if narrow else UiTheme.FONT_SIZE_LG
	)


func _mode_display_name(mode_id: String) -> String:
	return "Sandbox" if mode_id == GameModes.SANDBOX else "Career"


func _mode_tooltip(mode_id: String) -> String:
	if mode_id == GameModes.SANDBOX:
		return "Free play with a configurable spawn rate and no shift goals"
	return "Progress through shifts, goals and ranks"


func _difficulty_tooltip(preset: Difficulty) -> String:
	return "%s - incidents x%.2f, income x%.2f, budget $%d" % [
		preset.display_name,
		preset.spawn_multiplier,
		preset.income_multiplier,
		roundi(preset.starting_money),
	]


func _city_text() -> String:
	return _city_name if not _city_name.is_empty() else "No city selected"


func _rule() -> ColorRect:
	var line := ColorRect.new()
	line.color = UiTheme.BORDER
	line.custom_minimum_size = Vector2(0.0, 1.0)
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return line


## Ambient dispatch-map backdrop: a dark street grid with a river, radar sweep
## and pulsing incident pips. Drawn procedurally so it scales to any window.
class _MenuBackdrop extends Control:
	const REDRAW_INTERVAL := 0.08

	var _sweep := 0.0
	var _pulse := 0.0
	var _accum := REDRAW_INTERVAL


	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		set_process(true)


	func _process(delta: float) -> void:
		_accum += delta
		if _accum < REDRAW_INTERVAL:
			return
		var step := _accum
		_accum = 0.0
		_sweep = fmod(_sweep + step * 0.6, TAU)
		_pulse = fmod(_pulse + step * 1.4, TAU)
		queue_redraw()


	func _draw() -> void:
		var w := size.x
		var h := size.y
		if w < 8.0 or h < 8.0:
			return
		draw_rect(Rect2(Vector2.ZERO, size), UiTheme.BACKGROUND)
		var margin := minf(w, h) * 0.06
		var cols := 7
		var rows := maxi(5, roundi(cols * h / w))
		var cell := Vector2((w - margin * 2.0) / float(cols), (h - margin * 2.0) / float(rows))
		for cx in cols:
			for cy in rows:
				var variant := (cx * 13 + cy * 7 + cx * cy) % 17
				var rect := Rect2(
					Vector2(margin + cx * cell.x, margin + cy * cell.y) + Vector2(3.0, 3.0),
					cell - Vector2(6.0, 6.0)
				)
				var fill := UiTheme.with_alpha(UiTheme.PANEL, 0.5)
				if variant == 3:
					fill = UiTheme.with_alpha(UiTheme.AMBULANCE, 0.05)
				elif variant == 9:
					fill = UiTheme.with_alpha(UiTheme.POLICE, 0.06)
				draw_rect(rect, fill)
		for cx in cols + 1:
			var x := margin + cx * cell.x
			draw_line(
				Vector2(x, margin * 0.3),
				Vector2(x, h - margin * 0.3),
				UiTheme.with_alpha(UiTheme.BORDER, 0.7),
				2.0 if cx % 3 == 0 else 1.0
			)
		for cy in rows + 1:
			var y := margin + cy * cell.y
			draw_line(
				Vector2(margin * 0.3, y),
				Vector2(w - margin * 0.3, y),
				UiTheme.with_alpha(UiTheme.BORDER, 0.7),
				2.0 if cy % 4 == 0 else 1.0
			)
		draw_line(
			Vector2(-20.0, h * 0.9),
			Vector2(w + 20.0, h * 0.18),
			UiTheme.with_alpha(UiTheme.BORDER_STRONG, 0.55),
			3.0
		)
		var river := PackedVector2Array([
			Vector2(-30.0, h * 0.72),
			Vector2(w * 0.2, h * 0.66),
			Vector2(w * 0.38, h * 0.73),
			Vector2(w * 0.58, h * 0.58),
			Vector2(w * 0.78, h * 0.62),
			Vector2(w + 30.0, h * 0.5),
		])
		draw_polyline(river, UiTheme.with_alpha(UiTheme.POLICE, 0.07), maxf(10.0, minf(w, h) * 0.03), true)
		draw_polyline(river, UiTheme.with_alpha(UiTheme.POLICE, 0.14), 1.5, true)
		var centre := Vector2(w * 0.74, h * 0.3)
		var radius := minf(w, h) * 0.28
		for ring in 3:
			draw_arc(
				centre,
				radius * (0.45 + 0.27 * ring),
				0.0,
				TAU,
				48,
				UiTheme.with_alpha(UiTheme.POLICE, 0.06),
				1.0
			)
		draw_line(centre, centre + Vector2(radius, 0.0).rotated(_sweep), UiTheme.with_alpha(UiTheme.POLICE, 0.12), 1.0)
		draw_arc(centre, radius, _sweep - 0.5, _sweep, 16, UiTheme.with_alpha(UiTheme.POLICE, 0.16), 2.0)
		var pips := [
			[Vector2(0.16, 0.3), UiTheme.FIRE, 0.0],
			[Vector2(0.84, 0.66), UiTheme.POLICE, 1.8],
			[Vector2(0.28, 0.8), UiTheme.AMBULANCE, 3.4],
		]
		for pip in pips:
			var point: Vector2 = pip[0] * Vector2(w, h)
			var color: Color = pip[1]
			var phase := fmod(_pulse + float(pip[2]), TAU)
			draw_circle(point, 3.0, UiTheme.with_alpha(color, 0.55))
			draw_arc(
				point,
				5.0 + phase * 3.0,
				0.0,
				TAU,
				24,
				UiTheme.with_alpha(color, maxf(0.0, 0.3 - phase * 0.04)),
				1.2
			)
