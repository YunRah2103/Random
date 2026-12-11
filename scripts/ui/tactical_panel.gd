class_name TacticalPanel
extends UiPanel
## On-scene tactical actions for the selected incident (police / fire / ambulance).

signal action_requested(action_id: String)

const SERVICE_COLORS := {
	"police": Color("#4da3ff"),
	"fire": Color("#ff6b4a"),
	"ambulance": Color("#3ddc97"),
}

var _incident: Dictionary = {}
var _actions: Array[Dictionary] = []

var _meta_label: Label
var _summary_label: Label
var _status_label: Label
var _actions_box: VBoxContainer
var _empty_label: Label


func _build_ui() -> void:
	var panel := PanelContainer.new()
	panel.set_anchors_preset(Control.PRESET_FULL_RECT)
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(panel)
	var margin := _margin(10, 8)
	panel.add_child(margin)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 6)
	margin.add_child(box)

	var header := HBoxContainer.new()
	header.add_child(_section_label("Tactical"))
	header.add_child(_spacer())
	_meta_label = _label("", UiTheme.FONT_SIZE_XS, UiTheme.MUTED)
	header.add_child(_meta_label)
	box.add_child(header)

	_summary_label = _label("Select an incident", UiTheme.FONT_SIZE_SM, UiTheme.TEXT)
	_summary_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(_summary_label)

	_status_label = _label("", UiTheme.FONT_SIZE_XS, UiTheme.WARNING)
	_status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(_status_label)

	_empty_label = _label("No tactical actions available.", UiTheme.FONT_SIZE_XS, UiTheme.MUTED)
	box.add_child(_empty_label)

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	box.add_child(scroll)

	_actions_box = VBoxContainer.new()
	_actions_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_actions_box.add_theme_constant_override("separation", 4)
	scroll.add_child(_actions_box)


func set_incident(row: Dictionary) -> void:
	_incident = row
	if row.is_empty():
		_summary_label.text = "Select an incident"
		_meta_label.text = ""
		set_actions([])
		return
	_summary_label.text = str(row.get("title", "Incident"))
	var parts: Array[String] = []
	if row.has("casualties"):
		parts.append("Casualties: %d" % int(row["casualties"]))
	if row.has("water"):
		parts.append("Water: %d%%" % int(row["water"]))
	_meta_label.text = _join_text(parts, "  ")


func set_actions(rows: Array[Dictionary]) -> void:
	_actions = rows
	_rebuild_actions()


## Latest tactical outcome or "unit on scene" guidance, shown above the actions.
func set_status(text: String) -> void:
	if _status_label != null:
		_status_label.text = text


func action_count() -> int:
	return _actions.size()


func enabled_action_ids() -> Array[String]:
	var ids: Array[String] = []
	for row in _actions:
		if bool(row.get("enabled", false)):
			ids.append(str(row["id"]))
	return ids


func _rebuild_actions() -> void:
	_clear_children(_actions_box)
	_empty_label.visible = _actions.is_empty()
	for row in _actions:
		var action_id := str(row["id"])
		var enabled := bool(row.get("enabled", false))
		var button := Button.new()
		button.text = _button_text(row)
		button.tooltip_text = str(row.get("reason", "")) if not enabled else str(row.get("description", ""))
		button.disabled = not enabled
		button.custom_minimum_size = Vector2(0, _touch_height())
		button.add_theme_font_size_override("font_size", UiTheme.FONT_SIZE_SM if is_narrow() else UiTheme.FONT_SIZE_XS)
		button.alignment = HORIZONTAL_ALIGNMENT_LEFT
		var service := str(row.get("service", ""))
		if SERVICE_COLORS.has(service):
			button.add_theme_color_override("font_color", SERVICE_COLORS[service])
		button.pressed.connect(func() -> void: action_requested.emit(action_id))
		_actions_box.add_child(button)


func _button_text(row: Dictionary) -> String:
	var label := str(row.get("label", row["id"]))
	var uses := int(row.get("uses", 0))
	var max_uses := int(row.get("max_uses", 99))
	if max_uses < 90:
		label += "  (%d/%d)" % [uses, max_uses]
	var reason := str(row.get("reason", ""))
	if not bool(row.get("enabled", false)) and not reason.is_empty():
		label += " - " + reason
	return label


func _on_layout_mode_changed(_mode: String) -> void:
	if _actions_box != null:
		_rebuild_actions()
