extends RefCounted
## Headless tests for the tactical panel's visible consequences: danger and
## control meters, on-scene services, action deltas and the reward card.
##
## The panel is a Control, so each test adds it to the running SceneTree root
## (the runner is a SceneTree) to get `_ready` to build the widgets.


func _make_panel() -> TacticalPanel:
	var panel := TacticalPanel.new()
	var root: Window = (Engine.get_main_loop() as SceneTree).root
	root.add_child(panel)
	return panel


func test_incident_meters_and_services() -> String:
	var panel := _make_panel()
	panel.set_incident({
		"id": 1, "title": "Apartment fire", "severity": 2,
		"danger": 55.0, "progress": 0.4, "stage": "on_scene",
		"on_scene": {"fire": 2, "ambulance": 1}, "casualties": 1, "water": 70,
	})
	var result := ""
	if not is_equal_approx(panel._danger_bar.value, 55.0):
		result = "danger meter should show 55, got %f" % panel._danger_bar.value
	elif not is_equal_approx(panel._control_bar.value, 40.0):
		result = "control meter should show 40%%, got %f" % panel._control_bar.value
	elif not panel._danger_label.text.contains("55"):
		result = "danger label should show the value, got '%s'" % panel._danger_label.text
	elif not panel._services_label.text.contains("FIRE 2"):
		result = "services line should count fire units, got '%s'" % panel._services_label.text
	elif not panel._stage_label.text.contains("ON SCENE"):
		result = "stage label should show the stage, got '%s'" % panel._stage_label.text
	panel.free()
	return result


func test_action_result_shows_consequences() -> String:
	var panel := _make_panel()
	panel.show_action_result({
		"ok": true,
		"message": "Action completed: Open water line",
		"danger_delta": -12.0,
		"progress_delta": 0.08,
		"casualties_delta": 0,
	})
	var text := panel._feedback_label.text
	var result := ""
	if not text.contains("danger -12"):
		result = "status should show the danger drop, got '%s'" % text
	elif not text.contains("control +8%"):
		result = "status should show the control gain, got '%s'" % text
	panel.free()
	return result


func test_shift_summary_offers_next_shift() -> String:
	var panel := _make_panel()
	panel.show_shift_summary({
		"day": 2, "resolved": 6, "failed": 1, "earnings": 9500.0,
		"reputation": 88.0, "xp": 500, "rank": "Dispatcher", "goals": [],
	})
	var result := ""
	if not panel.result_visible():
		result = "the shift summary should be visible"
	elif panel._next_button.text != "NEXT SHIFT":
		result = "the shift summary should offer the next shift, got '%s'" % panel._next_button.text
	var emitted := [0]
	panel.next_shift_requested.connect(func() -> void: emitted[0] += 1)
	if result.is_empty():
		panel._next_button.pressed.emit()
		if emitted[0] != 1:
			result = "NEXT SHIFT should emit next_shift_requested"
	panel.free()
	return result


func test_result_card_uses_report_reward() -> String:
	var panel := _make_panel()
	panel.show_result("Apartment fire", {
		"success": true, "score": 120, "response_minutes": 4.0, "casualties": 0,
		"reward": 990.0, "reputation_delta": 3.0,
		"reward_parts": {"coordination": 150.0},
	})
	var text := panel._result_detail.text
	var result := ""
	if not panel.result_visible():
		result = "the result card should be visible"
	elif not text.contains("Reward +$990"):
		result = "the result should use the report reward, got '%s'" % text
	elif not text.contains("coordination +$150"):
		result = "the result should surface the coordination bonus, got '%s'" % text
	elif not text.contains("rep +3"):
		result = "the result should show the reputation change, got '%s'" % text
	panel.free()
	return result
