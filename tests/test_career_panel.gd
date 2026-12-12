extends RefCounted
## Headless tests for the career panel. CareerPanel is a Control, so each test
## adds it to the running SceneTree root (the runner itself is a SceneTree) so
## `_ready` builds the widgets, then frees it before returning.


func test_rank_ladder_matches_career_ranks() -> String:
	var panel := _spawn()
	var result := ""
	var rows := panel._rank_rows_box.get_child_count()
	if rows != Career.RANKS.size():
		result = "expected %d rank rows, got %d" % [Career.RANKS.size(), rows]
	elif not _has_label(panel._rank_rows_box, str(Career.RANKS[0]["title"])):
		result = "the ladder should show the first rank title"
	elif not _has_label(panel._rank_rows_box, "%d XP" % int(Career.RANKS[1]["xp"])):
		result = "the ladder should show each rank's XP requirement"
	elif not _has_label(panel._rank_rows_box, "Unlocks Ambulance"):
		result = "the ladder should list the services a rank unlocks"
	elif _count_labels(panel._rank_rows_box, "CURRENT") != 1:
		result = "exactly one rank should be marked CURRENT"
	_despawn(panel)
	return result


func test_xp_bar_clamps() -> String:
	var panel := _spawn()
	panel.set_career_summary({
		"rank_title": "Trainee Dispatcher", "xp": 125, "next_rank_xp": 250, "money": 1000,
	})
	var result := ""
	if not is_equal_approx(panel._xp_bar.value, 50.0):
		result = "125 of 250 XP should fill half the bar, got %f" % panel._xp_bar.value
	panel.set_career_summary({
		"rank_title": "Trainee Dispatcher", "xp": 9999, "next_rank_xp": 250, "money": 1000,
	})
	if result.is_empty() and not is_equal_approx(panel._xp_bar.value, 100.0):
		result = "XP above the next rank should clamp to a full bar"
	panel.set_career_summary({
		"rank_title": "Trainee Dispatcher", "xp": -50, "next_rank_xp": 250, "money": 1000,
	})
	if result.is_empty() and not is_equal_approx(panel._xp_bar.value, 0.0):
		result = "negative XP should clamp to an empty bar"
	panel.set_career_summary({
		"rank_title": "Dispatch Chief", "xp": 2500, "next_rank_xp": 0, "money": 1000,
	})
	if result.is_empty() and not is_equal_approx(panel._xp_bar.value, 100.0):
		result = "the highest rank should show a full bar"
	# Progress is measured from the current rank's floor, like Career.rank_progress().
	panel.set_career_summary({
		"rank_title": "Dispatcher", "xp": 500, "next_rank_xp": 750, "money": 1000,
	})
	if result.is_empty() and not is_equal_approx(panel._xp_bar.value, 50.0):
		result = "500 XP between 250 and 750 should fill half the bar, got %f" % panel._xp_bar.value
	_despawn(panel)
	return result


func test_header_summary() -> String:
	var panel := _spawn()
	panel.set_career_summary({
		"rank_title": "Shift Supervisor", "xp": 800, "next_rank_xp": 2000, "money": 1234567,
	})
	var result := ""
	if panel._rank_label.text != "Shift Supervisor":
		result = "rank label shows '%s'" % panel._rank_label.text
	elif panel._money_label.text != "$1,234,567":
		result = "money label shows '%s', expected '$1,234,567'" % panel._money_label.text
	elif not panel._xp_label.text.contains("800") or not panel._xp_label.text.contains("2000"):
		result = "XP label should show current and next rank XP, got '%s'" % panel._xp_label.text
	elif panel._current_rank_index() != 2:
		result = "Shift Supervisor should be rank index 2, got %d" % panel._current_rank_index()
	elif _count_labels(panel._rank_rows_box, "CURRENT") != 1:
		result = "the current rank should be highlighted exactly once"
	_despawn(panel)

	# Values set before the widget enters the tree must still apply once built.
	var pending := CareerPanel.new()
	pending.set_career_summary({
		"rank_title": "Dispatcher", "xp": 250, "next_rank_xp": 750, "money": 500,
	})
	var root: Window = (Engine.get_main_loop() as SceneTree).root
	root.add_child(pending)
	if result.is_empty() and pending._rank_label.text != "Dispatcher":
		result = "a summary set before _ready should apply once built"
	if result.is_empty() and pending._money_label.text != "$500":
		result = "money set before _ready should apply once built"
	_despawn(pending)
	return result


func test_purchase_rows_render_enabled_and_disabled() -> String:
	var panel := _spawn()
	panel.set_stations(_stations())
	panel.set_vehicles(_vehicles())
	var result := ""
	var station_box: VBoxContainer = panel._rows_boxes["station"]
	if station_box.get_child_count() != 2:
		result = "expected 2 station rows, got %d" % station_box.get_child_count()
	else:
		var enabled_button := _find_button(station_box.get_child(0), "BUY")
		var disabled_button := _find_button(station_box.get_child(1), "BUY")
		if enabled_button == null or disabled_button == null:
			result = "station rows should expose a Buy button"
		elif enabled_button.disabled:
			result = "the first station should be purchasable"
		elif not disabled_button.disabled:
			result = "the second station should be disabled"
		elif not _has_label(station_box.get_child(1), "Not enough money"):
			result = "a disabled row should show its reason"
		elif not _has_label(station_box.get_child(0), "Central station"):
			result = "station rows should show their label"
		elif not _has_label(station_box.get_child(0), "Police station in Mitte"):
			result = "station rows should show their detail"
		elif not _has_label(station_box.get_child(0), "$8,000"):
			result = "station rows should show their formatted cost"
	var vehicle_box: VBoxContainer = panel._rows_boxes["vehicle"]
	if result.is_empty() and vehicle_box.get_child_count() != 1:
		result = "expected 1 vehicle row, got %d" % vehicle_box.get_child_count()
	if result.is_empty():
		var vehicle_button := _find_button(vehicle_box.get_child(0), "BUY")
		if vehicle_button == null or vehicle_button.disabled:
			result = "the vehicle row should offer an enabled Buy button"
	_despawn(panel)
	return result


func test_purchase_signals_emit_kind_and_id() -> String:
	var panel := _spawn()
	panel.set_stations(_stations())
	panel.set_vehicles(_vehicles())
	panel.set_regions(_regions())
	var captured: Array[Dictionary] = []
	panel.purchase_requested.connect(func(kind: String, id: String) -> void:
		captured.append({"kind": kind, "id": id})
	)
	var result := ""
	panel._on_purchase_pressed("station", "s1")
	if captured.size() != 1:
		result = "an enabled station purchase should emit purchase_requested"
	elif str(captured[0]["kind"]) != "station" or str(captured[0]["id"]) != "s1":
		result = "unexpected station payload %s" % str(captured[0])
	panel._on_purchase_pressed("station", "s2")
	if result.is_empty() and captured.size() != 1:
		result = "a disabled station must not emit purchase_requested"
	panel._on_purchase_pressed("vehicle", "v1")
	if result.is_empty() and (captured.size() != 2 or str(captured[1]["kind"]) != "vehicle"):
		result = "vehicle purchases should use the vehicle kind"
	panel._on_purchase_pressed("region", "r1")
	if result.is_empty() and (captured.size() != 3 or str(captured[2]["kind"]) != "region"):
		result = "region unlocks should use the region kind"
	panel._on_purchase_pressed("region", "r2")
	if result.is_empty() and captured.size() != 3:
		result = "a disabled region must not emit purchase_requested"
	panel._on_purchase_pressed("station", "missing")
	if result.is_empty() and captured.size() != 3:
		result = "an unknown id must not emit purchase_requested"
	_despawn(panel)
	return result


func test_region_rows_and_unlock_action() -> String:
	var panel := _spawn()
	panel.set_regions(_regions())
	var box: VBoxContainer = panel._rows_boxes["region"]
	var result := ""
	if box.get_child_count() != 2:
		result = "expected 2 region rows, got %d" % box.get_child_count()
	else:
		var unlock := _find_button(box.get_child(0), "UNLOCK")
		var locked := _find_button(box.get_child(1), "UNLOCK")
		if unlock == null or locked == null:
			result = "region rows should offer an Unlock button"
		elif unlock.disabled:
			result = "the first region should be unlockable"
		elif not locked.disabled:
			result = "the second region should be locked"
		elif not _has_label(box.get_child(1), "Rank too low"):
			result = "a locked region should show its reason"
		elif not _has_label(box.get_child(0), "Pankow"):
			result = "region rows should show their label"
	_despawn(panel)
	return result


func test_empty_states() -> String:
	var panel := _spawn()
	var result := ""
	for kind in ["station", "vehicle", "region"]:
		var empty: Label = panel._empty_labels[kind]
		if empty == null or not empty.visible:
			result = "the %s section should show its empty state" % kind
			break
	panel.set_stations(_stations())
	if result.is_empty() and panel._empty_labels["station"].visible:
		result = "the station empty state should hide once rows exist"
	var none: Array[Dictionary] = []
	panel.set_stations(none)
	if result.is_empty() and not panel._empty_labels["station"].visible:
		result = "the station empty state should return when rows are cleared"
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
	elif panel._close_button.text != "CLOSE":
		result = "the header should expose a Close button"
	_despawn(panel)
	return result


func test_layout_modes() -> String:
	var panel := _spawn()
	panel.set_stations(_stations())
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
		var button := _find_button(panel._rows_boxes["station"].get_child(0), "BUY")
		if button == null or button.custom_minimum_size.y < UiPanel.MIN_TOUCH_SIZE:
			result = "narrow rows should keep 44 px touch targets"
	panel.size = Vector2(1280.0, 720.0)
	panel._on_resized()
	if result.is_empty() and panel.current_layout_mode() != "wide":
		result = "resizing to 1280 px should switch back to the wide layout"
	if result.is_empty():
		var wide_button := _find_button(panel._rows_boxes["station"].get_child(0), "BUY")
		if wide_button == null or wide_button.custom_minimum_size.y != CareerPanel.ROW_ACTION_HEIGHT:
			result = "wide rows should use the compact action height"
		if panel._rank_rows_box.get_child_count() != Career.RANKS.size():
			result = "the rank ladder should survive layout changes"
	_despawn(panel)
	return result


func test_personnel_button_opens_headquarters() -> String:
	var panel := _spawn()
	var result := ""
	if _find_button(panel, "PERSONNEL") == null:
		result = "the fleet screen should offer a PERSONNEL action"
	else:
		var fired := [false]
		panel.personnel_requested.connect(func() -> void: fired[0] = true)
		panel._on_personnel_pressed()
		if not fired[0]:
			result = "PERSONNEL should emit personnel_requested"
	_despawn(panel)
	return result


# --- Helpers ----------------------------------------------------------------


func _spawn() -> CareerPanel:
	var panel := CareerPanel.new()
	var root: Window = (Engine.get_main_loop() as SceneTree).root
	root.add_child(panel)
	return panel


func _despawn(panel: CareerPanel) -> void:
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


func _count_labels(node: Node, needle: String) -> int:
	var count := 0
	if node is Label and (node as Label).text == needle:
		count += 1
	for child in node.get_children():
		count += _count_labels(child, needle)
	return count


func _stations() -> Array[Dictionary]:
	var rows: Array[Dictionary] = []
	rows.append({
		"id": "s1",
		"label": "Central station",
		"detail": "Police station in Mitte",
		"cost": 8000,
		"enabled": true,
		"reason": "",
	})
	rows.append({
		"id": "s2",
		"label": "River fire station",
		"detail": "Fire station across the river",
		"cost": 12000,
		"enabled": false,
		"reason": "Not enough money",
	})
	return rows


func _vehicles() -> Array[Dictionary]:
	var rows: Array[Dictionary] = []
	rows.append({
		"id": "v1",
		"label": "Ambulance",
		"detail": "Fast response unit",
		"cost": 4500,
		"enabled": true,
		"reason": "",
	})
	return rows


func _regions() -> Array[Dictionary]:
	var rows: Array[Dictionary] = []
	rows.append({
		"id": "r1",
		"label": "Pankow",
		"detail": "New district in the north",
		"cost": 20000,
		"enabled": true,
		"reason": "",
	})
	rows.append({
		"id": "r2",
		"label": "Spandau",
		"detail": "Far west district",
		"cost": 35000,
		"enabled": false,
		"reason": "Rank too low",
	})
	return rows
