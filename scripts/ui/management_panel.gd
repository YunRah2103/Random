class_name ManagementPanel
extends UiPanel
## Headquarters / management screen: recruit staff, buy equipment, book
## training and hire specialists.
##
## Full-screen modal built entirely in code. The lead fills the four tabs
## through the `set_*` methods (rows are plain dictionaries), listens to
## `purchase_requested` to spend money and `close_requested` to hide the panel.

signal purchase_requested(category: String, id: String)
signal close_requested

const TAB_RECRUIT := "recruit"
const TAB_EQUIPMENT := "equipment"
const TAB_TRAINING := "training"
const TAB_SPECIALISTS := "specialists"

const TABS: Array[Dictionary] = [
	{"id": TAB_RECRUIT, "title": "Recruit", "empty": "No candidates available", "action": "HIRE"},
	{"id": TAB_EQUIPMENT, "title": "Equipment", "empty": "No equipment available", "action": "BUY"},
	{"id": TAB_TRAINING, "title": "Training", "empty": "No training available", "action": "TRAIN"},
	{"id": TAB_SPECIALISTS, "title": "Specialists", "empty": "No specialists available", "action": "HIRE"},
]

const ROW_ACTION_HEIGHT := 32.0
const ROW_ACTION_WIDTH := 84.0

var _money := 0
var _context := ""
var _pending_tab := TAB_RECRUIT
var _rows: Dictionary = {}

var _outer_margin: MarginContainer
var _title_label: Label
var _context_label: Label
var _money_label: Label
var _close_button: Button
var _tabs: TabContainer
var _rows_boxes: Dictionary = {}
var _empty_labels: Dictionary = {}
var _tab_index_by_id: Dictionary = {}
var _tab_id_by_index: Dictionary = {}


func _ready() -> void:
	set_process_unhandled_input(true)
	super()


func _build_ui() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var overlay := ColorRect.new()
	overlay.color = UiTheme.with_alpha(UiTheme.BACKGROUND, 0.92)
	overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(overlay)

	_outer_margin = _margin(UiTheme.SPACE_LG, UiTheme.SPACE_LG)
	_outer_margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_outer_margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_outer_margin)

	var frame := PanelContainer.new()
	frame.mouse_filter = Control.MOUSE_FILTER_STOP
	frame.add_theme_stylebox_override(
		"panel",
		UiTheme.padded(
			UiTheme.box(UiTheme.PANEL, UiTheme.BORDER_STRONG, 1, 8), UiTheme.SPACE_LG, UiTheme.SPACE_MD
		)
	)
	_outer_margin.add_child(frame)

	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", UiTheme.SPACE_MD)
	frame.add_child(root)

	root.add_child(_build_header())
	root.add_child(_rule())

	_tabs = TabContainer.new()
	_tabs.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_tabs.clip_tabs = false
	root.add_child(_tabs)
	_build_tabs()

	refresh()


func _build_header() -> HBoxContainer:
	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", UiTheme.SPACE_MD)

	var title_block := VBoxContainer.new()
	title_block.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title_block.add_theme_constant_override("separation", 0)
	header.add_child(title_block)

	_title_label = _label("HEADQUARTERS", UiTheme.FONT_SIZE_XL, UiTheme.TEXT)
	title_block.add_child(_title_label)

	_context_label = _label("", UiTheme.FONT_SIZE_SM, UiTheme.MUTED)
	_context_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_context_label.clip_text = true
	title_block.add_child(_context_label)

	var money_block := VBoxContainer.new()
	money_block.add_theme_constant_override("separation", 0)
	header.add_child(money_block)
	money_block.add_child(_section_label("Budget"))
	_money_label = _label(Hud.format_money(0), UiTheme.FONT_SIZE_LG, UiTheme.AMBULANCE)
	_money_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	money_block.add_child(_money_label)

	_close_button = Button.new()
	_close_button.text = "CLOSE"
	_close_button.tooltip_text = "Close headquarters"
	_close_button.focus_mode = Control.FOCUS_ALL
	_close_button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_close_button.custom_minimum_size = Vector2(72.0, 32.0)
	_close_button.add_theme_font_size_override("font_size", UiTheme.FONT_SIZE_SM)
	_close_button.pressed.connect(_on_close_pressed)
	header.add_child(_close_button)

	return header


func _build_tabs() -> void:
	for index in TABS.size():
		var entry: Dictionary = TABS[index]
		var tab_id := str(entry["id"])

		var page := Control.new()
		page.name = str(entry["title"])
		_tabs.add_child(page)
		_tabs.set_tab_title(index, str(entry["title"]))
		_tab_index_by_id[tab_id] = index
		_tab_id_by_index[index] = tab_id

		var scroll := ScrollContainer.new()
		scroll.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
		page.add_child(scroll)

		var margin := _margin(UiTheme.SPACE_SM, UiTheme.SPACE_SM)
		margin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		scroll.add_child(margin)

		var rows_box := VBoxContainer.new()
		rows_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		rows_box.add_theme_constant_override("separation", UiTheme.SPACE_SM)
		margin.add_child(rows_box)
		_rows_boxes[tab_id] = rows_box

		var center := CenterContainer.new()
		center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		center.mouse_filter = Control.MOUSE_FILTER_IGNORE
		page.add_child(center)

		var empty := _label(str(entry["empty"]), UiTheme.FONT_SIZE_SM, UiTheme.MUTED)
		empty.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		center.add_child(empty)
		_empty_labels[tab_id] = empty

	if _tab_index_by_id.has(_pending_tab):
		_tabs.current_tab = int(_tab_index_by_id[_pending_tab])


# --- Public API -------------------------------------------------------------


func set_money(value: int) -> void:
	_money = value
	_update_header()
	if _tabs != null:
		for entry in TABS:
			_rebuild_tab(str(entry["id"]))


func set_context(text: String) -> void:
	_context = text.strip_edges()
	_update_header()


func set_candidates(rows: Array[Dictionary]) -> void:
	_set_rows(TAB_RECRUIT, rows)


func set_equipment(rows: Array[Dictionary]) -> void:
	_set_rows(TAB_EQUIPMENT, rows)


func set_training(rows: Array[Dictionary]) -> void:
	_set_rows(TAB_TRAINING, rows)


func set_specialists(rows: Array[Dictionary]) -> void:
	_set_rows(TAB_SPECIALISTS, rows)


## Selects a tab by id or title ("equipment", "Training", ...), case-insensitive.
func open_tab(tab_name: String) -> void:
	var index := _find_tab_index(tab_name)
	if index < 0:
		return
	_pending_tab = str(TABS[index]["id"])
	if _tabs != null:
		_tabs.current_tab = index


func selected_tab() -> String:
	if _tabs == null:
		return _pending_tab
	return str(_tab_id_by_index.get(_tabs.current_tab, TAB_RECRUIT))


## Re-renders the header and every tab from the cached state.
func refresh() -> void:
	if _tabs == null:
		return
	_update_header()
	for entry in TABS:
		_rebuild_tab(str(entry["id"]))


# --- Internals --------------------------------------------------------------


func _set_rows(tab_id: String, rows: Array[Dictionary]) -> void:
	var stored: Array[Dictionary] = []
	for row in rows:
		stored.append(row.duplicate())
	_rows[tab_id] = stored
	if _rows_boxes.has(tab_id):
		_rebuild_tab(tab_id)


func _rebuild_tab(tab_id: String) -> void:
	var box: VBoxContainer = _rows_boxes.get(tab_id)
	if box == null:
		return
	_clear_children(box)
	var rows: Array = []
	var stored: Variant = _rows.get(tab_id)
	if stored is Array:
		rows = stored
	for row in rows:
		if row is Dictionary:
			var row_data: Dictionary = row
			box.add_child(_make_row(tab_id, row_data))
	var empty: Label = _empty_labels.get(tab_id)
	if empty != null:
		empty.visible = rows.is_empty()


func _make_row(tab_id: String, row: Dictionary) -> PanelContainer:
	var id := str(row.get("id", ""))
	var enabled := bool(row.get("enabled", true))
	var reason := str(row.get("reason", "")).strip_edges()
	var cost := int(row.get("cost", 0))

	var panel := PanelContainer.new()
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_theme_stylebox_override(
		"panel",
		UiTheme.padded(UiTheme.box(UiTheme.PANEL_ALT, UiTheme.BORDER, 1, 3), UiTheme.SPACE_MD, UiTheme.SPACE_SM)
	)

	var line := HBoxContainer.new()
	line.add_theme_constant_override("separation", UiTheme.SPACE_SM)
	panel.add_child(line)

	var accent := ColorRect.new()
	accent.color = UiTheme.service_color(str(row.get("service", "")))
	accent.custom_minimum_size = Vector2(3.0, 0.0)
	accent.mouse_filter = Control.MOUSE_FILTER_IGNORE
	line.add_child(accent)

	var info := VBoxContainer.new()
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info.add_theme_constant_override("separation", 0)
	line.add_child(info)

	var title := _label(_row_title(tab_id, row), _title_size(), UiTheme.TEXT)
	title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	title.clip_text = true
	info.add_child(title)

	var meta_text := _row_meta(tab_id, row)
	if not meta_text.is_empty():
		var meta := _label(meta_text, _meta_size(), UiTheme.MUTED)
		meta.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		info.add_child(meta)

	if not enabled:
		var reason_text := reason if not reason.is_empty() else "Unavailable"
		var reason_label := _label(reason_text, _meta_size(), UiTheme.WARNING)
		reason_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		info.add_child(reason_label)

	var right := VBoxContainer.new()
	right.alignment = BoxContainer.ALIGNMENT_CENTER
	right.add_theme_constant_override("separation", 0)
	line.add_child(right)

	var cost_color := UiTheme.AMBULANCE if cost <= _money else UiTheme.DANGER
	var cost_label := _label(Hud.format_money(cost), _meta_size(), cost_color)
	cost_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	right.add_child(cost_label)

	var action_text := _action_text(tab_id)
	var button := Button.new()
	button.text = action_text
	button.disabled = not enabled
	button.focus_mode = Control.FOCUS_ALL
	button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	button.custom_minimum_size = Vector2(_action_width(), _action_height())
	button.add_theme_font_size_override("font_size", UiTheme.FONT_SIZE_XS)
	if enabled:
		button.tooltip_text = "%s for %s" % [action_text.capitalize(), Hud.format_money(cost)]
	else:
		button.tooltip_text = reason if not reason.is_empty() else "Unavailable"
	button.pressed.connect(_on_purchase_pressed.bind(tab_id, id))
	right.add_child(button)

	return panel


func _row_title(tab_id: String, row: Dictionary) -> String:
	var id := str(row.get("id", ""))
	if tab_id == TAB_RECRUIT:
		var candidate_name := str(row.get("name", "")).strip_edges()
		return candidate_name if not candidate_name.is_empty() else "Candidate %s" % id
	var label := str(row.get("label", "")).strip_edges()
	return label if not label.is_empty() else id


func _row_meta(tab_id: String, row: Dictionary) -> String:
	if tab_id != TAB_RECRUIT:
		return str(row.get("detail", "")).strip_edges()
	var parts: Array[String] = []
	var role := str(row.get("role", "")).strip_edges()
	if not role.is_empty():
		parts.append(role)
	var service := str(row.get("service", "")).strip_edges()
	if not service.is_empty():
		parts.append(UiTheme.service_short_name(service))
	if row.has("skill"):
		parts.append("SKILL %d" % int(row.get("skill", 0)))
	if row.has("fatigue"):
		parts.append("FATIGUE %d%%" % clampi(int(row.get("fatigue", 0)), 0, 100))
	return _join_text(parts, "  ·  ")


func _find_tab_index(tab_name: String) -> int:
	var wanted := tab_name.strip_edges().to_lower()
	if wanted.is_empty():
		return -1
	for index in TABS.size():
		var entry: Dictionary = TABS[index]
		if str(entry["id"]).to_lower() == wanted or str(entry["title"]).to_lower() == wanted:
			return index
	return -1


func _action_text(tab_id: String) -> String:
	var index := _find_tab_index(tab_id)
	if index < 0:
		return "SELECT"
	return str(TABS[index]["action"])


func _update_header() -> void:
	if _money_label != null:
		_money_label.text = Hud.format_money(_money)
		_money_label.add_theme_color_override(
			"font_color", UiTheme.DANGER if _money < 0 else UiTheme.AMBULANCE
		)
	if _context_label != null:
		_context_label.text = _context


## Only emits for a row that exists and is currently enabled.
func _on_purchase_pressed(category: String, id: String) -> void:
	var rows: Array = []
	var stored: Variant = _rows.get(category)
	if stored is Array:
		rows = stored
	for row in rows:
		if not (row is Dictionary):
			continue
		var row_data: Dictionary = row
		if str(row_data.get("id", "")) != id:
			continue
		if bool(row_data.get("enabled", true)):
			purchase_requested.emit(category, id)
		return


func _on_close_pressed() -> void:
	close_requested.emit()


func _unhandled_input(event: InputEvent) -> void:
	if not is_visible_in_tree():
		return
	if event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		close_requested.emit()


func _on_layout_mode_changed(mode: String) -> void:
	if _title_label == null:
		return
	var narrow := mode == "narrow"
	var margin := UiTheme.SPACE_MD if narrow else UiTheme.SPACE_LG
	if _outer_margin != null:
		_outer_margin.add_theme_constant_override("margin_left", margin)
		_outer_margin.add_theme_constant_override("margin_right", margin)
		_outer_margin.add_theme_constant_override("margin_top", margin)
		_outer_margin.add_theme_constant_override("margin_bottom", margin)
	_title_label.add_theme_font_size_override(
		"font_size", UiTheme.FONT_SIZE_LG if narrow else UiTheme.FONT_SIZE_XL
	)
	_context_label.add_theme_font_size_override(
		"font_size", UiTheme.FONT_SIZE_XS if narrow else UiTheme.FONT_SIZE_SM
	)
	_money_label.add_theme_font_size_override(
		"font_size", UiTheme.FONT_SIZE_MD if narrow else UiTheme.FONT_SIZE_LG
	)
	_close_button.custom_minimum_size = Vector2(
		64.0 if narrow else 72.0, MIN_TOUCH_SIZE if narrow else 32.0
	)
	_close_button.add_theme_font_size_override(
		"font_size", UiTheme.FONT_SIZE_XS if narrow else UiTheme.FONT_SIZE_SM
	)
	if _tabs != null:
		var tab_bar := _tabs.get_tab_bar()
		if tab_bar != null:
			tab_bar.custom_minimum_size.y = MIN_TOUCH_SIZE if narrow else 0.0
		for tab_id in _empty_labels:
			var empty: Label = _empty_labels[tab_id]
			if empty != null:
				empty.add_theme_font_size_override(
					"font_size", UiTheme.FONT_SIZE_XS if narrow else UiTheme.FONT_SIZE_SM
				)
		for entry in TABS:
			_rebuild_tab(str(entry["id"]))


func _action_height() -> float:
	return MIN_TOUCH_SIZE if is_narrow() else ROW_ACTION_HEIGHT


func _action_width() -> float:
	return 72.0 if is_narrow() else ROW_ACTION_WIDTH


func _title_size() -> int:
	return 11 if is_narrow() else UiTheme.FONT_SIZE_MD


func _meta_size() -> int:
	return 9 if is_narrow() else UiTheme.FONT_SIZE_XS + 1


func _rule() -> ColorRect:
	var line := ColorRect.new()
	line.color = UiTheme.BORDER
	line.custom_minimum_size = Vector2(0.0, 1.0)
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return line
