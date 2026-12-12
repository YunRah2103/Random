class_name DispatchPanel
extends UiPanel
## Incident summary, checkable unit list and the dispatch action.

signal dispatch_requested(unit_ids: Array[int])
## Emitted whenever the player's ticked units change (checkbox or select-all).
signal selection_changed(unit_ids: Array[int])

var _incident: Dictionary = {}
var _available: Array[Dictionary] = []
var _checkboxes: Dictionary = {}
var _checked: Dictionary = {}
var _title_label: Label
var _meta_label: Label
var _status_label: Label
var _stripe: ColorRect
var _units_box: VBoxContainer
var _selection_label: Label
var _dispatch_button: Button
var _select_all_button: Button
var _count_label: Label


func _build_ui() -> void:
	custom_minimum_size = Vector2(320.0, 220.0)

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
	header.add_child(_section_label("Dispatch"))

	var summary := HBoxContainer.new()
	summary.add_theme_constant_override("separation", UiTheme.SPACE_SM)
	root.add_child(summary)

	_stripe = ColorRect.new()
	_stripe.color = UiTheme.MUTED
	_stripe.custom_minimum_size = Vector2(4.0, 0.0)
	_stripe.mouse_filter = Control.MOUSE_FILTER_IGNORE
	summary.add_child(_stripe)

	var summary_text := VBoxContainer.new()
	summary_text.add_theme_constant_override("separation", 0)
	summary_text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	summary.add_child(summary_text)

	_title_label = _label("No incident selected", UiTheme.FONT_SIZE_MD, UiTheme.TEXT)
	_title_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_title_label.clip_text = true
	summary_text.add_child(_title_label)

	_meta_label = _label("Select an incident to dispatch units.", UiTheme.FONT_SIZE_XS, UiTheme.MUTED)
	_meta_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	summary_text.add_child(_meta_label)

	_status_label = _label("", UiTheme.FONT_SIZE_XS, UiTheme.WARNING)
	_status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	root.add_child(_status_label)

	var units_header := HBoxContainer.new()
	units_header.add_theme_constant_override("separation", UiTheme.SPACE_SM)
	root.add_child(units_header)
	units_header.add_child(_section_label("Available units"))
	units_header.add_child(_spacer())
	_count_label = _label("0", UiTheme.FONT_SIZE_XS, UiTheme.MUTED)
	units_header.add_child(_count_label)
	_select_all_button = Button.new()
	_select_all_button.text = "ALL"
	_select_all_button.tooltip_text = "Tick every suggested unit"
	_select_all_button.focus_mode = Control.FOCUS_ALL
	_select_all_button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_select_all_button.custom_minimum_size = Vector2(56.0, _touch_height(44.0))
	_select_all_button.add_theme_font_size_override("font_size", UiTheme.FONT_SIZE_XS)
	_select_all_button.pressed.connect(_on_select_all_pressed)
	units_header.add_child(_select_all_button)

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	root.add_child(scroll)

	_units_box = VBoxContainer.new()
	_units_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_units_box.add_theme_constant_override("separation", UiTheme.SPACE_XS)
	scroll.add_child(_units_box)

	var footer := HBoxContainer.new()
	footer.add_theme_constant_override("separation", UiTheme.SPACE_SM)
	root.add_child(footer)

	_selection_label = _label("0 selected", UiTheme.FONT_SIZE_XS, UiTheme.MUTED)
	footer.add_child(_selection_label)
	footer.add_child(_spacer())

	_dispatch_button = Button.new()
	_dispatch_button.text = "DISPATCH"
	_dispatch_button.custom_minimum_size = Vector2(120.0, MIN_TOUCH_SIZE)
	_dispatch_button.focus_mode = Control.FOCUS_ALL
	_dispatch_button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_dispatch_button.disabled = true
	_dispatch_button.pressed.connect(_on_dispatch_pressed)
	UiTheme.style_primary_button(_dispatch_button)
	footer.add_child(_dispatch_button)

	_update_summary()
	_rebuild_units()


func set_incident(row: Dictionary) -> void:
	_incident = row.duplicate()
	if _title_label == null:
		return
	_update_summary()
	_update_selection()


func set_available(rows: Array[Dictionary]) -> void:
	var present := {}
	for row in rows:
		present[int(row.get("id", 0))] = true
	# Keep the player's ticks across the frequent simulation-driven rebuilds,
	# but drop units that are no longer available.
	for id in _checked.keys():
		if not present.has(id):
			_checked.erase(id)
	if _units_box == null:
		_store_available(rows)
		return
	# Rebuilding the checkbox list under a finger loses the tap between press
	# and release. The suggested set rarely changes, so update only then.
	if _same_available(rows):
		return
	_store_available(rows)
	_rebuild_units()


func _store_available(rows: Array[Dictionary]) -> void:
	_available.clear()
	for row in rows:
		_available.append(row.duplicate())


func _same_available(rows: Array[Dictionary]) -> bool:
	if rows.size() != _available.size():
		return false
	for index in rows.size():
		var incoming := rows[index]
		var current := _available[index]
		if int(incoming.get("id", 0)) != int(current.get("id", 0)):
			return false
		if str(incoming.get("name", "")) != str(current.get("name", "")):
			return false
		if str(incoming.get("service", "")) != str(current.get("service", "")):
			return false
	return true


## Ticks the checkbox for one unit (used when the unit is picked on the map or
## in the Units list), without emitting the dispatch signal.
func select_unit(id: int) -> void:
	if not _checkboxes.has(id):
		return
	var checkbox: CheckBox = _checkboxes[id]
	checkbox.set_pressed_no_signal(true)
	_checked[id] = true
	_update_selection()
	_emit_selection()


func selected_unit_ids() -> Array[int]:
	return _selected_ids()


func clear_selection() -> void:
	_checked.clear()
	for key in _checkboxes:
		var checkbox: CheckBox = _checkboxes[key]
		checkbox.set_pressed_no_signal(false)
	_update_selection()
	_emit_selection()


## Assigned units / ETA line shown between the summary and the unit list.
func set_status(text: String) -> void:
	if _status_label != null:
		_status_label.text = text


func _rebuild_units() -> void:
	if _units_box == null:
		return
	_clear_children(_units_box)
	_checkboxes.clear()
	for row in _available:
		var id := int(row.get("id", 0))
		var service := str(row.get("service", ""))
		var checkbox := CheckBox.new()
		checkbox.text = _unit_label(row)
		checkbox.tooltip_text = checkbox.text
		checkbox.clip_text = true
		checkbox.custom_minimum_size = Vector2(0.0, _touch_height())
		checkbox.focus_mode = Control.FOCUS_ALL
		checkbox.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		checkbox.add_theme_font_size_override("font_size", _checkbox_font_size())
		checkbox.add_theme_color_override("font_pressed_color", UiTheme.service_color(service))
		checkbox.set_pressed_no_signal(_checked.has(id))
		checkbox.toggled.connect(_on_unit_toggled.bind(id))
		_units_box.add_child(checkbox)
		_checkboxes[id] = checkbox
	if _available.is_empty():
		var empty := _label("No units available.", UiTheme.FONT_SIZE_SM, UiTheme.MUTED)
		empty.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_units_box.add_child(empty)
	_count_label.text = "%d" % _available.size()
	if _select_all_button != null:
		_select_all_button.disabled = _available.is_empty()
	_update_selection()


func _unit_label(row: Dictionary) -> String:
	var id := int(row.get("id", 0))
	var unit_name := str(row.get("name", row.get("unit_name", "Unit %d" % id)))
	var service := UiTheme.service_short_name(str(row.get("service", "")))
	var label := "%s   [%s]" % [unit_name, service]
	var eta := float(row.get("eta", -1.0))
	if eta >= 0.0:
		label += "   ~%dm" % maxi(1, roundi(eta))
	var crew := str(row.get("crew", "")).strip_edges()
	if not crew.is_empty():
		label += "   crew " + crew
	if float(row.get("fatigue", 0.0)) >= 60.0:
		label += "   tired"
	return label


func _update_summary() -> void:
	if _title_label == null:
		return
	if _incident.is_empty():
		_title_label.text = "No incident selected"
		_meta_label.text = "Select an incident to dispatch units."
		_stripe.color = UiTheme.MUTED
		return
	var id := int(_incident.get("id", 0))
	_title_label.text = str(_incident.get("title", "Incident #%d" % id))
	var parts: Array[String] = []
	var district := str(_incident.get("district", "")).strip_edges()
	if not district.is_empty():
		parts.append(district.to_upper())
	if _incident.has("severity"):
		parts.append("SEVERITY %d" % UiTheme.severity_value(_incident.get("severity")))
	var services := UiTheme.service_list(_incident.get("services", []))
	if not services.is_empty():
		var names: Array[String] = []
		for service in services:
			names.append(UiTheme.service_short_name(service))
		parts.append("NEEDS " + _join_text(names, " + "))
	if _incident.has("required"):
		parts.append("UNITS %d" % maxi(1, int(_incident.get("required", 1))))
	var stage := str(_incident.get("stage", "")).strip_edges()
	if not stage.is_empty():
		parts.append(stage.replace("_", " ").to_upper())
	var meta := str(_incident.get("meta", "")).strip_edges()
	if not meta.is_empty():
		parts.append(meta)
	_meta_label.text = _join_text(parts, "  ·  ")
	_stripe.color = UiTheme.severity_color(_incident.get("severity", 1))


func _update_selection() -> void:
	if _dispatch_button == null:
		return
	var selected := _selected_ids()
	_selection_label.text = "%d selected" % selected.size()
	_dispatch_button.disabled = _incident.is_empty() or selected.is_empty()


func _selected_ids() -> Array[int]:
	var ids: Array[int] = []
	for row in _available:
		var id := int(row.get("id", 0))
		var checkbox: CheckBox = _checkboxes.get(id)
		if checkbox != null and checkbox.button_pressed:
			ids.append(id)
	return ids


func _on_unit_toggled(pressed: bool, id: int) -> void:
	if pressed:
		_checked[id] = true
	else:
		_checked.erase(id)
	_update_selection()
	_emit_selection()


## One-tap dispatch for touch: tick every suggested unit at once.
func _on_select_all_pressed() -> void:
	for row in _available:
		var id := int(row.get("id", 0))
		var checkbox: CheckBox = _checkboxes.get(id)
		if checkbox == null:
			continue
		checkbox.set_pressed_no_signal(true)
		_checked[id] = true
	_update_selection()
	_emit_selection()


func _emit_selection() -> void:
	selection_changed.emit(_selected_ids())


func _on_dispatch_pressed() -> void:
	if _dispatch_button.disabled:
		return
	dispatch_requested.emit(_selected_ids())


func _on_layout_mode_changed(mode: String) -> void:
	if _title_label == null:
		return
	_title_label.add_theme_font_size_override("font_size", UiTheme.FONT_SIZE_SM if mode == "narrow" else UiTheme.FONT_SIZE_MD)
	for key in _checkboxes:
		var checkbox: CheckBox = _checkboxes[key]
		checkbox.add_theme_font_size_override("font_size", _checkbox_font_size())
	if _dispatch_button != null:
		_dispatch_button.custom_minimum_size.x = 96.0 if mode == "narrow" else 120.0
	if _select_all_button != null:
		_select_all_button.custom_minimum_size.y = _touch_height(44.0)


func _checkbox_font_size() -> int:
	if is_narrow():
		return 14
	return UiTheme.FONT_SIZE_SM
