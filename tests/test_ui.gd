extends RefCounted
## Unit tests for the UI module: responsive thresholds, formatting helpers and list logic.
## Widgets are instantiated but never added to the scene tree, so the tests stay headless.

func test_layout_mode_thresholds() -> String:
	var panel := UiPanel.new()
	var cases: Array[Array] = [
		[1200.0, "wide"],
		[1100.0, "wide"],
		[1099.0, "medium"],
		[720.0, "medium"],
		[719.0, "narrow"],
		[0.0, "narrow"]
	]
	for entry in cases:
		var width: float = entry[0]
		var expected: String = entry[1]
		var actual := panel.layout_mode_for_width(width)
		if actual != expected:
			panel.free()
			return "%.0f px should be '%s', got '%s'" % [width, expected, actual]
	panel.free()
	return ""


func test_panels_expose_layout_mode() -> String:
	var panels: Array[UiPanel] = [
		Hud.new(),
		IncidentPanel.new(),
		UnitPanel.new(),
		DialoguePanel.new(),
		DispatchPanel.new()
	]
	for panel in panels:
		var wide := panel.layout_mode_for_width(1280.0)
		var medium := panel.layout_mode_for_width(900.0)
		var narrow := panel.layout_mode_for_width(480.0)
		if wide != "wide" or medium != "medium" or narrow != "narrow":
			panel.free()
			return "a panel did not report wide/medium/narrow correctly"
		panel.free()
	return ""


func test_theme_covers_core_controls() -> String:
	var theme := UiTheme.create()
	var checks: Dictionary = {
		"Button": ["normal", "hover", "pressed", "focus"],
		"Panel": ["panel"],
		"PanelContainer": ["panel"],
		"LineEdit": ["normal", "focus"],
		"CheckBox": ["normal", "hover", "pressed", "focus"],
		"TabContainer": ["panel", "tab_selected", "tab_unselected"],
		"ProgressBar": ["background", "fill"],
		"ScrollContainer": ["panel"]
	}
	for type_name in checks:
		var items: Array = checks[type_name]
		for item in items:
			if not theme.has_stylebox(str(item), str(type_name)):
				return "theme is missing stylebox '%s' for %s" % [item, type_name]
	if theme.default_font_size <= 0:
		return "theme should define a positive default font size"
	return ""


func test_money_formatting() -> String:
	var cases: Array[Array] = [
		[0, "$0"],
		[999, "$999"],
		[1000, "$1,000"],
		[1234567, "$1,234,567"],
		[-4200, "-$4,200"]
	]
	for entry in cases:
		var value: int = entry[0]
		var expected: String = entry[1]
		var actual := Hud.format_money(value)
		if actual != expected:
			return "format_money(%d) = '%s', expected '%s'" % [value, actual, expected]
	return ""


func test_clock_formatting() -> String:
	if Hud.format_clock(2, 7, 5) != "DAY 2  07:05":
		return "unexpected clock text '%s'" % Hud.format_clock(2, 7, 5)
	if Hud.format_clock(10, 23, 59) != "DAY 10  23:59":
		return "clock should zero-pad hours and minutes"
	if Hud.format_speed(0.0) != "PAUSED":
		return "zero speed should read as paused"
	if Hud.format_speed(4.0) != "4x":
		return "speed 4 should read as '4x'"
	return ""


func test_incident_filtering() -> String:
	var rows := _incident_rows()
	var mitte := IncidentPanel.filter_incidents(rows, "mitte")
	if mitte.size() != 2:
		return "expected 2 Mitte rows, got %d" % mitte.size()
	var reported := IncidentPanel.filter_incidents(rows, "", "reported")
	if reported.size() != 2:
		return "expected 2 reported rows, got %d" % reported.size()
	var fire := IncidentPanel.filter_incidents(rows, "fire")
	if fire.size() != 1 or int(fire[0].get("id", 0)) != 1:
		return "query should match the required services"
	if IncidentPanel.filter_incidents(rows, "", "all").size() != 4:
		return "stage 'all' should not filter anything"
	if not IncidentPanel.filter_incidents(rows, "no-such-thing").is_empty():
		return "unknown query should return no rows"
	return ""


func test_incident_sorting() -> String:
	var rows := _incident_rows()
	var sorted := IncidentPanel.sort_incidents(rows)
	if int(sorted[0].get("id", 0)) != 3:
		return "highest severity should be first"
	if int(sorted[1].get("id", 0)) != 1:
		return "severity 4 should come second"
	if int(rows[0].get("id", 0)) != 1:
		return "sorting must not mutate the input"
	var by_elapsed := IncidentPanel.sort_incidents(rows, "elapsed")
	if int(by_elapsed[0].get("id", 0)) != 1:
		return "longest elapsed incident should be first"
	var by_title := IncidentPanel.sort_incidents(rows, "title")
	if str(by_title[0].get("title", "")) != "Bank alarm":
		return "title sort should be alphabetical"
	if IncidentPanel.format_elapsed(65) != "1h 05m":
		return "elapsed formatting should roll minutes into hours"
	if IncidentPanel.format_elapsed("01:30") != "1h 30m":
		return "elapsed strings should parse clock notation"
	return ""


func test_unit_service_filtering() -> String:
	var rows: Array[Dictionary] = [
		{"id": 1, "service": "police"},
		{"id": 2, "service": "fire"},
		{"id": 3, "service": "ambulance"},
		{"id": 4, "service": "Police"}
	]
	if UnitPanel.filter_units(rows, "all").size() != 4:
		return "'all' should return every unit"
	if UnitPanel.filter_units(rows, "").size() != 4:
		return "an empty filter should return every unit"
	var police := UnitPanel.filter_units(rows, "police")
	if police.size() != 2:
		return "service matching should be case-insensitive, got %d police units" % police.size()
	var fire := UnitPanel.filter_units(rows, "fire")
	if fire.size() != 1 or int(fire[0].get("id", 0)) != 2:
		return "expected exactly unit 2 for fire"
	if UnitPanel.filter_units(rows, "ambulance").size() != 1:
		return "expected one ambulance unit"
	if not UnitPanel.filter_units(rows, "hazmat").is_empty():
		return "unknown service should return no units"
	return ""


func _incident_rows() -> Array[Dictionary]:
	var rows: Array[Dictionary] = []
	rows.append({
		"id": 1,
		"title": "Kitchen fire",
		"severity": 4,
		"district": "Mitte",
		"elapsed": 12,
		"services": ["fire", "ambulance"],
		"stage": "reported"
	})
	rows.append({
		"id": 2,
		"title": "Traffic collision",
		"severity": 2,
		"district": "Kreuzberg",
		"elapsed": 5,
		"services": ["police", "ambulance"],
		"stage": "dispatched"
	})
	rows.append({
		"id": 3,
		"title": "Bank alarm",
		"severity": 5,
		"district": "Mitte",
		"elapsed": 3,
		"services": ["police"],
		"stage": "reported"
	})
	rows.append({
		"id": 4,
		"title": "Fainting",
		"severity": 2,
		"district": "Pankow",
		"elapsed": 8,
		"services": ["ambulance"],
		"stage": "on_scene"
	})
	return rows
