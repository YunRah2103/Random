extends Control
## Game shell: builds the map view, HUD and side panels, owns the Simulation and wires the UI.

const NARROW_WIDTH := 720.0
const WIDE_WIDTH := 1100.0

var _simulation := Simulation.new()
var _city_view: CityView
var _unit_layer: UnitLayer
var _day_night: DayNightLayer
var _traffic_layer: TrafficVisuals
var _hud: Hud
var _incident_panel: IncidentPanel
var _unit_panel: UnitPanel
var _dialogue_panel: DialoguePanel
var _dispatch_panel: DispatchPanel
var _tactical_panel: TacticalPanel

var _wide_layer: Control
var _left_column: Control
var _right_column: VBoxContainer
var _narrow_tabs: TabContainer
var _layout_mode := ""
var _selected_incident_id := -1
var _selected_unit_id := -1
var _incident_rows: Dictionary = {}
var _dialogue_incident_id := -1
var _modes: GameModes = null
var _menu: MainMenu = null
var _city: CityMapData = null
var _autostart := false


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	theme = UiTheme.create()
	_build_ui()
	_connect_simulation()
	resized.connect(_apply_layout)
	_apply_layout()
	_autostart = _has_autostart_arg()
	_load_city()


## `--autostart` on the command line (or `?autostart` in a Web URL) skips the menu.
func _has_autostart_arg() -> bool:
	for arg in OS.get_cmdline_args() + OS.get_cmdline_user_args():
		if str(arg).trim_prefix("-").trim_prefix("-") == "autostart":
			return true
	return false


func _process(delta: float) -> void:
	if _simulation.running:
		_simulation.tick(delta)
		_refresh_clock()
	_update_unit_layer(delta)


func _build_ui() -> void:
	_city_view = CityView.new()
	_city_view.set_anchors_preset(Control.PRESET_FULL_RECT)
	_city_view.city_loaded.connect(_on_city_loaded)
	add_child(_city_view)
	if _city_view.camera != null:
		_day_night = DayNightLayer.new()
		_day_night.name = "DayNightLayer"
		_city_view.camera.add_child(_day_night)
		_traffic_layer = TrafficVisuals.new()
		_traffic_layer.name = "TrafficVisuals"
		_city_view.camera.add_child(_traffic_layer)
		_unit_layer = UnitLayer.new()
		_unit_layer.name = "UnitLayer"
		_city_view.camera.add_child(_unit_layer)

	_wide_layer = Control.new()
	_wide_layer.set_anchors_preset(Control.PRESET_FULL_RECT)
	_wide_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_wide_layer)

	_left_column = Control.new()
	_left_column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_wide_layer.add_child(_left_column)

	_right_column = VBoxContainer.new()
	_right_column.add_theme_constant_override("separation", 8)
	_wide_layer.add_child(_right_column)

	_hud = Hud.new()
	_hud.set_anchors_preset(Control.PRESET_TOP_WIDE)
	_hud.offset_bottom = 56
	add_child(_hud)
	_hud.speed_changed.connect(_on_speed_changed)
	_hud.pause_toggled.connect(_on_pause_toggled)

	_incident_panel = IncidentPanel.new()
	_incident_panel.name = "Calls"
	_incident_panel.incident_selected.connect(_on_incident_selected)

	_unit_panel = UnitPanel.new()
	_unit_panel.name = "Units"
	_unit_panel.unit_selected.connect(_on_unit_selected)

	_dispatch_panel = DispatchPanel.new()
	_dispatch_panel.name = "Dispatch"
	_dispatch_panel.dispatch_requested.connect(_on_dispatch_requested)

	_tactical_panel = TacticalPanel.new()
	_tactical_panel.name = "Tactical"
	_tactical_panel.action_requested.connect(_on_action_requested)

	_dialogue_panel = DialoguePanel.new()
	_dialogue_panel.visible = false
	_dialogue_panel.choice_selected.connect(_on_dialogue_choice)
	add_child(_dialogue_panel)


func _load_city() -> void:
	if not _city_view.load_city(Simulation.CITY_PATH):
		_on_city_loaded(CityMapData.generate_synthetic())


func _on_city_loaded(city: CityMapData) -> void:
	_city = city
	if _day_night != null:
		_day_night.set_city(city)
	if _traffic_layer != null:
		_traffic_layer.set_city(city)
	if not _simulation.setup(city, "normal", 12345, GameModes.new("career", "normal")):
		_hud.set_shift_goal("City loaded, but the road network could not be built", 0.0)
		return
	_refresh_incidents()
	_refresh_units()
	if _autostart:
		_on_start_requested("career", "normal")
	else:
		_show_main_menu()


func _show_main_menu() -> void:
	if _menu != null:
		_menu.queue_free()
	_menu = MainMenu.new()
	if _city != null:
		_menu.set_city_name(_city.display_name)
	_menu.start_requested.connect(_on_start_requested)
	add_child(_menu)


func _on_start_requested(mode: String, difficulty: String) -> void:
	if _city == null:
		return
	_modes = GameModes.new(mode, difficulty)
	if not _simulation.setup(_city, difficulty, 12345, _modes):
		return
	_simulation.start()
	_refresh_shift_goal()
	_refresh_incidents()
	_refresh_units()
	if _menu != null:
		_menu.queue_free()
		_menu = null


func _refresh_shift_goal() -> void:
	if _modes == null or _simulation.career == null:
		return
	var goals: Array = _modes.shift_descriptor().get("goals", [])
	if goals.is_empty():
		_hud.set_shift_goal("Sandbox - free play", 0.0)
		return
	var goal: Dictionary = goals[0]
	var goal_id := str(goal.get("id", ""))
	var target := maxf(1.0, _simulation.career.goal_target(goal_id))
	var progress := _simulation.career.goal_progress(goal_id)
	_hud.set_shift_goal("%s: %d/%d" % [str(goal.get("text", "Shift goal")), int(progress), int(target)], clampf(progress / target, 0.0, 1.0))


func _connect_simulation() -> void:
	_simulation.incident_created.connect(_on_incident_changed)
	_simulation.incident_updated.connect(_on_incident_changed)
	_simulation.incident_closed.connect(_on_incident_closed)
	_simulation.unit_updated.connect(_on_unit_changed)
	_simulation.money_changed.connect(_hud.set_money)
	_simulation.reputation_changed.connect(_hud.set_reputation)


func _refresh_clock() -> void:
	if _simulation.clock:
		_hud.set_clock_text(_simulation.clock.time_string())


func _on_incident_changed(incident: Incident) -> void:
	_incident_rows[incident.id] = _incident_row(incident)
	_refresh_incidents()
	if incident.id == _selected_incident_id:
		_show_incident(incident)


func _on_incident_closed(incident: Incident, _report: Dictionary) -> void:
	_incident_rows.erase(incident.id)
	if _selected_incident_id == incident.id:
		_selected_incident_id = -1
		_dialogue_incident_id = -1
		_dispatch_panel.set_incident({})
		_tactical_panel.set_incident({})
		_tactical_panel.set_actions([])
		_dialogue_panel.visible = false
	_refresh_incidents()
	_refresh_units()
	_refresh_shift_goal()


func _on_unit_changed(_unit: Unit) -> void:
	_refresh_units()


func _on_incident_selected(id: int) -> void:
	_selected_incident_id = id
	_dialogue_incident_id = -1
	if not _simulation.incidents.has(id):
		return
	var incident: Incident = _simulation.incidents[id]
	_show_incident(incident)


func _show_incident(incident: Incident) -> void:
	_dispatch_panel.set_incident({
		"id": incident.id,
		"title": incident.definition.title,
		"severity": incident.severity,
		"services": incident.definition.services,
		"stage": incident.stage,
	})
	var available: Array = []
	for unit_id in _simulation.available_units_for(incident.id):
		if _simulation.units.has(unit_id):
			var unit: Unit = _simulation.units[unit_id]
			available.append({"id": unit.id, "name": unit.unit_name, "service": unit.service})
	_dispatch_panel.set_available(available)
	_tactical_panel.set_incident({
		"id": incident.id,
		"title": incident.definition.title,
		"casualties": incident.casualties,
		"water": int(incident.water_supply),
	})
	_tactical_panel.set_actions(_simulation.tactical_actions_for(incident.id))
	if incident.dialogue != null and not incident.dialogue.is_finished() and _dialogue_incident_id != incident.id:
		var choices: Array = incident.dialogue.choices()
		_dialogue_panel.show_call(incident.dialogue.current_text(), choices)
		_dialogue_panel.visible = true
		_dialogue_incident_id = incident.id


func _on_unit_selected(id: int) -> void:
	_selected_unit_id = id


func _on_dispatch_requested(unit_ids: Array[int]) -> void:
	if _selected_incident_id >= 0:
		_simulation.dispatch_units(_selected_incident_id, unit_ids)
		_refresh_units()


func _on_action_requested(action_id: String) -> void:
	if _selected_incident_id < 0:
		return
	_simulation.perform_tactical_action(_selected_incident_id, action_id)
	_refresh_units()
	if _simulation.incidents.has(_selected_incident_id):
		_show_incident(_simulation.incidents[_selected_incident_id])
	else:
		_selected_incident_id = -1
		_tactical_panel.set_incident({})
		_tactical_panel.set_actions([])


func _update_unit_layer(delta: float) -> void:
	if _unit_layer == null or _city_view == null or _city_view.camera == null:
		return
	var rows: Array[Dictionary] = []
	for unit in _simulation.units.values():
		rows.append({
			"id": unit.id,
			"position": unit.position,
			"service": unit.service,
			"state": unit.state,
			"name": unit.unit_name,
		})
	_unit_layer.set_zoom_level(_city_view.camera.zoom_level())
	_unit_layer.set_view_rect(_city_view.camera.visible_world_rect())
	_unit_layer.set_units(rows)
	_unit_layer.set_selected(_selected_unit_id)
	_unit_layer.advance(delta)
	if _day_night != null and _simulation.clock != null:
		_day_night.set_view_rect(_city_view.camera.visible_world_rect())
		_day_night.set_hour(_simulation.clock.total_minutes / 60.0)
	if _traffic_layer != null:
		_traffic_layer.set_traffic(_simulation.traffic)
		_traffic_layer.set_view_rect(_city_view.camera.visible_world_rect())
		_traffic_layer.advance(delta if _simulation.running else 0.0)


func _on_dialogue_choice(index: int) -> void:
	if _selected_incident_id < 0:
		return
	var node := _simulation.answer_call(_selected_incident_id, index)
	if node.is_empty() or _is_dialogue_finished(_selected_incident_id):
		_dialogue_panel.close_panel()
		_dialogue_panel.visible = false
	else:
		_dialogue_panel.show_call(str(node.get("text", "")), node.get("choices", []))


func _is_dialogue_finished(incident_id: int) -> bool:
	if not _simulation.incidents.has(incident_id):
		return true
	var incident: Incident = _simulation.incidents[incident_id]
	return incident.dialogue == null or incident.dialogue.is_finished()


func _on_speed_changed(speed: float) -> void:
	if _simulation.clock:
		_simulation.clock.set_speed(speed)


func _on_pause_toggled() -> void:
	if _simulation.clock:
		_simulation.clock.toggle_pause()


func _refresh_incidents() -> void:
	var rows: Array[Dictionary] = []
	for row in _incident_rows.values():
		rows.append(row)
	_incident_panel.set_incidents(rows)


func _refresh_units() -> void:
	var rows: Array[Dictionary] = []
	for unit in _simulation.units.values():
		rows.append({
			"id": unit.id,
			"name": unit.unit_name,
			"service": unit.service,
			"state": unit.state,
			"crew": "%d/%d" % [unit.crew, unit.crew_max],
			"fatigue": unit.fatigue,
		})
	_unit_panel.set_units(rows)


func _incident_row(incident: Incident) -> Dictionary:
	return {
		"id": incident.id,
		"title": incident.definition.title,
		"severity": incident.severity,
		"district": _simulation.city.district_at(incident.position) if _simulation.city else "",
		"elapsed": int(incident.elapsed_minutes),
		"services": incident.definition.services,
		"stage": incident.stage,
		"casualties": incident.casualties,
	}


func _apply_layout() -> void:
	var width := size.x
	var mode := "wide"
	if width < NARROW_WIDTH:
		mode = "narrow"
	elif width < WIDE_WIDTH:
		mode = "medium"
	if mode == _layout_mode:
		return
	_layout_mode = mode
	for panel in [_incident_panel, _unit_panel, _dispatch_panel]:
		panel.layout_mode_for_width(width)
	_hud.layout_mode_for_width(width)
	if mode == "narrow":
		_place_in_narrow_tabs()
	else:
		_place_in_columns(mode == "wide")


func _place_in_columns(wide: bool) -> void:
	if _narrow_tabs != null:
		_narrow_tabs.visible = false
	_wide_layer.visible = true
	_left_column.set_anchors_preset(Control.PRESET_LEFT_WIDE)
	_left_column.offset_left = 8
	_left_column.offset_top = 64
	_left_column.offset_bottom = -8
	_left_column.offset_right = 8 + (320.0 if wide else 280.0)
	_right_column.set_anchors_preset(Control.PRESET_RIGHT_WIDE)
	_right_column.offset_left = -(360.0 if wide else 300.0)
	_right_column.offset_right = -8
	_right_column.offset_top = 64
	_right_column.offset_bottom = -8
	_place(_incident_panel, _left_column)
	_place(_unit_panel, _right_column)
	_place(_dispatch_panel, _right_column)
	_place(_tactical_panel, _right_column)
	_unit_panel.custom_minimum_size = Vector2(0, 180)
	_tactical_panel.custom_minimum_size = Vector2(0, 180)


func _place_in_narrow_tabs() -> void:
	_wide_layer.visible = false
	if _narrow_tabs == null:
		_narrow_tabs = TabContainer.new()
		add_child(_narrow_tabs)
		move_child(_narrow_tabs, _dialogue_panel.get_index())
	_narrow_tabs.visible = true
	_narrow_tabs.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	_narrow_tabs.offset_top = -size.y * 0.45
	_place(_incident_panel, _narrow_tabs)
	_place(_unit_panel, _narrow_tabs)
	_place(_dispatch_panel, _narrow_tabs)
	_place(_tactical_panel, _narrow_tabs)


func _place(panel: Control, parent: Control) -> void:
	if panel.get_parent() == parent:
		return
	if panel.get_parent() != null:
		panel.get_parent().remove_child(panel)
	parent.add_child(panel)
