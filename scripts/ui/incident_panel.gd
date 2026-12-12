class_name IncidentPanel
extends UiPanel
## Scrollable incident queue with severity stripes, timers and required services.

signal incident_selected(id: int)

var _incidents: Array[Dictionary] = []
var _selected_id := -1
var _list: VBoxContainer
var _count_label: Label
var _row_group: ButtonGroup
var _row_buttons: Dictionary = {}
## Per-row label references so a refresh can update text in place. Rebuilding
## the buttons under a finger loses the tap between press and release.
var _row_refs: Dictionary = {}
## id of the row currently held down, or -1. While a row is pressed the list
## defers structural changes so the release still reaches the same button.
var _pointer_row_id := -1


func _build_ui() -> void:
	custom_minimum_size = Vector2(300.0, 180.0)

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
	header.add_child(_section_label("Active incidents"))
	header.add_child(_spacer())
	_count_label = _label("0", UiTheme.FONT_SIZE_XS, UiTheme.MUTED)
	header.add_child(_count_label)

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


func set_incidents(rows: Array[Dictionary]) -> void:
	_incidents.clear()
	for row in rows:
		_incidents.append(row.duplicate())
	# The simulation refreshes this list several times per second. Recreating
	# the row buttons under the player's finger loses the tap between press
	# and release, so keep the existing buttons whenever the same calls are
	# shown: reorder them and update their labels in place. Structural changes
	# wait until the finger is lifted.
	var sorted := sort_incidents(_incidents)
	if _same_rows(sorted):
		if _pointer_row_id < 0:
			_sync_row_order(sorted)
		_update_rows(sorted)
	elif _pointer_row_id < 0:
		_rebuild()


## True when every sorted row already has a live button (order may differ).
func _same_rows(sorted: Array[Dictionary]) -> bool:
	if sorted.size() != _row_buttons.size():
		return false
	for row in sorted:
		if not _row_buttons.has(int(row.get("id", 0))):
			return false
	return true


## Reorders existing row buttons to match the live sort without recreating
## them, so a tap in progress is never dropped.
func _sync_row_order(sorted: Array[Dictionary]) -> void:
	var index := 0
	for row in sorted:
		var id := int(row.get("id", 0))
		var button: Button = _row_buttons.get(id)
		if button != null and is_instance_valid(button) and button.get_index() != index:
			_list.move_child(button, index)
		index += 1


func _update_rows(sorted: Array[Dictionary]) -> void:
	for row in sorted:
		var id := int(row.get("id", 0))
		var refs: Dictionary = _row_refs.get(id, {})
		if refs.is_empty():
			continue
		var severity: Variant = row.get("severity", 1)
		var stage := str(row.get("stage", "reported"))
		(refs["stripe"] as ColorRect).color = UiTheme.severity_color(severity)
		(refs["title"] as Label).text = str(row.get("title", "Incident #%d" % id))
		(refs["district"] as Label).text = str(row.get("district", "Unknown district"))
		var stage_label: Label = refs["stage"]
		stage_label.text = _pretty_stage(stage)
		stage_label.add_theme_color_override("font_color", _stage_color(stage))
		var risk_label: Label = refs["risk"]
		var danger := float(row.get("danger", 0.0))
		var escalation := int(row.get("escalation", 0))
		risk_label.visible = danger >= 35.0 or escalation > 0
		if risk_label.visible:
			var risk_text := "RISK %d" % roundi(danger) if danger >= 35.0 else ""
			if escalation > 0:
				risk_text += (" " if not risk_text.is_empty() else "") + "ESC %d" % escalation
			risk_label.text = risk_text
			risk_label.add_theme_color_override(
				"font_color", UiTheme.DANGER if danger >= 65.0 else UiTheme.WARNING
			)
		(refs["elapsed"] as Label).text = format_elapsed(row.get("elapsed", 0))
		var services := UiTheme.service_list(row.get("services", []))
		var services_sig := ",".join(services)
		if str(refs.get("services_sig", "")) != services_sig:
			refs["services_sig"] = services_sig
			var services_box: HBoxContainer = refs["services"]
			_clear_children(services_box)
			for service in services:
				services_box.add_child(_service_tag(service))
	_count_label.text = "%d" % sorted.size()
	_apply_selection()


## Highlights an incident without emitting `incident_selected`.
func select(id: int) -> void:
	_selected_id = id
	_apply_selection()


func _rebuild() -> void:
	if _list == null:
		return
	_pointer_row_id = -1
	_clear_children(_list)
	_row_buttons.clear()
	_row_refs.clear()
	_row_group = ButtonGroup.new()
	_row_group.allow_unpress = false

	var sorted := IncidentPanel.sort_incidents(_incidents)
	for row in sorted:
		_list.add_child(_make_row(row))
	if sorted.is_empty():
		var empty := _label("No active incidents.", UiTheme.FONT_SIZE_SM, UiTheme.MUTED)
		empty.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_list.add_child(empty)
	_count_label.text = "%d" % sorted.size()
	_apply_selection()


func _make_row(row: Dictionary) -> Button:
	var id := int(row.get("id", 0))
	var severity: Variant = row.get("severity", 1)
	var stage := str(row.get("stage", "reported"))

	var button := Button.new()
	button.toggle_mode = true
	button.button_group = _row_group
	button.focus_mode = Control.FOCUS_ALL
	button.clip_contents = true
	button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	button.custom_minimum_size = Vector2(0.0, _row_height())
	button.toggled.connect(_on_row_toggled.bind(id))
	button.button_down.connect(_on_row_pressed.bind(id))
	button.button_up.connect(_on_row_released.bind(id))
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

	var stripe := ColorRect.new()
	stripe.color = UiTheme.severity_color(severity)
	stripe.custom_minimum_size = Vector2(4.0, 0.0)
	stripe.size_flags_vertical = Control.SIZE_FILL
	stripe.mouse_filter = Control.MOUSE_FILTER_IGNORE
	line.add_child(stripe)

	var info := VBoxContainer.new()
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info.add_theme_constant_override("separation", 0)
	info.mouse_filter = Control.MOUSE_FILTER_IGNORE
	line.add_child(info)

	var title := _label(str(row.get("title", "Incident #%d" % id)), _title_size(), UiTheme.TEXT)
	title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	title.clip_text = true
	title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	info.add_child(title)

	var meta := HBoxContainer.new()
	meta.add_theme_constant_override("separation", UiTheme.SPACE_SM)
	meta.mouse_filter = Control.MOUSE_FILTER_IGNORE
	info.add_child(meta)
	var district := _label(str(row.get("district", "Unknown district")), _meta_size(), UiTheme.MUTED)
	district.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	district.clip_text = true
	district.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	meta.add_child(district)
	var stage_label := _label(_pretty_stage(stage), _meta_size(), _stage_color(stage))
	meta.add_child(stage_label)
	var risk_label := _label("", _meta_size(), UiTheme.WARNING)
	risk_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	meta.add_child(risk_label)

	var right := VBoxContainer.new()
	right.alignment = BoxContainer.ALIGNMENT_CENTER
	right.mouse_filter = Control.MOUSE_FILTER_IGNORE
	line.add_child(right)

	var elapsed := _label(format_elapsed(row.get("elapsed", 0)), _meta_size(), UiTheme.TEXT)
	elapsed.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	right.add_child(elapsed)

	var services := HBoxContainer.new()
	services.alignment = BoxContainer.ALIGNMENT_END
	services.add_theme_constant_override("separation", UiTheme.SPACE_XS)
	services.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var service_list := UiTheme.service_list(row.get("services", []))
	for service in service_list:
		services.add_child(_service_tag(service))
	right.add_child(services)

	_row_refs[id] = {
		"button": button,
		"stripe": stripe,
		"title": title,
		"district": district,
		"stage": stage_label,
		"risk": risk_label,
		"elapsed": elapsed,
		"services": services,
		"services_sig": ",".join(service_list),
	}
	return button


func _service_tag(service: String) -> PanelContainer:
	var tag := PanelContainer.new()
	tag.add_theme_stylebox_override("panel", UiTheme.service_tag_style(service))
	tag.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	tag.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var label := _label(UiTheme.service_short_name(service), 9, UiTheme.service_color(service))
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tag.add_child(label)
	return tag


func _apply_selection() -> void:
	for key in _row_buttons:
		var button: Button = _row_buttons[key]
		button.set_pressed_no_signal(int(key) == _selected_id)


func _on_row_toggled(pressed: bool, id: int) -> void:
	if not pressed:
		return
	_selected_id = id
	incident_selected.emit(id)


func _on_row_pressed(id: int) -> void:
	_pointer_row_id = id


func _on_row_released(id: int) -> void:
	if _pointer_row_id == id:
		_pointer_row_id = -1


func _on_layout_mode_changed(_mode: String) -> void:
	_rebuild()


func _row_height() -> float:
	return 56.0


func _title_size() -> int:
	return UiTheme.FONT_SIZE_MD


func _meta_size() -> int:
	if is_narrow():
		return 11
	return UiTheme.FONT_SIZE_XS + 1


func _pretty_stage(stage: String) -> String:
	return stage.replace("_", " ").to_upper()


func _stage_color(stage: String) -> Color:
	match stage.strip_edges().to_lower():
		"reported":
			return UiTheme.WARNING
		"dispatched":
			return UiTheme.POLICE
		"on_scene":
			return UiTheme.AMBULANCE
		"failed":
			return UiTheme.DANGER
		_:
			return UiTheme.MUTED


## Case-insensitive search over title, district and services, with an optional stage filter.
static func filter_incidents(rows: Array[Dictionary], query: String = "", stage: String = "") -> Array[Dictionary]:
	var filtered: Array[Dictionary] = []
	var needle := query.strip_edges().to_lower()
	var wanted_stage := stage.strip_edges().to_lower()
	for row in rows:
		if not needle.is_empty():
			var haystack := "%s %s %s" % [
				str(row.get("title", "")),
				str(row.get("district", "")),
				str(row.get("services", ""))
			]
			if not haystack.to_lower().contains(needle):
				continue
		if not wanted_stage.is_empty() and wanted_stage != "all":
			if str(row.get("stage", "")).strip_edges().to_lower() != wanted_stage:
				continue
		filtered.append(row)
	return filtered


## Returns a sorted copy (severity desc, then elapsed desc by default). Input is never mutated.
static func sort_incidents(rows: Array[Dictionary], mode: String = "severity") -> Array[Dictionary]:
	var sorted: Array[Dictionary] = []
	for row in rows:
		sorted.append(row)
	var sort_mode := mode.strip_edges().to_lower()
	for index in range(1, sorted.size()):
		var current := sorted[index]
		var cursor := index - 1
		while cursor >= 0 and _incident_after(sorted[cursor], current, sort_mode):
			sorted[cursor + 1] = sorted[cursor]
			cursor -= 1
		sorted[cursor + 1] = current
	return sorted


static func _incident_after(a: Dictionary, b: Dictionary, mode: String) -> bool:
	if mode == "title":
		var title_cmp := str(a.get("title", "")).nocasecmp_to(str(b.get("title", "")))
		if title_cmp != 0:
			return title_cmp > 0
		return int(a.get("id", 0)) > int(b.get("id", 0))
	var elapsed_a := elapsed_minutes(a.get("elapsed", 0))
	var elapsed_b := elapsed_minutes(b.get("elapsed", 0))
	if mode == "elapsed":
		if not is_equal_approx(elapsed_a, elapsed_b):
			return elapsed_a < elapsed_b
		return int(a.get("id", 0)) > int(b.get("id", 0))
	var severity_a := UiTheme.severity_value(a.get("severity", 1))
	var severity_b := UiTheme.severity_value(b.get("severity", 1))
	if severity_a != severity_b:
		return severity_a < severity_b
	if not is_equal_approx(elapsed_a, elapsed_b):
		return elapsed_a < elapsed_b
	return int(a.get("id", 0)) > int(b.get("id", 0))


## Converts elapsed minutes (number) or an already formatted string ("12m", "1h 05m", "01:30") to minutes.
static func elapsed_minutes(value: Variant) -> float:
	var type := typeof(value)
	if type == TYPE_INT or type == TYPE_FLOAT:
		return maxf(0.0, float(value))
	var text := str(value).strip_edges().to_lower()
	if text.is_empty():
		return 0.0
	if text.contains(":"):
		var clock := text.split(":")
		if clock.size() == 2:
			return maxf(0.0, clock[0].to_float() * 60.0 + clock[1].to_float())
	if text.contains("h"):
		var parts := text.split("h")
		var hours := parts[0].strip_edges().to_float()
		var minutes := 0.0
		if parts.size() > 1:
			minutes = parts[1].strip_edges().trim_suffix("m").to_float()
		return maxf(0.0, hours * 60.0 + minutes)
	return maxf(0.0, text.trim_suffix("m").to_float())


static func format_elapsed(value: Variant) -> String:
	var minutes := int(roundf(elapsed_minutes(value)))
	if minutes >= 60:
		return "%dh %02dm" % [int(minutes / 60.0), minutes % 60]
	return "%dm" % minutes
