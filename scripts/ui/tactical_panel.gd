class_name TacticalPanel
extends UiPanel
## On-scene tactical actions for the selected incident (police / fire / ambulance).

signal action_requested(action_id: String)
signal next_call_requested()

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
var _scroll: ScrollContainer
var _result_box: VBoxContainer
var _result_title: Label
var _result_detail: Label
var _next_button: Button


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

	_result_box = VBoxContainer.new()
	_result_box.add_theme_constant_override("separation", 6)
	_result_box.visible = false
	box.add_child(_result_box)
	_result_title = _label("", UiTheme.FONT_SIZE_MD, UiTheme.AMBULANCE)
	_result_title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_result_box.add_child(_result_title)
	_result_detail = _label("", UiTheme.FONT_SIZE_SM, UiTheme.TEXT)
	_result_detail.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_result_box.add_child(_result_detail)
	_next_button = Button.new()
	_next_button.text = "NEXT CALL"
	_next_button.tooltip_text = "Jump back to the call list"
	_next_button.custom_minimum_size = Vector2(0.0, _touch_height())
	_next_button.add_theme_font_size_override("font_size", UiTheme.FONT_SIZE_SM)
	_next_button.pressed.connect(func() -> void: next_call_requested.emit())
	UiTheme.style_primary_button(_next_button)
	_result_box.add_child(_next_button)

	_scroll = ScrollContainer.new()
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	box.add_child(_scroll)

	_actions_box = VBoxContainer.new()
	_actions_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_actions_box.add_theme_constant_override("separation", 4)
	_scroll.add_child(_actions_box)


func set_incident(row: Dictionary) -> void:
	_incident = row
	_hide_result()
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


## Persistent outcome card shown after a call closes, with the next-call action.
func show_result(title: String, report: Dictionary) -> void:
	if _result_box == null:
		return
	var success := bool(report.get("success", false))
	var score := int(report.get("score", 0))
	var response := float(report.get("response_minutes", 0.0))
	_result_title.text = ("Call resolved: %s" % title) if success else ("Call failed: %s" % title)
	_result_title.add_theme_color_override("font_color", UiTheme.AMBULANCE if success else UiTheme.DANGER)
	var parts: Array[String] = []
	if success:
		parts.append("Reward +$%d" % roundi(400.0 + float(score) * 5.0))
		parts.append("score %d" % score)
	else:
		parts.append("Reputation -5")
		parts.append("up to $300 penalty")
	parts.append("response %dm" % roundi(response))
	parts.append("casualties %d" % int(report.get("casualties", 0)))
	_result_detail.text = _join_text(parts, "  ·  ")
	_result_box.visible = true
	_scroll.visible = false
	_empty_label.visible = false


func result_visible() -> bool:
	return _result_box != null and _result_box.visible


func _hide_result() -> void:
	if _result_box == null:
		return
	_result_box.visible = false
	_scroll.visible = true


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
	# Enabled actions first: on a phone the list is short and scrolling to
	# find the one live action is the difference between a command and a hunt.
	var ordered: Array[Dictionary] = []
	for row in _actions:
		if bool(row.get("enabled", false)):
			ordered.append(row)
	for row in _actions:
		if not bool(row.get("enabled", false)):
			ordered.append(row)
	for row in ordered:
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
