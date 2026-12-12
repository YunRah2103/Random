class_name TacticalPanel
extends UiPanel
## On-scene tactical actions for the selected incident (police / fire / ambulance).

signal action_requested(action_id: String)
signal next_call_requested()
signal next_shift_requested()
## Between-shift management: the summary can open the fleet/career screen.
signal manage_fleet_requested()

const SERVICE_COLORS := {
	"police": Color("#4da3ff"),
	"fire": Color("#ff6b4a"),
	"ambulance": Color("#3ddc97"),
}

var _incident: Dictionary = {}
var _actions: Array[Dictionary] = []

var _meta_label: Label
var _summary_label: Label
var _stage_label: Label
var _meters_box: VBoxContainer
var _danger_label: Label
var _danger_bar: ProgressBar
var _control_label: Label
var _control_bar: ProgressBar
var _services_label: Label
var _status_label: Label
## Last command's consequence line; kept apart from the guidance line so the
## periodic incident refresh cannot overwrite it.
var _feedback_label: Label
var _feedback_incident_id := -1
var _actions_box: VBoxContainer
var _action_buttons: Dictionary = {}
var _action_order: Array[String] = []
var _empty_label: Label
var _scroll: ScrollContainer
var _result_scroll: ScrollContainer
var _result_box: VBoxContainer
var _result_title: Label
var _result_detail: Label
var _next_button: Button
var _fleet_button: Button
## True while the result card is the end-of-shift summary instead of a call.
var _shift_mode := false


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

	_stage_label = _label("", UiTheme.FONT_SIZE_XS, UiTheme.MUTED)
	box.add_child(_stage_label)

	var meters := VBoxContainer.new()
	meters.add_theme_constant_override("separation", 1)
	box.add_child(meters)
	_meters_box = meters
	_danger_label = _label("DANGER 0", 10, UiTheme.DANGER)
	meters.add_child(_danger_label)
	_danger_bar = ProgressBar.new()
	_danger_bar.max_value = 100.0
	_danger_bar.show_percentage = false
	_danger_bar.custom_minimum_size = Vector2(0.0, 7.0)
	_danger_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_danger_bar.add_theme_stylebox_override("fill", UiTheme.box(UiTheme.DANGER, Color.TRANSPARENT, 0, 2))
	meters.add_child(_danger_bar)
	_control_label = _label("CONTROL 0%", 10, UiTheme.AMBULANCE)
	meters.add_child(_control_label)
	_control_bar = ProgressBar.new()
	_control_bar.max_value = 100.0
	_control_bar.show_percentage = false
	_control_bar.custom_minimum_size = Vector2(0.0, 7.0)
	_control_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_control_bar.add_theme_stylebox_override("fill", UiTheme.box(UiTheme.AMBULANCE, Color.TRANSPARENT, 0, 2))
	meters.add_child(_control_bar)

	_services_label = _label("", UiTheme.FONT_SIZE_XS, UiTheme.MUTED)
	_services_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(_services_label)

	_status_label = _label("", UiTheme.FONT_SIZE_XS, UiTheme.WARNING)
	_status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(_status_label)

	_feedback_label = _label("", UiTheme.FONT_SIZE_XS, UiTheme.AMBULANCE)
	_feedback_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(_feedback_label)

	_empty_label = _label("No tactical actions available.", UiTheme.FONT_SIZE_XS, UiTheme.MUTED)
	box.add_child(_empty_label)

	# The result card lives in its own scroll so the NEXT button stays
	# reachable in a short landscape tray instead of being clipped below it.
	_result_scroll = ScrollContainer.new()
	_result_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_result_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_result_scroll.follow_focus = false
	_result_scroll.visible = false
	box.add_child(_result_scroll)
	_result_box = VBoxContainer.new()
	_result_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_result_box.add_theme_constant_override("separation", 6)
	_result_scroll.add_child(_result_box)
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
	_next_button.pressed.connect(_on_next_pressed)
	UiTheme.style_primary_button(_next_button)
	_result_box.add_child(_next_button)
	_fleet_button = Button.new()
	_fleet_button.text = "MANAGE FLEET"
	_fleet_button.tooltip_text = "Open the fleet and career management screen"
	_fleet_button.custom_minimum_size = Vector2(0.0, _touch_height())
	_fleet_button.add_theme_font_size_override("font_size", UiTheme.FONT_SIZE_SM)
	_fleet_button.pressed.connect(func() -> void: manage_fleet_requested.emit())
	_fleet_button.visible = false
	_result_box.add_child(_fleet_button)

	_scroll = ScrollContainer.new()
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	# Keep the list where the player left it: focusing a button must not scroll
	# the live action out of the small phone viewport.
	_scroll.follow_focus = false
	box.add_child(_scroll)

	_actions_box = VBoxContainer.new()
	_actions_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_actions_box.add_theme_constant_override("separation", 4)
	_scroll.add_child(_actions_box)


func set_incident(row: Dictionary) -> void:
	_incident = row
	# The periodic incident refresh must not wipe the end-of-shift card; it
	# stays until NEXT SHIFT clears it with an empty row.
	if _shift_mode and not row.is_empty():
		return
	_hide_result()
	if row.is_empty() or int(row.get("id", -1)) != _feedback_incident_id:
		_clear_feedback()
	if row.is_empty():
		_summary_label.text = "Select an incident"
		_meta_label.text = ""
		_update_meters({})
		set_actions([])
		return
	_summary_label.text = str(row.get("title", "Incident"))
	var parts: Array[String] = []
	parts.append("SEVERITY %d" % UiTheme.severity_value(row.get("severity", 1)))
	if row.has("casualties"):
		parts.append("Casualties: %d" % int(row["casualties"]))
	if row.has("water"):
		parts.append("Water: %d%%" % int(row["water"]))
	_meta_label.text = _join_text(parts, "  ·  ")
	_update_meters(row)


## Danger / control meters and the on-scene service line. Kept public so the
## interaction test can assert that a real action moved the displayed values.
func _update_meters(row: Dictionary) -> void:
	if _danger_bar == null:
		return
	var danger := clampf(float(row.get("danger", 0.0)), 0.0, 100.0)
	var progress := clampf(float(row.get("progress", 0.0)), 0.0, 1.0)
	var stage := str(row.get("stage", ""))
	var escalation := int(row.get("escalation", 0))
	var stage_text := ("STAGE  " + stage.replace("_", " ").to_upper()) if not stage.is_empty() else ""
	if escalation > 0:
		stage_text += ("  ·  " if not stage_text.is_empty() else "") + "ESCALATED %d" % escalation
	_stage_label.text = stage_text
	_danger_bar.value = danger
	_danger_label.text = "DANGER %d" % roundi(danger)
	_danger_label.add_theme_color_override(
		"font_color", UiTheme.DANGER if danger >= 65.0 else (UiTheme.WARNING if danger >= 35.0 else UiTheme.MUTED)
	)
	_control_bar.value = progress * 100.0
	_control_label.text = "CONTROL %d%%" % roundi(progress * 100.0)
	var scene_text := _services_text(row.get("on_scene", {}))
	var beds := int(row.get("beds", -1))
	if beds >= 0:
		scene_text += "   BEDS %d" % beds
	_services_label.text = scene_text


func _services_text(on_scene: Variant) -> String:
	var counts: Dictionary = on_scene if on_scene is Dictionary else {}
	var parts: Array[String] = []
	for service in ["police", "fire", "ambulance"]:
		var count := int(counts.get(service, 0))
		if count > 0:
			parts.append("%s %d" % [UiTheme.service_short_name(service), count])
	if parts.is_empty():
		return "ON SCENE  none"
	return "ON SCENE  " + _join_text(parts, "   ")


## Persistent outcome card shown after a call closes, with the next-call action.
func show_result(title: String, report: Dictionary) -> void:
	if _result_box == null:
		return
	_shift_mode = false
	_next_button.text = "NEXT CALL"
	if _fleet_button != null:
		_fleet_button.visible = false
	var success := bool(report.get("success", false))
	var score := int(report.get("score", 0))
	var response := float(report.get("response_minutes", 0.0))
	_result_title.text = ("Call resolved: %s" % title) if success else ("Call failed: %s" % title)
	_result_title.add_theme_color_override("font_color", UiTheme.AMBULANCE if success else UiTheme.DANGER)
	var parts: Array[String] = []
	var reputation := float(report.get("reputation_delta", 2.0 if success else -5.0))
	if success:
		var reward := int(round(float(report.get("reward", 400.0 + float(score) * 5.0))))
		parts.append("Reward +$%d" % reward)
		parts.append("score %d" % score)
		parts.append("rep %+d" % roundi(reputation))
		var pieces: Dictionary = report.get("reward_parts", {})
		var coordination := float(pieces.get("coordination", 0.0))
		if coordination > 0.0:
			parts.append("coordination +$%d" % roundi(coordination))
		var rescue := float(pieces.get("rescue", 0.0))
		if rescue > 0.0:
			parts.append("rescue +$%d" % roundi(rescue))
		var gained_xp := int(report.get("xp", 0))
		if gained_xp > 0:
			parts.append("XP +%d" % gained_xp)
	else:
		parts.append("Reputation %+d" % roundi(reputation))
		parts.append("$%d penalty" % absi(int(round(float(report.get("reward", -300.0))))))
	parts.append("response %dm" % roundi(response))
	parts.append("casualties %d" % int(report.get("casualties", 0)))
	var saved := int(report.get("saved_casualties", 0))
	if saved > 0:
		parts.append("%d saved" % saved)
	_result_detail.text = _join_text(parts, "  ·  ")
	_show_result_card()


## End-of-shift payoff card: stats for the finished shift and the next-shift action.
func show_shift_summary(summary: Dictionary) -> void:
	if _result_box == null:
		return
	_shift_mode = true
	var day := int(summary.get("day", 1))
	_result_title.text = "Shift complete - Day %d" % day
	_result_title.add_theme_color_override("font_color", UiTheme.AMBULANCE)
	var parts: Array[String] = []
	parts.append("%d resolved" % int(summary.get("resolved", 0)))
	parts.append("%d failed" % int(summary.get("failed", 0)))
	parts.append("+$%d earned" % roundi(float(summary.get("earnings", 0.0))))
	parts.append("rep %d" % roundi(float(summary.get("reputation", 0.0))))
	parts.append("XP %d" % int(summary.get("xp", 0)))
	var gained := int(summary.get("xp_gained", 0))
	if gained > 0:
		parts.append("(+%d this shift)" % gained)
	var saved := int(summary.get("saved_casualties", 0))
	if saved > 0:
		parts.append("%d saved" % saved)
	var bonus := float(summary.get("bonus", 0.0))
	if bonus > 0.0:
		parts.append("shift bonus +$%d" % roundi(bonus))
	var rank := str(summary.get("rank", "")).strip_edges()
	if not rank.is_empty():
		parts.append(rank)
	_result_detail.text = _join_text(parts, "  ·  ")
	_next_button.text = "NEXT SHIFT"
	if _fleet_button != null:
		_fleet_button.visible = true
	_show_result_card()


func _on_next_pressed() -> void:
	if _shift_mode:
		next_shift_requested.emit()
	else:
		next_call_requested.emit()


func result_visible() -> bool:
	return _result_scroll != null and _result_scroll.visible


## True while the end-of-shift summary owns the result card; a closing call
## must not wipe it.
func showing_shift_summary() -> bool:
	return _shift_mode and result_visible()


func _show_result_card() -> void:
	_result_scroll.visible = true
	_scroll.visible = false
	_empty_label.visible = false
	# The outcome is the focus after a call closes. Collapsing the live-scene
	# widgets keeps NEXT and the shift-management action inside a phone tray
	# instead of pushing them below the screen.
	_set_live_content_visible(false)
	# The card may be taller than a landscape tray; land on the action button.
	_scroll_result_to_bottom.call_deferred()


func _set_live_content_visible(shown: bool) -> void:
	if _summary_label != null:
		_summary_label.visible = shown
	if _stage_label != null:
		_stage_label.visible = shown
	if _meters_box != null:
		_meters_box.visible = shown
	if _services_label != null:
		_services_label.visible = shown
	if _status_label != null:
		_status_label.visible = shown
	if _feedback_label != null:
		_feedback_label.visible = shown


func _scroll_result_to_bottom() -> void:
	if _result_scroll == null:
		return
	_result_scroll.scroll_vertical = int(_result_scroll.get_v_scroll_bar().max_value)


func _hide_result() -> void:
	if _result_scroll == null:
		return
	_shift_mode = false
	_result_scroll.visible = false
	_scroll.visible = true
	_set_live_content_visible(true)
	if _fleet_button != null:
		_fleet_button.visible = false


func set_actions(rows: Array[Dictionary]) -> void:
	_actions = rows
	# The simulation refreshes this list several times per second (cooldown
	# countdowns change the reason text). Recreating the buttons under the
	# player's finger loses the tap between press and release, so only rebuild
	# when the row set or its enabled order actually changed; otherwise update
	# the existing buttons in place.
	if _matches_action_order(rows):
		_update_action_buttons()
	else:
		_rebuild_actions()


func _matches_action_order(rows: Array[Dictionary]) -> bool:
	# The rebuilt order is enabled actions first, then the rest; compare
	# against that expectation rather than the raw service-sorted rows.
	var expected: Array[String] = []
	for row in rows:
		if bool(row.get("enabled", false)):
			expected.append(str(row.get("id", "")))
	for row in rows:
		if not bool(row.get("enabled", false)):
			expected.append(str(row.get("id", "")))
	if expected.size() != _action_order.size():
		return false
	for index in expected.size():
		if expected[index] != _action_order[index]:
			return false
	return true


func _update_action_buttons() -> void:
	for row in _actions:
		var action_id := str(row["id"])
		var button: Button = _action_buttons.get(action_id)
		if button == null:
			continue
		var enabled := bool(row.get("enabled", false))
		button.text = _button_text(row)
		button.disabled = not enabled
		button.tooltip_text = str(row.get("description", "")) if enabled else str(row.get("reason", ""))


## Latest tactical outcome or "unit on scene" guidance, shown above the actions.
func set_status(text: String) -> void:
	if _status_label != null:
		_status_label.text = text


## Formats a perform_tactical_action() result so every command shows its
## consequence (danger, control, casualties), not only a generic success line.
func show_action_result(result: Dictionary) -> void:
	if result.is_empty():
		return
	var ok := bool(result.get("ok", false))
	var parts: Array[String] = []
	var message := str(result.get("message", ""))
	if not message.is_empty():
		parts.append(message)
	var danger_delta := float(result.get("danger_delta", 0.0))
	if not is_zero_approx(danger_delta):
		parts.append("danger %+d" % roundi(danger_delta))
	var progress_delta := float(result.get("progress_delta", 0.0))
	if not is_zero_approx(progress_delta):
		parts.append("control %+d%%" % roundi(progress_delta * 100.0))
	var casualties_delta := int(result.get("casualties_delta", 0))
	if casualties_delta != 0:
		parts.append("casualties %+d" % casualties_delta)
	if _feedback_label != null:
		_feedback_incident_id = int(_incident.get("id", -1))
		_feedback_label.text = _join_text(parts, "  ·  ")
		_feedback_label.add_theme_color_override("font_color", UiTheme.AMBULANCE if ok else UiTheme.WARNING)


func _clear_feedback() -> void:
	_feedback_incident_id = -1
	if _feedback_label != null:
		_feedback_label.text = ""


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
	_action_buttons.clear()
	_action_order.clear()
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
		_action_buttons[action_id] = button
		_action_order.append(action_id)
	_scroll.scroll_vertical = 0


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
