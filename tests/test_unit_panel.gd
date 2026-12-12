extends RefCounted
## Headless tests for the unit roster's manual orders (recall).


func _rows() -> Array[Dictionary]:
	var rows: Array[Dictionary] = [
		{"id": 1, "name": "Patrol 1", "service": "police", "state": "en_route", "crew": "2/3", "fatigue": 10.0},
		{"id": 2, "name": "Engine 1", "service": "fire", "state": "idle", "crew": "4/5", "fatigue": 5.0},
	]
	return rows


func _make_panel() -> UnitPanel:
	var panel := UnitPanel.new()
	var root: Window = (Engine.get_main_loop() as SceneTree).root
	root.add_child(panel)
	return panel


func test_recall_is_enabled_only_for_responding_units() -> String:
	var panel := _make_panel()
	panel.set_units(_rows())
	var result := ""
	panel._row_buttons[1].button_pressed = true
	if panel._recall_button.disabled:
		result = "an en-route unit should be recallable"
	var emitted: Array[int] = []
	panel.recall_requested.connect(func(id: int) -> void: emitted.append(id))
	if result.is_empty():
		panel._recall_button.pressed.emit()
		if emitted != [1]:
			result = "RECALL should emit the selected unit id, got %s" % [emitted]
	if result.is_empty():
		panel._row_buttons[2].button_pressed = true
		if not panel._recall_button.disabled:
			result = "an idle unit should not be recallable"
	panel.free()
	return result


func test_rest_is_enabled_for_idle_units_and_toggles_label() -> String:
	var panel := _make_panel()
	panel.set_units(_rows())
	var result := ""
	panel._row_buttons[2].button_pressed = true
	if panel._rest_button.disabled:
		result = "an idle unit should be able to rest"
	var emitted: Array[int] = []
	panel.rest_requested.connect(func(id: int) -> void: emitted.append(id))
	if result.is_empty():
		panel._rest_button.pressed.emit()
		if emitted != [2]:
			result = "REST should emit the selected unit id, got %s" % [emitted]
	if result.is_empty():
		panel._row_buttons[1].button_pressed = true
		if not panel._rest_button.disabled:
			result = "an en-route unit should not be able to rest"
	if result.is_empty():
		panel.set_units([
			{"id": 3, "name": "Medic 1", "service": "ambulance", "state": "resting", "crew": "2/2", "fatigue": 30.0},
		])
		panel._row_buttons[3].button_pressed = true
		if panel._rest_button.text != "WAKE":
			result = "a resting unit should offer WAKE, got '%s'" % panel._rest_button.text
	panel.free()
	return result
