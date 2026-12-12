class_name UnitPanel
extends UiPanel
## Filterable unit roster with state colours and fatigue bars.

signal unit_selected(id: int)
signal patrol_requested(id: int)
## Manual order: pull the selected unit off its call and send it home.
signal recall_requested(id: int)
## Manual order: stand the selected unit down to recover, or wake it.
signal rest_requested(id: int)

const FILTERS: Array[Dictionary] = [
	{"id": "all", "label": "All"},
	{"id": "police", "label": "Police"},
	{"id": "fire", "label": "Fire"},
	{"id": "ambulance", "label": "Ambulance"}
]

var _units: Array[Dictionary] = []
var _selected_id := -1
var _service_filter := "all"
var _list: VBoxContainer
var _count_label: Label
var _filter_group: ButtonGroup
var _filter_buttons: Dictionary = {}
var _row_group: ButtonGroup
var _row_buttons: Dictionary = {}
var _patrol_button: Button
var _recall_button: Button
var _rest_button: Button


func _build_ui() -> void:
	custom_minimum_size = Vector2(280.0, 180.0)

	var frame := PanelContainer.new()
	frame.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	frame.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(frame)

	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", UiTheme.SPACE_SM)
	frame.add_child(root)

	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", UiTheme.SPACE_SM)
	root.add_child(header)
	header.add_child(_section_label("Units"))
	header.add_child(_spacer())
	_count_label = _label("0", UiTheme.FONT_SIZE_XS, UiTheme.MUTED)
	header.add_child(_count_label)

	var tabs := HBoxContainer.new()
	tabs.add_theme_constant_override("separation", UiTheme.SPACE_XS)
	root.add_child(tabs)
	_filter_group = ButtonGroup.new()
	_filter_group.allow_unpress = false
	for entry in FILTERS:
		var filter_id := str(entry.get("id", "all"))
		var button := Button.new()
		button.text = str(entry.get("label", filter_id)).to_upper()
		button.toggle_mode = true
		button.button_group = _filter_group
		button.focus_mode = Control.FOCUS_ALL
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.custom_minimum_size = Vector2(MIN_TOUCH_SIZE, MIN_TOUCH_SIZE)
		button.add_theme_font_size_override("font_size", UiTheme.FONT_SIZE_XS)
		button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		button.toggled.connect(_on_filter_toggled.bind(filter_id))
		tabs.add_child(button)
		_filter_buttons[filter_id] = button
	var all_button: Button = _filter_buttons["all"]
	all_button.set_pressed_no_signal(true)

	var actions := HBoxContainer.new()
	root.add_child(actions)
	_patrol_button = Button.new()
	_patrol_button.text = "PATROL"
	_patrol_button.tooltip_text = "Send the selected unit on patrol; it auto-dispatches to nearby calls"
	_patrol_button.disabled = true
	_patrol_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_patrol_button.custom_minimum_size = Vector2(MIN_TOUCH_SIZE, MIN_TOUCH_SIZE)
	_patrol_button.add_theme_font_size_override("font_size", UiTheme.FONT_SIZE_XS)
	_patrol_button.pressed.connect(_on_patrol_pressed)
	actions.add_child(_patrol_button)

	_recall_button = Button.new()
	_recall_button.text = "RECALL"
	_recall_button.tooltip_text = "Pull the selected unit off its call and send it back to the station"
	_recall_button.disabled = true
	_recall_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_recall_button.custom_minimum_size = Vector2(MIN_TOUCH_SIZE, MIN_TOUCH_SIZE)
	_recall_button.add_theme_font_size_override("font_size", UiTheme.FONT_SIZE_XS)
	_recall_button.pressed.connect(_on_recall_pressed)
	actions.add_child(_recall_button)

	_rest_button = Button.new()
	_rest_button.text = "REST"
	_rest_button.tooltip_text = "Stand the selected unit down so its crew recovers"
	_rest_button.disabled = true
	_rest_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_rest_button.custom_minimum_size = Vector2(MIN_TOUCH_SIZE, MIN_TOUCH_SIZE)
	_rest_button.add_theme_font_size_override("font_size", UiTheme.FONT_SIZE_XS)
	_rest_button.pressed.connect(_on_rest_pressed)
	actions.add_child(_rest_button)

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	root.add_child(scroll)

	_list = VBoxContainer.new()
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list.add_theme_constant_override("separation", UiTheme.SPACE_XS)
	scroll.add_child(_list)

	_rebuild()


func set_units(rows: Array[Dictionary]) -> void:
	_units.clear()
	for row in rows:
		_units.append(row.duplicate())
	_rebuild()


## Highlights a unit without emitting `unit_selected`.
func select(id: int) -> void:
	_selected_id = id
	_apply_selection()


func _rebuild() -> void:
	if _list == null:
		return
	_clear_children(_list)
	_row_buttons.clear()
	_row_group = ButtonGroup.new()
	_row_group.allow_unpress = false

	var filtered := UnitPanel.filter_units(_units, _service_filter)
	for row in filtered:
		_list.add_child(_make_row(row))
	if filtered.is_empty():
		var empty := _label("No units match this filter.", UiTheme.FONT_SIZE_SM, UiTheme.MUTED)
		empty.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_list.add_child(empty)
	_count_label.text = "%d/%d ready" % [_ready_count(filtered), filtered.size()]
	_apply_selection()
	_refresh_patrol_button()


func _make_row(row: Dictionary) -> Button:
	var id := int(row.get("id", 0))
	var service := str(row.get("service", ""))
	var state := str(row.get("state", "idle"))
	var fatigue := clampf(float(row.get("fatigue", 0.0)), 0.0, 100.0)

	var button := Button.new()
	button.toggle_mode = true
	button.button_group = _row_group
	button.focus_mode = Control.FOCUS_ALL
	button.clip_contents = true
	button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	button.custom_minimum_size = Vector2(0.0, _row_height())
	button.toggled.connect(_on_row_toggled.bind(id))
	UiTheme.style_list_row(button)
	_row_buttons[id] = button

	var content := _margin(UiTheme.SPACE_MD, UiTheme.SPACE_SM)
	content.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	content.mouse_filter = Control.MOUSE_FILTER_IGNORE
	button.add_child(content)

	var line := HBoxContainer.new()
	line.add_theme_constant_override("separation", UiTheme.SPACE_SM)
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	content.add_child(line)

	var dot := Panel.new()
	dot.add_theme_stylebox_override("panel", UiTheme.box(UiTheme.service_color(service), Color.TRANSPARENT, 0, 5))
	dot.custom_minimum_size = Vector2(10.0, 10.0)
	dot.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	dot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	line.add_child(dot)

	var info := VBoxContainer.new()
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info.add_theme_constant_override("separation", 0)
	info.mouse_filter = Control.MOUSE_FILTER_IGNORE
	line.add_child(info)

	var unit_name := str(row.get("name", row.get("unit_name", "Unit %d" % id)))
	var name_label := _label(unit_name, _name_size(), UiTheme.TEXT)
	name_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	name_label.clip_text = true
	name_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	info.add_child(name_label)

	var meta := HBoxContainer.new()
	meta.add_theme_constant_override("separation", UiTheme.SPACE_SM)
	meta.mouse_filter = Control.MOUSE_FILTER_IGNORE
	info.add_child(meta)
	meta.add_child(_label(_pretty_state(state), _meta_size(), UiTheme.state_color(state)))
	if not is_narrow():
		meta.add_child(_label("CREW %s" % UnitPanel.format_crew(row.get("crew", "-")), _meta_size(), UiTheme.MUTED))

	var right := VBoxContainer.new()
	right.alignment = BoxContainer.ALIGNMENT_CENTER
	right.custom_minimum_size = Vector2(_fatigue_width(), 0.0)
	right.mouse_filter = Control.MOUSE_FILTER_IGNORE
	line.add_child(right)

	var fatigue_color := _fatigue_color(fatigue)
	var fatigue_text := "FATIGUE %d%%" % roundi(fatigue)
	if is_narrow():
		fatigue_text = "FAT %d%%" % roundi(fatigue)
	var fatigue_label := _label(fatigue_text, 11 if is_narrow() else 9, fatigue_color)
	fatigue_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	right.add_child(fatigue_label)

	var bar := ProgressBar.new()
	bar.max_value = 100.0
	bar.value = fatigue
	bar.show_percentage = false
	bar.custom_minimum_size = Vector2(_fatigue_width(), 5.0)
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bar.add_theme_stylebox_override("fill", UiTheme.box(fatigue_color, Color.TRANSPARENT, 0, 2))
	right.add_child(bar)

	return button


func _apply_selection() -> void:
	for key in _row_buttons:
		var button: Button = _row_buttons[key]
		button.set_pressed_no_signal(int(key) == _selected_id)


func _on_row_toggled(pressed: bool, id: int) -> void:
	if not pressed:
		return
	_selected_id = id
	_refresh_patrol_button()
	unit_selected.emit(id)


func _refresh_patrol_button() -> void:
	if _patrol_button == null:
		return
	var row := _row_for(_selected_id)
	if row.is_empty():
		_patrol_button.disabled = true
		_patrol_button.text = "PATROL"
		if _recall_button != null:
			_recall_button.disabled = true
		if _rest_button != null:
			_rest_button.disabled = true
			_rest_button.text = "REST"
		return
	_patrol_button.disabled = false
	_patrol_button.text = "CANCEL PATROL" if str(row.get("state", "")) == "patrolling" else "PATROL"
	var state := str(row.get("state", ""))
	if _recall_button != null:
		_recall_button.disabled = state != "en_route" and state != "on_scene"
	if _rest_button != null:
		_rest_button.text = "WAKE" if state == "resting" else "REST"
		_rest_button.disabled = not (state == "idle" or state == "resting")


## Units that can take a new order right now (moving home still counts).
func _ready_count(rows: Array[Dictionary]) -> int:
	var count := 0
	for row in rows:
		var state := str(row.get("state", ""))
		if state == "idle" or state == "returning" or state == "patrolling":
			count += 1
	return count


func _row_for(id: int) -> Dictionary:
	for row in _units:
		if int(row.get("id", -1)) == id:
			return row
	return {}


func _on_patrol_pressed() -> void:
	if _selected_id >= 0:
		patrol_requested.emit(_selected_id)


func _on_recall_pressed() -> void:
	if _selected_id >= 0:
		recall_requested.emit(_selected_id)


func _on_rest_pressed() -> void:
	if _selected_id >= 0:
		rest_requested.emit(_selected_id)


func _on_filter_toggled(pressed: bool, filter_id: String) -> void:
	if not pressed:
		return
	_service_filter = filter_id
	_rebuild()


func _on_layout_mode_changed(mode: String) -> void:
	var font_size := 11 if mode == "narrow" else UiTheme.FONT_SIZE_XS
	for entry in FILTERS:
		var filter_id := str(entry.get("id", "all"))
		var button: Button = _filter_buttons.get(filter_id)
		if button == null:
			continue
		button.add_theme_font_size_override("font_size", font_size)
	_rebuild()


func _row_height() -> float:
	return 56.0


func _name_size() -> int:
	if is_narrow():
		return 14
	return UiTheme.FONT_SIZE_MD - 1


func _meta_size() -> int:
	if is_narrow():
		return 11
	return UiTheme.FONT_SIZE_XS + 1


func _fatigue_width() -> float:
	if is_narrow():
		return 44.0
	return 64.0


func _fatigue_color(fatigue: float) -> Color:
	if fatigue >= 70.0:
		return UiTheme.DANGER
	if fatigue >= 40.0:
		return UiTheme.WARNING
	return UiTheme.AMBULANCE


func _pretty_state(state: String) -> String:
	return state.replace("_", " ").to_upper()


## Returns every unit when `service` is empty or "all", otherwise a case-insensitive match.
static func filter_units(rows: Array[Dictionary], service: String = "all") -> Array[Dictionary]:
	var filtered: Array[Dictionary] = []
	var wanted := service.strip_edges().to_lower()
	for row in rows:
		if wanted.is_empty() or wanted == "all" or str(row.get("service", "")).strip_edges().to_lower() == wanted:
			filtered.append(row)
	return filtered


static func format_crew(value: Variant) -> String:
	var type := typeof(value)
	if type == TYPE_NIL:
		return "-"
	if type == TYPE_INT or type == TYPE_FLOAT:
		return str(int(value))
	var text := str(value).strip_edges()
	return text if not text.is_empty() else "-"
