extends RefCounted
## Headless tests for the dispatch panel integration.
##
## The panel is a Control, so each test adds it to the running SceneTree root
## (the runner is a SceneTree) to get `_ready` to build the widgets, then frees
## it again. These cover the regression where a simulation-driven rebuild threw
## away the player's unit ticks.

func _rows() -> Array[Dictionary]:
	var rows: Array[Dictionary] = [
		{"id": 1, "name": "Patrol 1", "service": "police"},
		{"id": 2, "name": "Engine 1", "service": "fire"},
		{"id": 3, "name": "Medic 1", "service": "ambulance"},
	]
	return rows


func _make_panel() -> DispatchPanel:
	var panel := DispatchPanel.new()
	var root: Window = (Engine.get_main_loop() as SceneTree).root
	root.add_child(panel)
	return panel


func test_available_units_populate() -> String:
	var panel := _make_panel()
	panel.set_available(_rows())
	if panel._checkboxes.size() != 3:
		panel.free()
		return "expected 3 unit checkboxes, got %d" % panel._checkboxes.size()
	if panel._count_label.text != "3":
		panel.free()
		return "unit count label should show 3, got '%s'" % panel._count_label.text
	panel.free()
	return ""


func test_selection_survives_refresh() -> String:
	var panel := _make_panel()
	panel.set_available(_rows())
	panel.select_unit(2)
	if not panel.selected_unit_ids().has(2):
		panel.free()
		return "select_unit should tick the unit"
	# The simulation rebuilds the list several times per second; the tick must
	# still be there afterwards.
	panel.set_available(_rows())
	if not panel.selected_unit_ids().has(2):
		panel.free()
		return "a refresh must keep the player's unit ticks"
	panel.free()
	return ""


func test_checkbox_toggle_feeds_selection() -> String:
	var panel := _make_panel()
	panel.set_available(_rows())
	var checkbox: CheckBox = panel._checkboxes[1]
	checkbox.button_pressed = true
	if not panel.selected_unit_ids().has(1):
		panel.free()
		return "ticking a checkbox should select the unit"
	checkbox.button_pressed = false
	if panel.selected_unit_ids().has(1):
		panel.free()
		return "unticking a checkbox should deselect the unit"
	panel.free()
	return ""


func test_unavailable_units_are_pruned() -> String:
	var panel := _make_panel()
	panel.set_available(_rows())
	panel.select_unit(3)
	var remaining: Array[Dictionary] = [{"id": 1, "name": "Patrol 1", "service": "police"}]
	panel.set_available(remaining)
	if panel.selected_unit_ids().has(3):
		panel.free()
		return "a unit that left the list must not stay selected"
	panel.free()
	return ""


func test_clear_selection() -> String:
	var panel := _make_panel()
	panel.set_available(_rows())
	panel.select_unit(1)
	panel.select_unit(2)
	panel.clear_selection()
	if not panel.selected_unit_ids().is_empty():
		panel.free()
		return "clear_selection should empty the ticks"
	if not panel._dispatch_button.disabled:
		panel.free()
		return "DISPATCH should be disabled with nothing selected"
	panel.free()
	return ""


func test_dispatch_button_emits_selection() -> String:
	var panel := _make_panel()
	panel.set_incident({"id": 5, "title": "Structure fire", "severity": 3})
	panel.set_available(_rows())
	panel.select_unit(2)
	var emitted: Array[int] = []
	panel.dispatch_requested.connect(func(ids: Array[int]) -> void: emitted.append_array(ids))
	if panel._dispatch_button.disabled:
		panel.free()
		return "DISPATCH should be enabled with a unit ticked"
	panel._dispatch_button.pressed.emit()
	if emitted != [2]:
		panel.free()
		return "DISPATCH should emit the ticked unit ids, got %s" % [emitted]
	panel.free()
	return ""


func test_empty_available_list() -> String:
	var panel := _make_panel()
	var empty: Array[Dictionary] = []
	panel.set_available(empty)
	if not panel._checkboxes.is_empty():
		panel.free()
		return "an empty unit list should have no checkboxes"
	if not panel._dispatch_button.disabled:
		panel.free()
		return "DISPATCH must stay disabled without units"
	panel.free()
	return ""
