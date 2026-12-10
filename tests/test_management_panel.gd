extends RefCounted
## Headless tests for the headquarters panel. ManagementPanel is a Control, so
## each test adds it to the running SceneTree root (the runner itself is a
## SceneTree) so `_ready` builds the widgets, then frees it before returning.


func test_tab_switching() -> String:
	var panel := _spawn()
	var result := ""
	if panel.selected_tab() != "recruit":
		result = "the recruit tab should be selected by default, got '%s'" % panel.selected_tab()
	panel.open_tab("equipment")
	if result.is_empty() and panel.selected_tab() != "equipment":
		result = "open_tab('equipment') did not switch tabs"
	if result.is_empty() and panel._tabs.current_tab != 1:
		result = "the TabContainer should show the equipment page"
	panel.open_tab("SPECIALISTS")
	if result.is_empty() and panel.selected_tab() != "specialists":
		result = "tab names should be matched case-insensitively"
	panel.open_tab("not-a-tab")
	if result.is_empty() and panel.selected_tab() != "specialists":
		result = "an unknown tab should be ignored"
	if result.is_empty() and panel._tabs.get_tab_title(0) != "Recruit":
		result = "the first tab should be titled Recruit"
	_despawn(panel)
	return result


func test_open_tab_before_ready() -> String:
	var panel := ManagementPanel.new()
	panel.open_tab("training")
	var root: Window = (Engine.get_main_loop() as SceneTree).root
	root.add_child(panel)
	var result := ""
	if panel.selected_tab() != "training":
		result = "a tab opened before _ready should be selected once built, got '%s'" % panel.selected_tab()
	_despawn(panel)
	return result


func test_candidate_rows_render_and_disable() -> String:
	var panel := _spawn()
	panel.set_candidates(_candidates())
	var box: VBoxContainer = panel._rows_boxes["recruit"]
	var result := ""
	if box.get_child_count() != 2:
		result = "expected 2 candidate rows, got %d" % box.get_child_count()
	else:
		var enabled_button := _find_button(box.get_child(0), "HIRE")
		var disabled_button := _find_button(box.get_child(1), "HIRE")
		if enabled_button == null or disabled_button == null:
			result = "candidate rows should expose a Hire button"
		elif enabled_button.disabled:
			result = "the first candidate should be hireable"
		elif not disabled_button.disabled:
			result = "the second candidate should be disabled"
		elif not _has_label(box.get_child(1), "Not enough reputation"):
			result = "a disabled row should show its reason"
		elif not _has_label(box.get_child(0), "SKILL 62"):
			result = "candidate rows should show the skill"
		elif not _has_label(box.get_child(0), "FATIGUE 12%"):
			result = "candidate rows should show the fatigue"
	_despawn(panel)
	return result


func test_other_tabs_use_detail_and_action_label() -> String:
	var panel := _spawn()
	panel.set_equipment(_equipment())
	panel.set_training(_equipment())
	panel.set_specialists(_equipment())
	var result := ""
	for tab_id in ["equipment", "training", "specialists"]:
		var box: VBoxContainer = panel._rows_boxes[tab_id]
		if box.get_child_count() != 1:
			result = "the %s tab should render one row, got %d" % [tab_id, box.get_child_count()]
			break
		if not _has_label(box.get_child(0), "Thermal camera"):
			result = "the %s row should show its label" % tab_id
			break
		if not _has_label(box.get_child(0), "Improves search at night"):
			result = "the %s row should show its detail" % tab_id
			break
	if result.is_empty() and _find_button(panel._rows_boxes["equipment"].get_child(0), "BUY") == null:
		result = "equipment rows should offer a Buy button"
	if result.is_empty() and _find_button(panel._rows_boxes["training"].get_child(0), "TRAIN") == null:
		result = "training rows should offer a Train button"
	_despawn(panel)
	return result


func test_money_and_context_labels() -> String:
	var panel := _spawn()
	panel.set_money(1234567)
	panel.set_context("Central station")
	var result := ""
	if panel._money_label.text != "$1,234,567":
		result = "money label shows '%s', expected '$1,234,567'" % panel._money_label.text
	elif panel._context_label.text != "Central station":
		result = "context label shows '%s'" % panel._context_label.text
	_despawn(panel)

	# Values set before the widget enters the tree must still apply once built.
	var pending := ManagementPanel.new()
	pending.set_money(500)
	pending.set_context("Early context")
	var root: Window = (Engine.get_main_loop() as SceneTree).root
	root.add_child(pending)
	if result.is_empty() and pending._money_label.text != "$500":
		result = "money set before _ready should apply once built"
	if result.is_empty() and pending._context_label.text != "Early context":
		result = "context set before _ready should apply once built"
	_despawn(pending)
	return result


func test_empty_states() -> String:
	var panel := _spawn()
	var expected := {
		"recruit": "No candidates available",
		"equipment": "No equipment available",
		"training": "No training available",
		"specialists": "No specialists available",
	}
	var result := ""
	for tab_id in expected:
		var empty: Label = panel._empty_labels[tab_id]
		if empty == null or not empty.visible:
			result = "the %s tab should show its empty state" % tab_id
			break
		if empty.text != str(expected[tab_id]):
			result = "the %s empty state reads '%s'" % [tab_id, empty.text]
			break
	panel.set_candidates(_candidates())
	if result.is_empty() and panel._empty_labels["recruit"].visible:
		result = "the recruit empty state should hide once rows exist"
	var none: Array[Dictionary] = []
	panel.set_candidates(none)
	if result.is_empty() and not panel._empty_labels["recruit"].visible:
		result = "the recruit empty state should return when rows are cleared"
	_despawn(panel)
	return result


func test_purchase_signal_emission() -> String:
	var panel := _spawn()
	panel.set_candidates(_candidates())
	panel.set_equipment(_equipment())
	var captured: Array[Dictionary] = []
	panel.purchase_requested.connect(func(category: String, id: String) -> void:
		captured.append({"category": category, "id": id})
	)
	panel._on_purchase_pressed("recruit", "r1")
	var result := ""
	if captured.size() != 1:
		result = "an enabled hire should emit purchase_requested"
	elif str(captured[0]["category"]) != "recruit" or str(captured[0]["id"]) != "r1":
		result = "unexpected purchase payload %s" % str(captured[0])
	panel._on_purchase_pressed("recruit", "r2")
	if result.is_empty() and captured.size() != 1:
		result = "a disabled candidate must not emit purchase_requested"
	panel._on_purchase_pressed("equipment", "e1")
	if result.is_empty() and (captured.size() != 2 or str(captured[1]["category"]) != "equipment"):
		result = "equipment purchases should use the equipment category"
	panel._on_purchase_pressed("equipment", "missing")
	if result.is_empty() and captured.size() != 2:
		result = "an unknown id must not emit purchase_requested"
	_despawn(panel)
	return result


func test_close_signal() -> String:
	var panel := _spawn()
	var closed := [0]
	panel.close_requested.connect(func() -> void: closed[0] += 1)
	panel._on_close_pressed()
	var result := ""
	if closed[0] != 1:
		result = "the Close handler should emit close_requested once"
	_despawn(panel)
	return result


func test_layout_modes() -> String:
	var panel := _spawn()
	panel.set_candidates(_candidates())
	var result := ""
	if panel.layout_mode_for_width(1280.0) != "wide":
		result = "1280 px should be wide"
	elif panel.layout_mode_for_width(900.0) != "medium":
		result = "900 px should be medium"
	elif panel.layout_mode_for_width(480.0) != "narrow":
		result = "480 px should be narrow"
	panel.size = Vector2(480.0, 720.0)
	panel._on_resized()
	if result.is_empty() and panel.current_layout_mode() != "narrow":
		result = "resizing to 480 px should switch the panel to the narrow layout"
	if result.is_empty():
		var box: VBoxContainer = panel._rows_boxes["recruit"]
		if box.get_child_count() != _candidates().size():
			result = "the recruit tab lost rows after resizing (%d of %d)" % [box.get_child_count(), _candidates().size()]
		else:
			var button := _find_button(box.get_child(0), "HIRE")
			if button == null or button.custom_minimum_size.y < UiPanel.MIN_TOUCH_SIZE:
				result = "narrow rows should keep 44 px touch targets"
	_despawn(panel)
	return result


# --- Helpers ----------------------------------------------------------------


func _spawn() -> ManagementPanel:
	var panel := ManagementPanel.new()
	var root: Window = (Engine.get_main_loop() as SceneTree).root
	root.add_child(panel)
	return panel


func _despawn(panel: ManagementPanel) -> void:
	if panel.get_parent() != null:
		panel.get_parent().remove_child(panel)
	panel.free()


func _find_button(node: Node, text: String) -> Button:
	if node is Button and (node as Button).text == text:
		return node as Button
	for child in node.get_children():
		var found := _find_button(child, text)
		if found != null:
			return found
	return null


func _has_label(node: Node, needle: String) -> bool:
	if node is Label and (node as Label).text.contains(needle):
		return true
	for child in node.get_children():
		if _has_label(child, needle):
			return true
	return false


func _candidates() -> Array[Dictionary]:
	var rows: Array[Dictionary] = []
	rows.append({
		"id": "r1",
		"name": "Ada Klein",
		"service": "police",
		"role": "Patrol officer",
		"skill": 62,
		"fatigue": 12,
		"cost": 450,
		"enabled": true,
		"reason": "",
	})
	rows.append({
		"id": "r2",
		"name": "Ben Osei",
		"service": "fire",
		"role": "Firefighter",
		"skill": 40,
		"fatigue": 55,
		"cost": 700,
		"enabled": false,
		"reason": "Not enough reputation",
	})
	return rows


func _equipment() -> Array[Dictionary]:
	var rows: Array[Dictionary] = []
	rows.append({
		"id": "e1",
		"label": "Thermal camera",
		"detail": "Improves search at night",
		"cost": 300,
		"enabled": true,
		"reason": "",
	})
	return rows
