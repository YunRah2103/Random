extends RefCounted
## Headless tests for the save / load slot menu. SaveMenu is a Control, so each
## test adds it to the running SceneTree root (the runner itself is a SceneTree)
## so `_ready` builds the widgets, then frees it before returning.

const SLOT_A := "test-save-menu-a"
const SLOT_B := "test-save-menu-b"


func test_mode_switching_and_title() -> String:
	var menu := _spawn_menu()
	var result := ""
	if menu.mode() != SaveMenu.MODE_SAVE:
		result = "the menu should start in save mode, got '%s'" % menu.mode()
	elif menu._title_label.text != "SAVE GAME":
		result = "save mode should title the menu 'SAVE GAME', got '%s'" % menu._title_label.text
	elif not menu._new_slot_block.visible:
		result = "the new-slot section should be visible in save mode"
	menu.set_mode("load")
	if result.is_empty() and menu.mode() != SaveMenu.MODE_LOAD:
		result = "set_mode('load') did not switch the mode"
	if result.is_empty() and menu._title_label.text != "LOAD GAME":
		result = "load mode should title the menu 'LOAD GAME', got '%s'" % menu._title_label.text
	if result.is_empty() and menu._new_slot_block.visible:
		result = "the new-slot section should be hidden in load mode"
	menu.set_mode("save")
	if result.is_empty() and menu._title_label.text != "SAVE GAME":
		result = "switching back should restore the save title"
	menu.set_mode("not-a-mode")
	if result.is_empty() and menu.mode() != SaveMenu.MODE_SAVE:
		result = "an unknown mode should be ignored"
	_despawn(menu)
	return result


func test_slot_rows_and_selection() -> String:
	var menu := _spawn_menu()
	menu.set_slots(_slot_rows())
	var result := ""
	if menu._list.get_child_count() != 2:
		result = "expected 2 slot rows, got %d" % menu._list.get_child_count()
	elif menu._rows.size() != 2:
		result = "expected 2 tracked rows, got %d" % menu._rows.size()
	elif not menu._row_action_buttons.has(SLOT_A):
		result = "the row should expose its action button"
	elif (menu._row_action_buttons[SLOT_A] as Button).text != "Save":
		result = "save mode rows should offer a Save button"
	menu.select_slot(SLOT_A)
	if result.is_empty() and menu.selected_slot() != SLOT_A:
		result = "select_slot did not update the selection"
	if result.is_empty():
		var panel := menu._rows[SLOT_A] as PanelContainer
		var style := panel.get_theme_stylebox("panel") as StyleBoxFlat
		if style == null or style.border_color != UiTheme.POLICE:
			result = "the selected row should be outlined with the accent colour"
	menu.set_mode("load")
	if result.is_empty() and (menu._row_action_buttons[SLOT_A] as Button).text != "Load":
		result = "load mode rows should offer a Load button"
	menu.set_mode("save")
	var only_b: Array[Dictionary] = [{"slot": SLOT_B, "saved_at": 1612325100, "summary": "Other"}]
	menu.set_slots(only_b)
	if result.is_empty() and not menu.selected_slot().is_empty():
		result = "removing the selected slot should clear the selection"
	menu.select_slot("")
	if result.is_empty() and not menu.selected_slot().is_empty():
		result = "selecting an empty string should clear the selection"
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.pressed = true
	menu._on_row_gui_input(click, SLOT_B)
	if result.is_empty() and menu.selected_slot() != SLOT_B:
		result = "clicking a row should select its slot"
	_despawn(menu)
	return result


func test_timestamp_formatting() -> String:
	# Non-positive timestamps are empty slots.
	var zero_values: Array[int] = [0, -5]
	for unix in zero_values:
		if SaveMenu.format_timestamp(unix) != "Never":
			return "format_timestamp(%d) should read 'Never'" % unix
	# The Time helpers follow the system timezone, so derive the expected text
	# from the same source to stay timezone independent, and pin the exact UTC
	# value when the machine happens to run in UTC.
	var samples: Array[int] = [1700000000, 1612325100, 86400]
	for unix in samples:
		var parts := Time.get_datetime_dict_from_unix_time(unix)
		var expected := "%04d-%02d-%02d %02d:%02d" % [
			int(parts.get("year", 1970)),
			int(parts.get("month", 1)),
			int(parts.get("day", 1)),
			int(parts.get("hour", 0)),
			int(parts.get("minute", 0)),
		]
		var actual := SaveMenu.format_timestamp(unix)
		if actual != expected:
			return "format_timestamp(%d) = '%s', expected '%s'" % [unix, actual, expected]
		if actual.length() != 16 or not actual.contains("-") or not actual.contains(":"):
			return "format_timestamp(%d) should be 'YYYY-MM-DD HH:MM', got '%s'" % [unix, actual]
	var bias := int(Time.get_time_zone_from_system().get("bias", 0))
	if bias == 0 and SaveMenu.format_timestamp(1700000000) != "2023-11-14 22:13":
		return "in UTC, 1700000000 should format as '2023-11-14 22:13'"
	return ""


func test_new_slot_validation() -> String:
	var menu := _spawn_menu()
	var result := ""
	if not menu._new_slot_save_button.disabled:
		result = "the new-slot Save button should start disabled"
	menu.set_new_slot_name("bad slot")
	if result.is_empty() and not menu._new_slot_save_button.disabled:
		result = "a slot name with a space should keep Save disabled"
	if result.is_empty() and not menu._new_slot_hint.visible:
		result = "an invalid name should show a hint explaining why"
	if result.is_empty() and menu._new_slot_edit.text != "bad slot":
		result = "set_new_slot_name should fill the LineEdit"
	menu.set_new_slot_name("good_slot-1")
	if result.is_empty() and menu._new_slot_save_button.disabled:
		result = "a valid slot name should enable Save"
	menu.refresh()
	if result.is_empty() and menu._new_slot_save_button.disabled:
		result = "refresh should keep a valid name enabled"
	menu.set_new_slot_name("")
	if result.is_empty() and not menu._new_slot_save_button.disabled:
		result = "an empty name should disable Save"
	menu.set_mode("load")
	menu.set_new_slot_name("bad slot")
	if result.is_empty() and menu._new_slot_hint.visible:
		result = "the hint should be hidden outside save mode"
	_despawn(menu)
	return result


func test_empty_state() -> String:
	var menu := _spawn_menu()
	var result := ""
	if not menu._empty_label.visible:
		result = "the empty state should be visible without saves"
	elif menu._empty_label.text != "No saves yet":
		result = "empty state text is '%s', expected 'No saves yet'" % menu._empty_label.text
	menu.set_slots(_slot_rows())
	if result.is_empty() and menu._empty_label.visible:
		result = "the empty state should hide once saves exist"
	var empty: Array[Dictionary] = []
	menu.set_slots(empty)
	if result.is_empty() and not menu._empty_label.visible:
		result = "clearing the saves should bring the empty state back"
	_despawn(menu)
	return result


func test_disabled_rows_need_a_reason() -> String:
	var menu := _spawn_menu()
	var rows: Array[Dictionary] = [
		{"slot": "bad slot", "saved_at": 1700000000, "summary": "Broken"},
		{"slot": SLOT_B, "saved_at": 0, "summary": ""},
	]
	menu.set_slots(rows)
	var result := ""
	var invalid_action := menu._row_action_buttons["bad slot"] as Button
	if invalid_action == null or not invalid_action.disabled:
		result = "an invalid slot name should disable the action"
	elif invalid_action.tooltip_text != "Invalid slot name":
		result = "a disabled action should explain why, got '%s'" % invalid_action.tooltip_text
	var empty_action := menu._row_action_buttons[SLOT_B] as Button
	if result.is_empty() and empty_action.disabled:
		result = "an empty slot should still be saveable in save mode"
	if result.is_empty() and not (menu._row_delete_buttons[SLOT_B] as Button).disabled:
		result = "an empty slot has nothing to delete"
	menu.set_mode("load")
	var load_action := menu._row_action_buttons[SLOT_B] as Button
	if result.is_empty() and not load_action.disabled:
		result = "an empty slot should not be loadable"
	if result.is_empty() and load_action.tooltip_text != "Nothing saved in this slot yet":
		result = "the load button should explain the empty slot, got '%s'" % load_action.tooltip_text
	_despawn(menu)
	return result


func test_signals() -> String:
	var menu := _spawn_menu()
	menu.set_slots(_slot_rows())
	var events: Array[String] = []
	menu.save_requested.connect(func(slot: String) -> void: events.append("save:" + slot))
	menu.load_requested.connect(func(slot: String) -> void: events.append("load:" + slot))
	menu.delete_requested.connect(func(slot: String) -> void: events.append("delete:" + slot))
	menu.close_requested.connect(func() -> void: events.append("close"))

	menu._on_row_action_pressed(SLOT_A)
	menu.set_mode("load")
	menu._on_row_action_pressed(SLOT_A)
	menu._on_row_delete_pressed(SLOT_A)
	menu.set_mode("save")
	menu.set_new_slot_name("new_slot")
	menu._on_new_slot_pressed()
	menu.set_new_slot_name("bad slot")
	menu._on_new_slot_pressed()
	menu._on_close_pressed()

	var result := ""
	var expected: Array[String] = [
		"save:" + SLOT_A,
		"load:" + SLOT_A,
		"delete:" + SLOT_A,
		"save:new_slot",
		"close",
	]
	if events.size() != expected.size():
		result = "expected %d events, got %d: %s" % [expected.size(), events.size(), str(events)]
	else:
		for index in expected.size():
			if events[index] != expected[index]:
				result = "event %d is '%s', expected '%s'" % [index, events[index], expected[index]]
				break
	_despawn(menu)
	return result


func test_slot_rows_from_save_service() -> String:
	var service := SaveService.new()
	service.delete_save(SLOT_A)
	if not service.save_world({"money": 12.0}, SLOT_A):
		return "could not create a save under user://"
	var rows: Array[Dictionary] = [{
		"slot": SLOT_A,
		"saved_at": int(Time.get_unix_time_from_system()),
		"summary": "Money $12",
	}]
	var menu := _spawn_menu()
	menu.set_slots(rows)
	var result := ""
	if not menu._rows.has(SLOT_A):
		result = "the saved slot should appear as a row"
	elif (menu._row_action_buttons[SLOT_A] as Button).disabled:
		result = "a real save should be loadable"
	menu.set_mode("load")
	if result.is_empty() and (menu._row_action_buttons[SLOT_A] as Button).disabled:
		result = "a real save should stay loadable in load mode"
	_despawn(menu)
	service.delete_save(SLOT_A)
	if FileAccess.file_exists(SaveService.slot_path(SLOT_A)):
		return "the test save under user:// was not cleaned up"
	return result


func _spawn_menu() -> SaveMenu:
	var menu := SaveMenu.new()
	var root: Window = (Engine.get_main_loop() as SceneTree).root
	root.add_child(menu)
	return menu


func _despawn(menu: SaveMenu) -> void:
	if menu.get_parent() != null:
		menu.get_parent().remove_child(menu)
	menu.free()


func _slot_rows() -> Array[Dictionary]:
	var rows: Array[Dictionary] = []
	rows.append({"slot": SLOT_A, "saved_at": 1700000000, "summary": "Day 3 - $12,500"})
	rows.append({"slot": SLOT_B, "saved_at": 1612325100, "summary": "Day 1 - $4,000"})
	return rows
