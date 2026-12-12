extends RefCounted
## Tests for the animated incident marker layer.


func test_severity_colors_are_distinct_and_clamped() -> String:
	var one := IncidentLayer.severity_color(1)
	var two := IncidentLayer.severity_color(2)
	var three := IncidentLayer.severity_color(3)
	if one == two or two == three or one == three:
		return "severity colours should differ per level"
	if IncidentLayer.severity_color(0) != one:
		return "severity below 1 should clamp to the first colour"
	if IncidentLayer.severity_color(99) != IncidentLayer.severity_color(4):
		return "severity above 4 should clamp to the last colour"
	return ""


func test_stage_color_falls_back_to_severity() -> String:
	if IncidentLayer.stage_color("on_scene", 1) != IncidentLayer.STAGE_COLORS["on_scene"]:
		return "known stage should use its own colour"
	if IncidentLayer.stage_color("mystery", 2) != IncidentLayer.severity_color(2):
		return "unknown stage should fall back to severity"
	if IncidentLayer.stage_color(" ON_SCENE ", 1) != IncidentLayer.STAGE_COLORS["on_scene"]:
		return "stage lookup should be trimmed and case-insensitive"
	return ""


## Incident kinds map onto the glyph vocabulary, with friendly aliases.
func test_kind_glyph_mapping() -> String:
	for kind in IncidentLayer.KIND_GLYPHS:
		if IncidentLayer.kind_glyph(kind) != kind:
			return "known kind '%s' should map to itself" % kind
	if IncidentLayer.kind_glyph(" COLLISION ") != "collision":
		return "kind lookup should trim and ignore case"
	if IncidentLayer.kind_glyph("accident") != "collision":
		return "accident should alias collision"
	if IncidentLayer.kind_glyph("riot") != "protest":
		return "riot should alias protest"
	if IncidentLayer.kind_glyph("hazmat") != "disaster":
		return "hazmat should alias disaster"
	if IncidentLayer.kind_glyph("shooting") != "crime":
		return "shooting should alias crime"
	if IncidentLayer.kind_glyph("cardiac") != "medical":
		return "cardiac should alias medical"
	if not IncidentLayer.kind_glyph("mystery").is_empty():
		return "unknown kinds should fall back to the generic marker"
	return ""


func test_marker_radius_scales_and_clamps() -> String:
	var mid := IncidentLayer.marker_radius(0.5)
	if not is_equal_approx(mid, IncidentLayer.MARKER_SCREEN_RADIUS / 0.5):
		return "marker radius should be screen radius / zoom, got %f" % mid
	if IncidentLayer.marker_radius(0.00001) != IncidentLayer.MAX_MARKER_RADIUS:
		return "tiny zoom should clamp to max radius"
	if IncidentLayer.marker_radius(100.0) != IncidentLayer.MIN_MARKER_RADIUS:
		return "huge zoom should clamp to min radius"
	if IncidentLayer.marker_radius(0.0) != IncidentLayer.MAX_MARKER_RADIUS:
		return "zero zoom should be treated as tiny"
	return ""


func test_label_font_size_stays_readable() -> String:
	var normal := IncidentLayer.label_font_size(0.5)
	if not is_equal_approx(normal, 26.0):
		return "font should be ~26 world units at zoom 0.5, got %f" % normal
	if IncidentLayer.label_font_size(0.0001) > IncidentLayer.MAX_LABEL_FONT_SIZE:
		return "font should clamp at max"
	if IncidentLayer.label_font_size(1000.0) < IncidentLayer.MIN_LABEL_FONT_SIZE:
		return "font should clamp at min"
	return ""


func test_pulse_alpha_range() -> String:
	var low := 1000.0
	var high := -1000.0
	for step in 64:
		var value := IncidentLayer.pulse_alpha(TAU * float(step) / 64.0)
		low = minf(low, value)
		high = maxf(high, value)
	if low < IncidentLayer.PULSE_MIN_ALPHA - 0.0001:
		return "pulse alpha dipped below the minimum: %f" % low
	if high > IncidentLayer.PULSE_MAX_ALPHA + 0.0001:
		return "pulse alpha exceeded the maximum: %f" % high
	if high - low < 0.2:
		return "pulse should visibly change over a cycle"
	return ""


func test_visible_rows_filters_by_view_rect() -> String:
	var rows: Array[Dictionary] = [
		{"id": 1, "position": Vector2(100, 100)},
		{"id": 2, "position": Vector2(900, 900)},
		{"id": 3, "position": "not-a-vector"},
	]
	var visible := IncidentLayer.visible_rows(rows, Rect2(0, 0, 500, 500))
	if visible.size() != 1 or int(visible[0]["id"]) != 1:
		return "expected only the in-view row, got %s" % str(visible)
	var all := IncidentLayer.visible_rows(rows, Rect2(0, 0, 1000, 1000))
	if all.size() != 2:
		return "malformed positions should be skipped, got %d" % all.size()
	return ""


func test_state_setters_and_animation() -> String:
	var layer := IncidentLayer.new()
	var root: Window = (Engine.get_main_loop() as SceneTree).root
	root.add_child(layer)
	var rows: Array[Dictionary] = [{"id": 5, "position": Vector2(10, 10)}]
	layer.set_incidents(rows)
	layer.set_selected(5)
	layer.set_zoom_level(0.4)
	layer.set_view_rect(Rect2(0, 0, 100, 100))
	if layer.incidents().size() != 1 or layer.selected_id() != 5:
		return "rows and selection should be stored"
	if layer.visible_row_count() != 1:
		return "one row should be visible"
	layer.advance(0.5)
	if layer.pulse_phase() <= 0.0:
		return "advance should move the pulse phase"
	layer.advance(100.0)
	if layer.pulse_phase() < 0.0 or layer.pulse_phase() >= TAU:
		return "pulse phase should wrap into 0..TAU"
	root.remove_child(layer)
	layer.queue_free()
	return ""


## Assignment pips are capped, spaced apart and sit below the marker centre.
func test_assigned_pip_positions() -> String:
	var center := Vector2(200.0, 100.0)
	if not IncidentLayer.assigned_pip_positions(center, 10.0, 0).is_empty():
		return "an unassigned call should have no pips"
	for count in [1, 2, 3, 4]:
		var pips := IncidentLayer.assigned_pip_positions(center, 10.0, count)
		if pips.size() != count:
			return "%d assigned units should draw %d pips, got %d" % [count, count, pips.size()]
		for index in pips.size():
			if pips[index].y < center.y:
				return "pips should sit on the lower arc, got %s" % pips[index]
			for other in range(index + 1, pips.size()):
				if pips[index].distance_to(pips[other]) < 1.0:
					return "assignment pips should not overlap"
	var capped := IncidentLayer.assigned_pip_positions(center, 10.0, 9)
	if capped.size() != IncidentLayer.MAX_ASSIGNED_PIPS:
		return "pips should cap at %d, got %d" % [IncidentLayer.MAX_ASSIGNED_PIPS, capped.size()]
	return ""


func test_stage_labels() -> String:
	if IncidentLayer.stage_label("reported") != "REPORTED":
		return "reported should be labelled REPORTED"
	if IncidentLayer.stage_label("dispatched") != "UNITS EN ROUTE":
		return "dispatched should be labelled UNITS EN ROUTE"
	if IncidentLayer.stage_label("on_scene") != "UNITS ON SCENE":
		return "on_scene should be labelled UNITS ON SCENE"
	if IncidentLayer.stage_label(" ON_SCENE ") != "UNITS ON SCENE":
		return "stage lookup should trim and ignore case"
	if IncidentLayer.stage_label("weird_stage") != "WEIRD_STAGE":
		return "unknown stages should keep an uppercase label"
	if not IncidentLayer.stage_label("").is_empty():
		return "an empty stage should have no label"
	return ""
