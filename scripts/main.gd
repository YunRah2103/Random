extends Control
## Game shell: builds the map view, HUD and side panels, owns the Simulation and wires the UI.

var _simulation := Simulation.new()
var _city_view: CityView
var _unit_layer: UnitLayer
var _incident_layer: IncidentLayer
var _station_layer: StationLayer
var _day_night: DayNightLayer
var _traffic_layer: TrafficVisuals
var _weather_layer: WeatherLayer
var _route_layer: RouteLayer
var _hud: Hud
var _incident_panel: IncidentPanel
var _unit_panel: UnitPanel
var _dialogue_panel: DialoguePanel
var _dispatch_panel: DispatchPanel
var _tactical_panel: TacticalPanel
var _management_panel: ManagementPanel
var _hq_button: Button
var _management_service := "police"
var _management_unit_id := -1
var _management_station_id := -1
## True while Headquarters was opened from the fleet screen, so closing it
## returns the player to the fleet instead of dropping them on the map.
var _management_return_to_fleet := false
var _save_menu: SaveMenu
var _save_button: Button
var _save_service := SaveService.new()
var _career_panel: CareerPanel
var _tutorial: TutorialPanel
var _touch_controls: TouchControls
var _more_tab: VBoxContainer
var _toasts: ToastFeed

var _wide_layer: Control
var _left_column: Control
var _right_column: VBoxContainer
var _narrow_tabs: TabContainer
var _layout_mode := ""
var _stacked := false
var _selected_incident_id := -1
var _selected_unit_id := -1
var _incident_rows: Dictionary = {}
## On-scene unit count per incident, used to announce the first arrival.
var _scene_counts: Dictionary = {}
## Last drawn state per unit, used to announce a completed hospital transport.
var _unit_states: Dictionary = {}
var _dialogue_incident_id := -1
var _modes: GameModes = null
var _menu: MainMenu = null
var _city: CityMapData = null
var _autostart := false
var _pending_start: Dictionary = {}
var _unlocked_regions: Dictionary = {}
var _audio: AudioManager = null
var _audio_levels: Array[float] = [1.0, 0.5, 0.0]
var _audio_level_index := 0
var _audio_button: Button = null
var _hud_audio_button: Button = null
var _hud_guide_button: Button = null
var _siren_active := false
var _alarmed: Dictionary = {}
## Simulation signals fire many times per second; panels are rebuilt at most
## this often so checkbox ticks, scroll position and touches survive.
const UI_REFRESH_INTERVAL := 0.35
var _ui_refresh_accum := 0.0
var _ui_dirty := false
## Clock pause state remembered while the save menu covers the shift.
var _save_menu_pause_before := false
var _command_bar: PanelContainer
var _command_label: Label
var _answer_button: Button
var _clear_button: Button
var _unit_display_positions: Dictionary = {}
var _unit_refresh_pending := false
var _drawer_open := false
var _drawer_button: Button
var _locate_button: Button


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	theme = UiTheme.create()
	_audio = AudioManager.new()
	add_child(_audio)
	_build_ui()
	_connect_simulation()
	resized.connect(_apply_layout)
	_apply_content_scale()
	get_window().size_changed.connect(_apply_content_scale)
	_apply_layout()
	_autostart = _has_autostart_arg()
	_load_city()


## `--autostart` on the command line (or `?autostart` in a Web URL) skips the menu.
func _has_autostart_arg() -> bool:
	for arg in OS.get_cmdline_args() + OS.get_cmdline_user_args():
		if str(arg).trim_prefix("-").trim_prefix("-") == "autostart":
			return true
	return false


## GPU adapter name when the rendering server exposes it, "" otherwise.
func _video_adapter_name() -> String:
	if RenderingServer.has_method("get_video_adapter_name"):
		return str(RenderingServer.call("get_video_adapter_name"))
	return ""


func _process(delta: float) -> void:
	if _simulation.running:
		_simulation.tick(delta)
		_refresh_clock()
		_update_siren()
	_update_unit_layer(_visual_delta(delta))
	if _toasts != null:
		_toasts.advance(delta)
	if _ui_dirty:
		_ui_refresh_accum -= delta
		if _ui_refresh_accum <= 0.0:
			_ui_refresh_accum = UI_REFRESH_INTERVAL
			_ui_dirty = false
			_refresh_incidents()
			if _unit_refresh_pending:
				_unit_refresh_pending = false
				_refresh_units()
			_refresh_command_bar()
			if _selected_incident_id >= 0 and _simulation.incidents.has(_selected_incident_id):
				_show_incident(_simulation.incidents[_selected_incident_id])


## Animation time for map layers: frozen while the shift is paused or not running.
func _visual_delta(delta: float) -> float:
	if not _simulation.running:
		return 0.0
	if _simulation.clock != null and _simulation.clock.paused:
		return 0.0
	return delta


func _update_siren() -> void:
	if _audio == null:
		return
	var responding := false
	for unit in _simulation.units.values():
		if unit.state == "en_route" or unit.state == "on_scene":
			responding = true
			break
	if responding and not _siren_active:
		_audio.play("siren_loop")
		_siren_active = true
	elif not responding and _siren_active:
		_audio.stop("siren_loop")
		_siren_active = false


func _build_ui() -> void:
	_city_view = CityView.new()
	_city_view.set_anchors_preset(Control.PRESET_FULL_RECT)
	_city_view.city_loaded.connect(_on_city_loaded)
	add_child(_city_view)
	# High quality costs one extra bake, not extra draw calls: outlines and
	# casing are merged into the same meshes. Software rasterisers get normal
	# quality instead because the extra triangle fill is their bottleneck.
	_city_view.set_quality(MapRenderer.quality_for_adapter(_video_adapter_name()))
	if _city_view.camera != null:
		_day_night = DayNightLayer.new()
		_day_night.name = "DayNightLayer"
		_city_view.camera.add_child(_day_night)
		_traffic_layer = TrafficVisuals.new()
		_traffic_layer.name = "TrafficVisuals"
		_city_view.camera.add_child(_traffic_layer)
		_weather_layer = WeatherLayer.new()
		_weather_layer.name = "WeatherLayer"
		_city_view.camera.add_child(_weather_layer)
		_route_layer = RouteLayer.new()
		_route_layer.name = "RouteLayer"
		_city_view.camera.add_child(_route_layer)
		_station_layer = StationLayer.new()
		_station_layer.name = "StationLayer"
		_city_view.camera.add_child(_station_layer)
		_incident_layer = IncidentLayer.new()
		_incident_layer.name = "IncidentLayer"
		_city_view.camera.add_child(_incident_layer)
		_unit_layer = UnitLayer.new()
		_unit_layer.name = "UnitLayer"
		_city_view.camera.add_child(_unit_layer)
		_city_view.camera.tapped.connect(_on_map_tapped)
		_city_view.camera.unit_at = _map_unit_at
		_city_view.camera.drag_unit_at = _map_drag_unit_at
		_city_view.camera.unit_dropped.connect(_on_unit_dropped)
		_city_view.camera.long_pressed.connect(_on_map_tapped)

	_wide_layer = Control.new()
	_wide_layer.set_anchors_preset(Control.PRESET_FULL_RECT)
	_wide_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_wide_layer)

	_left_column = VBoxContainer.new()
	_left_column.add_theme_constant_override("separation", 8)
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

	_touch_controls = TouchControls.new()
	add_child(_touch_controls)
	_touch_controls.set_touch_enabled(DisplayServer.is_touchscreen_available())
	_touch_controls.zoom_in.connect(_on_touch_zoom.bind(1.25))
	_touch_controls.zoom_out.connect(_on_touch_zoom.bind(0.8))
	_touch_controls.centre_requested.connect(_on_touch_centre)
	_touch_controls.pause_toggled.connect(_on_touch_pause)
	_touch_controls.dispatch_requested.connect(_on_touch_dispatch)
	_touch_controls.set_dispatch_available(false)

	_toasts = ToastFeed.new()
	add_child(_toasts)

	_incident_panel = IncidentPanel.new()
	_incident_panel.name = "Calls"
	_incident_panel.incident_selected.connect(_on_incident_selected)

	_unit_panel = UnitPanel.new()
	_unit_panel.name = "Units"
	_unit_panel.unit_selected.connect(_on_unit_selected)
	_unit_panel.patrol_requested.connect(_on_patrol_requested)
	_unit_panel.recall_requested.connect(_on_recall_requested)
	_unit_panel.rest_requested.connect(_on_rest_requested)

	_dispatch_panel = DispatchPanel.new()
	_dispatch_panel.name = "Dispatch"
	_dispatch_panel.dispatch_requested.connect(_on_dispatch_requested)
	_dispatch_panel.selection_changed.connect(_on_dispatch_selection_changed)

	_tactical_panel = TacticalPanel.new()
	_tactical_panel.name = "Tactical"
	_tactical_panel.action_requested.connect(_on_action_requested)
	_tactical_panel.next_call_requested.connect(_on_next_call_requested)
	_tactical_panel.next_shift_requested.connect(_on_next_shift_requested)
	_tactical_panel.manage_fleet_requested.connect(_toggle_career)

	_dialogue_panel = DialoguePanel.new()
	_dialogue_panel.visible = false
	_dialogue_panel.choice_selected.connect(_on_dialogue_choice)
	_dialogue_panel.closed.connect(_on_dialogue_closed)
	_dialogue_panel.dispatch_requested.connect(_on_dialogue_dispatch_requested)
	add_child(_dialogue_panel)

	_management_panel = ManagementPanel.new()
	_management_panel.visible = false
	_management_panel.purchase_requested.connect(_on_management_purchase)
	_management_panel.close_requested.connect(_close_management)
	add_child(_management_panel)

	# One fleet entry for vehicles, stations, rank and personnel. Personnel
	# opens Headquarters from inside it instead of a second top-level menu.
	_hq_button = _hud.add_action_button("FLEET", "Fleet: rank, stations, vehicles and personnel")
	_hq_button.pressed.connect(_toggle_career)

	_save_menu = SaveMenu.new()
	_save_menu.visible = false
	_save_menu.save_requested.connect(_on_save_requested)
	_save_menu.load_requested.connect(_on_load_requested)
	_save_menu.delete_requested.connect(_on_delete_requested)
	_save_menu.close_requested.connect(_close_save_menu)
	add_child(_save_menu)

	_save_button = _hud.add_action_button("SAVES", "Save or load a campaign")
	_save_button.pressed.connect(_toggle_save_menu)

	_career_panel = CareerPanel.new()
	_career_panel.visible = false
	_career_panel.purchase_requested.connect(_on_career_purchase)
	_career_panel.close_requested.connect(_close_career)
	_career_panel.personnel_requested.connect(_open_personnel_from_fleet)
	add_child(_career_panel)

	_hud_guide_button = _hud.add_action_button("GUIDE", "Replay the interactive tutorial")
	_hud_guide_button.pressed.connect(_on_guide_pressed)

	_hud_audio_button = _hud.add_action_button("SOUND", "Cycle the master volume (100 / 50 / mute)")
	_hud_audio_button.pressed.connect(_cycle_audio_level)
	_update_audio_button()

	_tutorial = TutorialPanel.new()
	add_child(_tutorial)
	_tutorial.step_changed.connect(_on_tutorial_step_changed)
	_tutorial.finished.connect(_on_tutorial_finished)
	_build_command_bar()


func _load_city() -> void:
	if not _city_view.load_city(Simulation.CITY_PATH):
		_on_city_loaded(CityMapData.generate_synthetic())


func _on_city_loaded(city: CityMapData) -> void:
	_city = city
	if _day_night != null:
		_day_night.set_city(city)
	if _traffic_layer != null:
		_traffic_layer.set_city(city)
	if not _pending_start.is_empty():
		var pending := _pending_start
		_pending_start = {}
		_start_shift(str(pending.get("mode", "career")), str(pending.get("difficulty", "normal")))
		return
	if not _simulation.setup(city, "normal", 12345, GameModes.new("career", "normal")):
		_hud.set_shift_goal("City loaded, but the road network could not be built", 0.0)
		return
	_refresh_incidents()
	_refresh_units()
	_refresh_hint()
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
	var rows: Array[Dictionary] = []
	var cities := CityRegistry.all()
	for index in cities.size():
		var entry: Dictionary = cities[index]
		var id := str(entry.get("id", ""))
		var unlocked := index == 0 or id == CityRegistry.default_id() or _unlocked_regions.has(id)
		rows.append({
			"id": id,
			"display_name": str(entry.get("display_name", id)),
			"enabled": unlocked,
			"reason": "" if unlocked else "Locked",
		})
	_menu.set_cities(rows)
	if _city != null:
		_menu.select_city(_city.id)
	_menu.start_requested.connect(_on_start_requested)
	add_child(_menu)


func _on_start_requested(mode: String, difficulty: String) -> void:
	if _city == null:
		return
	var city_id := CityRegistry.default_id()
	if _menu != null:
		var selected := _menu.selected_city_id()
		if not selected.is_empty():
			city_id = selected
	if _city.id == city_id:
		_start_shift(mode, difficulty)
		return
	var entry := CityRegistry.get_city(city_id)
	var path := str(entry.get("path", ""))
	if path.is_empty():
		path = "res://data/city/%s.json" % city_id
	_pending_start = {"mode": mode, "difficulty": difficulty}
	if not _city_view.load_city(path):
		_pending_start = {}
		if _city != null:
			_start_shift(mode, difficulty)


func _start_shift(mode: String, difficulty: String) -> void:
	if _city == null:
		return
	_modes = GameModes.new(mode, difficulty)
	if not _simulation.setup(_city, difficulty, 12345, _modes):
		return
	_selected_incident_id = -1
	_selected_unit_id = -1
	_dialogue_incident_id = -1
	_dialogue_panel.reset_call_history()
	_incident_rows.clear()
	_scene_counts.clear()
	_alarmed.clear()
	_unit_states.clear()
	_simulation.investigative_calls = true
	_simulation.auto_dispatch_enabled = false
	_simulation.start()
	if _city_view.camera != null:
		_city_view.camera.fit_to_bounds()
	if _audio != null:
		_audio.play("city_ambience")
	if _toasts != null:
		_toasts.push("Shift started - keep the city safe", "success", 4.0)
	_refresh_shift_goal()
	_refresh_incidents()
	_refresh_units()
	_refresh_hint()
	_update_touch_actions()
	if _menu != null:
		_menu.queue_free()
		_menu = null
	_refresh_command_bar()
	# First run: the guided tour starts with the shift instead of waiting for
	# the player to find GUIDE. Replaying it explicitly still uses GUIDE.
	if _tutorial != null and not TutorialPanel.load_completed():
		_start_tutorial(false)


## Opens the tutorial, optionally clearing the completed flag so an
## experienced player can replay it from GUIDE / the More tab.
func _start_tutorial(force: bool) -> void:
	if _tutorial == null:
		return
	if force:
		TutorialPanel.reset_completed()
	_tutorial.start()
	_update_tutorial_context()


func _on_guide_pressed() -> void:
	_start_tutorial(true)
	_refresh_hint()


func _on_tutorial_step_changed(_index: int, step: Dictionary) -> void:
	var focus := TutorialPanel.focus_for_action(str(step.get("action", "")))
	match focus:
		"calls":
			_focus_tray_tab(_incident_panel)
		"dispatch":
			_focus_tray_tab(_dispatch_panel)
		"tactical":
			_focus_tray_tab(_tactical_panel)
		"units":
			_focus_tray_tab(_unit_panel)
	_update_tutorial_context()
	_refresh_hint()


func _update_tutorial_context() -> void:
	if _tutorial == null or not _tutorial.is_active():
		return
	var context := ""
	if _city != null:
		context = _city.display_name
	if _selected_incident_id >= 0 and _simulation.incidents.has(_selected_incident_id) and _simulation.city != null:
		var district := _simulation.city.district_at(_simulation.incidents[_selected_incident_id].position)
		if not district.is_empty():
			context = district
	_tutorial.set_context(context)
	if _simulation.economy != null:
		_tutorial.set_money(roundi(_simulation.economy.money))


func _on_tutorial_finished() -> void:
	if _toasts != null:
		_toasts.push("Tutorial complete - good luck on shift", "success", 4.0)
	_refresh_hint()


func _refresh_shift_goal() -> void:
	if _modes == null or _simulation.career == null:
		return
	var goals: Array = _modes.shift_descriptor().get("goals", [])
	if goals.is_empty():
		_hud.set_shift_goal("Sandbox - free play", 0.0)
		return
	# One compact line: the first unfinished goal plus the overall completion.
	var total_ratio := 0.0
	var label := ""
	for goal in goals:
		if not (goal is Dictionary):
			continue
		var goal_id := str(goal.get("id", ""))
		var target := maxf(1.0, _simulation.career.goal_target(goal_id))
		var progress := _simulation.career.goal_progress(goal_id)
		var ratio := clampf(progress / target, 0.0, 1.0)
		total_ratio += ratio
		if label.is_empty() and ratio < 1.0:
			label = "%s: %d/%d" % [str(goal.get("text", "Shift goal")), int(progress), int(target)]
	if label.is_empty():
		label = "All shift goals complete"
	_hud.set_shift_goal(label, total_ratio / float(maxi(1, goals.size())))


func _connect_simulation() -> void:
	_simulation.incident_created.connect(_on_incident_created)
	_simulation.incident_updated.connect(_on_incident_changed)
	_simulation.incident_closed.connect(_on_incident_closed)
	_simulation.unit_updated.connect(_on_unit_changed)
	_simulation.money_changed.connect(_on_money_changed)
	_simulation.reputation_changed.connect(_hud.set_reputation)
	_simulation.notification.connect(_on_notification)
	_simulation.shift_completed.connect(_on_shift_completed)


## Every simulation message (arrival, tactical result, resolution) becomes a
## visible toast instead of being silently dropped.
func _on_notification(text: String, kind: String) -> void:
	if _toasts != null and not text.is_empty():
		_toasts.push(text, kind, 4.0)


func _refresh_clock() -> void:
	if _simulation.clock:
		_hud.set_clock_text(_simulation.clock.time_string())


func _on_incident_created(incident: Incident) -> void:
	if _audio != null:
		_audio.play("call_alert")
	if _toasts != null:
		_toasts.push("Incoming call: %s" % incident.public_title(), "call", 3.0)
	_refresh_hint()
	_on_incident_changed(incident)
	_ui_refresh_accum = 0.0
	_ui_dirty = true
	# Do not yank the player away from a call they are already handling.
	if _selected_incident_id < 0 or not _simulation.incidents.has(_selected_incident_id):
		_selected_incident_id = incident.id
		_incident_panel.select(incident.id)
	_refresh_command_bar()


func _on_incident_changed(incident: Incident) -> void:
	if incident.danger >= 70.0 and not _alarmed.has(incident.id):
		_alarmed[incident.id] = true
		if _audio != null:
			_audio.play("alarm_chime")
	_incident_rows[incident.id] = _incident_row(incident)
	_ui_dirty = true
	_refresh_hint()


func _on_incident_closed(incident: Incident, report: Dictionary) -> void:
	_incident_rows.erase(incident.id)
	_alarmed.erase(incident.id)
	_scene_counts.erase(incident.id)
	var was_selected := _selected_incident_id == incident.id
	var success := bool(report.get("success", false))
	if _audio != null:
		_audio.play("call_resolved" if success else "call_failed")
	if _toasts != null:
		if success:
			var reward := float(report.get("reward", 0.0))
			_toasts.push("Resolved: %s  +$%d" % [incident.definition.title, roundi(reward)], "success", 5.0)
		else:
			_toasts.push("Call failed: %s" % incident.definition.title, "danger", 5.0)
	var keep_summary := _tactical_panel.showing_shift_summary()
	if was_selected:
		_selected_incident_id = -1
		_dialogue_incident_id = -1
		if not keep_summary:
			_dispatch_panel.set_incident({})
			_tactical_panel.set_incident({})
			_tactical_panel.set_actions([])
		_dialogue_panel.visible = false
		if _tutorial != null:
			_tutorial.set_suspended(false)
			# The guided call is gone: do not leave the tutorial waiting for a
			# dispatch or tactical action that can no longer happen.
			_tutorial.notify_call_closed()
	_refresh_incidents()
	_refresh_units()
	_refresh_shift_goal()
	_refresh_hint()
	_update_touch_actions()
	# Keep the outcome on screen so the reward is visible after the call closes.
	# The card stays until the player takes the next call (NEXT CALL) or picks
	# one from the list, so a refresh cannot wipe the reward under their eyes.
	# A call closing after the shift summary must not replace the summary.
	if was_selected and not keep_summary:
		_tactical_panel.show_result(incident.definition.title, report)
		if _drawer_open:
			_focus_tray_tab(_tactical_panel)
	_refresh_command_bar()


func _on_next_call_requested() -> void:
	_focus_tray_tab(_incident_panel)
	if not _simulation.incidents.is_empty():
		var next_incident: Incident = _simulation.incidents.values()[0]
		_incident_panel.select(next_incident.id)
		_on_incident_selected(next_incident.id)
	else:
		_refresh_hint()


## Every shift goal is done: pause on a payoff card instead of silently
## continuing with a full progress bar.
func _on_shift_completed(summary: Dictionary) -> void:
	if _simulation.clock != null:
		_simulation.clock.paused = true
	_sync_pause_ui()
	if _audio != null:
		_audio.play("call_resolved")
	if _toasts != null:
		_toasts.push("Shift goals complete - the city is safe for now", "success", 6.0)
	if _tactical_panel != null:
		_tactical_panel.show_shift_summary(summary)
		_drawer_open = true
		_apply_layout()
		_focus_tray_tab(_tactical_panel)
	_refresh_shift_goal()
	_refresh_hint()


func _on_next_shift_requested() -> void:
	if _modes == null or _simulation.clock == null:
		return
	var day := _simulation.clock.day() + 1
	_modes.advance_shift(day)
	_simulation.begin_shift(_modes.shift_descriptor())
	_simulation.clock.paused = false
	_sync_pause_ui()
	if _tactical_panel != null:
		_tactical_panel.set_incident({})
		_tactical_panel.set_actions([])
	if _audio != null:
		_audio.play("dispatch_beep")
	if _toasts != null:
		_toasts.push("Day %d shift started" % day, "success", 4.0)
	_refresh_shift_goal()
	_refresh_hint()


func _on_dispatch_selection_changed(unit_ids: Array[int]) -> void:
	if unit_ids.is_empty():
		_selected_unit_id = -1
	else:
		_selected_unit_id = unit_ids[0]
		if _unit_panel != null:
			_unit_panel.select(_selected_unit_id)
	_update_touch_actions()


func _on_unit_changed(unit: Unit) -> void:
	var previous := str(_unit_states.get(unit.id, unit.state))
	if previous != unit.state:
		_unit_states[unit.id] = unit.state
		# The ambulance reaching the hospital is the payoff of a transport
		# order; without feedback the unit just silently turns around.
		if previous == "transporting" and (unit.state == "returning" or unit.state == "idle"):
			if _audio != null:
				_audio.play("hospital_arrival")
			if _toasts != null:
				_toasts.push("Casualty delivered - %s returning" % unit.unit_name, "success", 4.0)
	_unit_refresh_pending = true
	_ui_dirty = true


func _on_incident_selected(id: int) -> void:
	if not _simulation.incidents.has(id):
		return
	if _dialogue_panel.visible and _dialogue_incident_id != id:
		_dialogue_panel.close_panel()
	_selected_incident_id = id
	var incident: Incident = _simulation.incidents[id]
	_incident_panel.select(id)
	_show_incident(incident)
	_refresh_hint()
	_update_touch_actions()
	if _tutorial != null:
		_tutorial.notify_action("select_call")


func _show_incident(incident: Incident) -> void:
	var caller_meta := "CALLER %s  ·  %s" % [incident.caller_label(), incident.address_label().to_upper()]
	if not incident.nature_known:
		_dispatch_panel.set_incident({
			"id": incident.id,
			"title": incident.public_title(),
			"meta": caller_meta,
		})
		var early_available: Array[Dictionary] = []
		for unit_id in _simulation.available_units_for(incident.id):
			if _simulation.units.has(unit_id):
				early_available.append(_unit_row(_simulation.units[unit_id], incident.position))
		_dispatch_panel.set_available(early_available)
		if not incident.location_known:
			_dispatch_panel.set_status("Answer the call: no usable location yet.")
		else:
			_dispatch_panel.set_status("Nature unknown - send any nearby unit to investigate.")
		_tactical_panel.set_incident({})
		_tactical_panel.set_actions([])
		_refresh_command_bar()
		return
	# The dispatch card deliberately omits the required services and unit count:
	# the player has to judge the response from the call itself instead of
	# reading an answer key off the screen.
	_dispatch_panel.set_incident({
		"id": incident.id,
		"title": incident.definition.title,
		"severity": incident.severity,
		"stage": incident.stage,
		"meta": caller_meta,
	})
	var available: Array[Dictionary] = []
	for unit_id in _simulation.available_units_for(incident.id):
		if _simulation.units.has(unit_id):
			available.append(_unit_row(_simulation.units[unit_id], incident.position))
	_dispatch_panel.set_available(available)
	var assigned_parts: Array[String] = []
	var soonest_eta := -1.0
	for unit_id in incident.assigned_units:
		if not _simulation.units.has(unit_id):
			continue
		var unit: Unit = _simulation.units[unit_id]
		var eta := _unit_eta_minutes(unit)
		if unit.state == "en_route" and eta >= 0.0:
			if soonest_eta < 0.0 or eta < soonest_eta:
				soonest_eta = eta
			assigned_parts.append("%s (%s, ~%dm)" % [unit.unit_name, unit.state.replace("_", " "), roundi(eta)])
		else:
			assigned_parts.append("%s (%s)" % [unit.unit_name, unit.state.replace("_", " ")])
	if assigned_parts.is_empty():
		_dispatch_panel.set_status("No units assigned yet.")
	else:
		_dispatch_panel.set_status("Assigned: " + ", ".join(assigned_parts))
	var on_scene := _simulation.services_on_scene(incident)
	_tactical_panel.set_incident({
		"id": incident.id,
		"title": incident.definition.title,
		"severity": incident.severity,
		"casualties": incident.casualties,
		"water": int(incident.water_supply),
		"danger": incident.danger,
		"progress": incident.progress_ratio(),
		"stage": incident.stage,
		"on_scene": on_scene,
		"escalation": incident.escalation_level,
		"beds": _simulation.free_hospital_beds(),
	})
	var scene_total := 0
	for count in on_scene.values():
		scene_total += int(count)
	var had_baseline := _scene_counts.has(incident.id)
	var previous_scene := int(_scene_counts.get(incident.id, 0))
	_scene_counts[incident.id] = scene_total
	if had_baseline and scene_total > previous_scene:
		if _toasts != null:
			_toasts.push("Unit on scene - tactical actions ready", "success", 4.0)
		if _audio != null:
			_audio.play("unit_arrived")
	var useful_scene := 0
	for service in incident.definition.services:
		useful_scene += int(on_scene.get(service, 0))
	var search_note := ""
	if incident.address_confidence != Incident.ADDRESS_EXACT:
		search_note = " Address is %s - crews will search on arrival." % incident.address_label()
	if scene_total > 0 and useful_scene == 0:
		_tactical_panel.set_status("Wrong service on scene - it cannot work this call." + search_note)
	elif scene_total > 0:
		_tactical_panel.set_status("Units on scene: %d - actions below are live." % scene_total + search_note)
	elif not incident.assigned_units.is_empty():
		_tactical_panel.set_status("Units en route - actions unlock on arrival." + search_note)
	else:
		_tactical_panel.set_status("Dispatch a unit to unlock tactical actions." + search_note)
	_tactical_panel.set_actions(_simulation.tactical_actions_for(incident.id))
	_refresh_command_bar()


## One dispatch checkbox row for a unit, with its ETA to `position`.
func _unit_row(unit: Unit, position: Vector2) -> Dictionary:
	return {
		"id": unit.id,
		"name": unit.unit_name,
		"service": unit.service,
		"crew": "%d/%d" % [unit.crew, unit.crew_max],
		"fatigue": unit.fatigue,
		"eta": _travel_eta_minutes(unit, position),
	}


## Estimated minutes until a unit reaches its incident, or -1 when unknown.
func _unit_eta_minutes(unit: Unit) -> float:
	if unit == null or unit.path.is_empty() or _simulation.network == null:
		return -1.0
	var total := _simulation.network.path_length(unit.path)
	var remaining := maxf(total - unit.path_travelled, 0.0)
	var meters_per_minute := maxf(unit.effective_speed(), 1.0) * 1000.0 / 60.0
	return remaining / meters_per_minute


## Estimated minutes for a unit to drive to a point, or -1 when unroutable.
func _travel_eta_minutes(unit: Unit, target: Vector2) -> float:
	if unit == null or _simulation.network == null:
		return -1.0
	var from_node := _simulation.network.nearest_node(unit.position)
	var to_node := _simulation.network.nearest_node(target)
	if from_node < 0 or to_node < 0:
		return -1.0
	var path := _simulation.network.shortest_path(from_node, to_node)
	if path.is_empty():
		return -1.0
	var meters := _simulation.network.path_length(path)
	var meters_per_minute := maxf(unit.effective_speed(), 1.0) * 1000.0 / 60.0
	return meters / meters_per_minute


func _on_unit_selected(id: int) -> void:
	if not _simulation.units.has(id):
		return
	_selected_unit_id = id
	_unit_panel.select(id)
	_refresh_hint()
	_update_touch_actions()


## Brings the matching tray tab forward on phones/tablets so the next step of
## the call loop is always one tap away instead of hidden behind a tab.
func _focus_tray_tab(panel: Control) -> void:
	if _narrow_tabs == null or panel == null:
		return
	if panel.get_parent() != _narrow_tabs:
		return
	var index := _narrow_tabs.get_tab_idx_from_control(panel)
	if index >= 0 and _narrow_tabs.current_tab != index:
		_narrow_tabs.current_tab = index


func _on_money_changed(value: float) -> void:
	_hud.set_money(roundi(value))
	if _management_panel != null and _management_panel.visible:
		_management_panel.set_money(roundi(value))
	if _tutorial != null and _tutorial.is_active():
		_tutorial.set_money(roundi(value))


func _toggle_management() -> void:
	if _management_panel.visible:
		_close_management()
	else:
		_open_management()


func _open_management() -> void:
	if _simulation.units.is_empty():
		return
	var unit: Unit = _simulation.units.get(_selected_unit_id)
	if unit == null:
		unit = _simulation.units.values()[0]
	_management_unit_id = unit.id
	_management_service = unit.service
	_management_station_id = unit.station_id
	_populate_management()
	_management_panel.visible = true


func _close_management() -> void:
	_management_panel.visible = false
	if _management_return_to_fleet:
		_management_return_to_fleet = false
		if _career_panel != null and not _career_panel.visible:
			_populate_career_panel()
			_career_panel.visible = true


## Headquarters is a sub-screen of the fleet menu now: one entry in the HUD,
## one entry in the phone More tab, no duplicate CAREER/HQ buttons.
func _open_personnel_from_fleet() -> void:
	_close_career()
	_management_return_to_fleet = true
	_open_management()


func _populate_management() -> void:
	if _management_panel == null or _simulation.units.is_empty():
		return
	var unit: Unit = _simulation.units.get(_management_unit_id)
	if unit == null:
		return
	var station := _simulation.station_of_unit(unit.id)
	var station_label := station.name if station != null else unit.service.capitalize()
	_management_panel.set_money(roundi(_simulation.economy.money))
	_management_panel.set_context("%s  -  %s" % [unit.unit_name, station_label])
	_management_panel.set_candidates(_simulation.management_recruit_rows(_management_service))
	_management_panel.set_equipment(_simulation.management_equipment_rows(unit.id))
	_management_panel.set_training(_simulation.management_training_rows(unit.id))
	_management_panel.set_specialists(_simulation.management_specialist_rows(_management_station_id))
	_management_panel.refresh()


func _on_management_purchase(category: String, id: String) -> void:
	var result: Dictionary = {"ok": false, "message": "Unknown purchase"}
	match category:
		"recruit":
			result = _simulation.hire_candidate(_management_service, int(id))
		"equipment":
			result = _simulation.purchase_equipment(_management_unit_id, id)
		"training":
			result = _simulation.train_unit(_management_unit_id, id)
		"specialist":
			result = _simulation.purchase_specialist(_management_station_id, id)
	_populate_management()
	_refresh_units()
	if bool(result.get("ok", false)):
		if _toasts != null:
			_toasts.push("Purchase complete", "success", 3.0)
	elif not str(result.get("message", "")).is_empty():
		_management_panel.set_context(str(result["message"]))
		if _toasts != null:
			_toasts.push(str(result["message"]), "warning", 4.0)


func _toggle_career() -> void:
	if _career_panel == null:
		return
	if _career_panel.visible:
		_close_career()
		return
	_populate_career_panel()
	_career_panel.visible = true


func _close_career() -> void:
	if _career_panel != null:
		_career_panel.visible = false


func _populate_career_panel() -> void:
	if _career_panel == null or _simulation.career == null or _simulation.economy == null:
		return
	_career_panel.set_career_summary({
		"rank_title": _simulation.career.rank_title(),
		"xp": _simulation.career.xp,
		"next_rank_xp": _simulation.career.next_rank_xp(),
		"money": roundi(_simulation.economy.money),
	})
	var stations: Array[Dictionary] = []
	for station in _simulation.stations:
		var cost := Simulation.STATION_EXPANSION_COST
		var affordable := _simulation.economy.can_afford(float(cost))
		stations.append({
			"id": str(station.id),
			"label": "%s expansion" % station.name,
			"detail": "+1 crew seat for every unit based here",
			"cost": cost,
			"enabled": affordable,
			"reason": "" if affordable else "Not enough money",
			"service": station.service,
		})
	_career_panel.set_stations(stations)
	var vehicles: Array[Dictionary] = []
	for service in Simulation.SERVICES:
		var unit_cost := int(Simulation.UNIT_PRICES[service])
		var can_buy := _simulation.economy.can_afford(float(unit_cost))
		vehicles.append({
			"id": service,
			"label": "New %s unit" % service,
			"detail": "Adds a unit with a fresh crew and one open seat",
			"cost": unit_cost,
			"enabled": can_buy,
			"reason": "" if can_buy else "Not enough money",
			"service": service,
		})
	_career_panel.set_vehicles(vehicles)
	var regions: Array[Dictionary] = []
	_career_panel.set_regions(regions)
	_career_panel.refresh()


func _on_career_purchase(kind: String, id: String) -> void:
	if _simulation.career == null or _simulation.economy == null:
		return
	var result: Dictionary = {"ok": false, "message": "Unknown purchase"}
	match kind:
		"station":
			result = _simulation.expand_station(int(id))
		"vehicle":
			result = _simulation.purchase_unit(id)
	_populate_career_panel()
	_refresh_units()
	if bool(result.get("ok", false)) or _career_panel == null:
		return
	var message := str(result.get("message", "")).strip_edges()
	if message.is_empty():
		return
	_career_panel.set_career_summary({
		"rank_title": message,
		"xp": _simulation.career.xp,
		"next_rank_xp": _simulation.career.next_rank_xp(),
		"money": roundi(_simulation.economy.money),
	})


func _toggle_save_menu() -> void:
	if _save_menu.visible:
		_close_save_menu()
		return
	_refresh_save_slots()
	_save_menu.set_mode("save")
	_save_menu.visible = true
	# The shift must not keep burning while the player browses slots.
	_save_menu_pause_before = _simulation.clock.paused if _simulation.clock != null else false
	if _simulation.clock != null:
		_simulation.clock.paused = true
	_sync_pause_ui()


func _close_save_menu() -> void:
	_save_menu.visible = false
	if _simulation.clock != null:
		_simulation.clock.paused = _save_menu_pause_before
	_sync_pause_ui()


func _refresh_save_slots() -> void:
	var rows: Array[Dictionary] = []
	for slot in _save_service.list_saves():
		var info := _save_service.slot_metadata(slot)
		var state: Dictionary = info.get("state", {})
		var summary := "Day %d  %02d:%02d  $%d" % [
			int(float(state.get("clock_minutes", 480.0)) / 1440.0) + 1,
			int(fmod(float(state.get("clock_minutes", 480.0)), 1440.0) / 60.0),
			int(fmod(float(state.get("clock_minutes", 480.0)), 60.0)),
			int(state.get("money", 0)),
		]
		rows.append({"slot": slot, "saved_at": int(info.get("saved_at", 0)), "summary": summary})
	_save_menu.set_slots(rows)


func _on_save_requested(slot: String) -> void:
	var snap := _simulation.snapshot()
	# The menu pauses the clock while it is open; the save should represent the
	# state the player left, not the temporary menu pause.
	if _save_menu.visible:
		snap["clock_paused"] = _save_menu_pause_before
	var ok := _save_service.save_world(snap, slot)
	_refresh_save_slots()
	if _toasts != null:
		if ok:
			_toasts.push("Campaign saved to %s" % slot, "success", 3.0)
		else:
			_toasts.push("Could not save to %s" % slot, "warning", 4.0)


func _on_load_requested(slot: String) -> void:
	var state := _save_service.load_world(slot)
	if state.is_empty():
		if _toasts != null:
			_toasts.push("No readable save in %s" % slot, "warning", 4.0)
		return
	if not _simulation.restore(state):
		if _toasts != null:
			_toasts.push("Save %s could not be restored" % slot, "warning", 4.0)
		return
	# The loaded save owns the pause state now; closing the menu must not undo it.
	if _simulation.clock != null:
		_save_menu_pause_before = _simulation.clock.paused
	_refresh_after_load()
	_close_save_menu()
	# Bring the player back to the call list they just restored.
	_focus_tray_tab(_incident_panel)
	if _toasts != null:
		_toasts.push("Campaign loaded from %s" % slot, "info", 3.0)


## Rebuilds every panel after a load: the simulation emitted no per-row signals
## while restoring, so the UI has to resynchronise from the restored state.
func _refresh_after_load() -> void:
	_selected_incident_id = -1
	_selected_unit_id = -1
	_dialogue_incident_id = -1
	_dialogue_panel.close_panel()
	_dialogue_panel.visible = false
	_incident_rows.clear()
	for incident in _simulation.incidents.values():
		_incident_rows[incident.id] = _incident_row(incident)
	_alarmed.clear()
	for incident in _simulation.incidents.values():
		if incident.danger >= 70.0:
			_alarmed[incident.id] = true
	_scene_counts.clear()
	_refresh_incidents()
	_refresh_units()
	_refresh_clock()
	_refresh_shift_goal()
	_on_money_changed(_simulation.economy.money)
	_hud.set_reputation(_simulation.economy.reputation)
	_incident_panel.select(-1)
	_unit_panel.select(-1)
	_dispatch_panel.set_incident({})
	_dispatch_panel.clear_selection()
	_tactical_panel.set_incident({})
	_tactical_panel.set_actions([])
	_sync_pause_ui()
	_update_touch_actions()
	_refresh_hint()


func _on_delete_requested(slot: String) -> void:
	_save_service.delete_save(slot)
	_refresh_save_slots()


func _on_dispatch_requested(unit_ids: Array[int]) -> void:
	if _selected_incident_id < 0:
		return
	var dispatched := _simulation.dispatch_units(_selected_incident_id, unit_ids)
	if dispatched:
		if _audio != null:
			_audio.play("dispatch_beep")
		if _toasts != null:
			_toasts.push("Units dispatched", "info", 3.0)
		_dispatch_panel.clear_selection()
		_selected_unit_id = -1
		_unit_panel.select(-1)
		if _tutorial != null:
			_tutorial.notify_action("dispatch_unit")
	else:
		if _toasts != null:
			_toasts.push("No selected unit could respond", "warning", 3.5)
	_refresh_units()
	_refresh_hint()
	_update_touch_actions()
	if _simulation.incidents.has(_selected_incident_id):
		_show_incident(_simulation.incidents[_selected_incident_id])


func _on_patrol_requested(unit_id: int) -> void:
	if not _simulation.units.has(unit_id):
		return
	if _simulation.unit_patrolling(unit_id):
		_simulation.cancel_patrol(unit_id)
	else:
		_simulation.assign_patrol(unit_id)
	_refresh_units()


func _on_recall_requested(unit_id: int) -> void:
	var result := _simulation.recall_unit(unit_id)
	if _toasts != null and not str(result.get("message", "")).is_empty():
		_toasts.push(str(result["message"]), "info" if bool(result.get("ok", false)) else "warning", 3.5)
	_refresh_units()
	if _selected_incident_id >= 0 and _simulation.incidents.has(_selected_incident_id):
		_show_incident(_simulation.incidents[_selected_incident_id])
	_refresh_hint()


func _on_rest_requested(unit_id: int) -> void:
	var result := _simulation.rest_unit(unit_id)
	if _toasts != null and not str(result.get("message", "")).is_empty():
		_toasts.push(str(result["message"]), "info" if bool(result.get("ok", false)) else "warning", 3.5)
	_refresh_units()
	_refresh_hint()


func _on_action_requested(action_id: String) -> void:
	if _selected_incident_id < 0:
		return
	var result := _simulation.perform_tactical_action(_selected_incident_id, action_id)
	_refresh_units()
	if _simulation.incidents.has(_selected_incident_id):
		_show_incident(_simulation.incidents[_selected_incident_id])
	else:
		# The call closed (and its result card is already on screen) - do not
		# wipe that card by clearing the tactical panel here.
		_selected_incident_id = -1
	if not result.is_empty():
		var ok := bool(result.get("ok", false))
		# Written after the incident refresh so the consequence line is not
		# immediately replaced by the generic on-scene guidance.
		if _tactical_panel != null:
			_tactical_panel.show_action_result(result)
		if _audio != null:
			_audio.play("action_success" if ok else "action_fail")
		var message := str(result.get("message", ""))
		if not message.is_empty() and _toasts != null:
			_toasts.push(message, "info" if ok else "warning", 4.0)
		if ok and _tutorial != null:
			_tutorial.notify_action("tactical_action")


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
			"heading": _unit_heading(unit),
		})
	var marker_zoom := maxf(_city_view.camera.zoom_level(), 0.001)
	# Units parked on the same spot are fanned onto a ring so each one keeps
	# its own touch target; the same positions are used for hit testing.
	_unit_display_positions = UnitLayer.cluster_display_positions(rows, marker_zoom)
	for row in rows:
		var id := int(row["id"])
		if _unit_display_positions.has(id):
			row["position"] = _unit_display_positions[id]
	_unit_layer.set_zoom_level(_city_view.camera.zoom_level())
	_unit_layer.set_view_rect(_city_view.camera.visible_world_rect())
	_unit_layer.set_units(rows)
	_unit_layer.set_selected(_selected_unit_id)
	_unit_layer.advance(delta)
	if _day_night != null and _simulation.clock != null:
		_day_night.set_view_rect(_city_view.camera.visible_world_rect())
		_day_night.set_hour(_simulation.clock.total_minutes / 60.0)
	if _station_layer != null:
		_station_layer.set_zoom_level(_city_view.camera.zoom_level())
		_station_layer.set_view_rect(_city_view.camera.visible_world_rect())
		_station_layer.set_rows(_station_rows())
	if _incident_layer != null:
		var incident_rows: Array[Dictionary] = []
		for incident in _simulation.incidents.values():
			if not incident.location_known:
				continue
			incident_rows.append({
				"id": incident.id,
				"position": incident.position,
				"severity": incident.severity if incident.nature_known else 1,
				"title": incident.public_title(),
				"stage": incident.stage,
				"kind": incident.definition.kind if incident.nature_known else "",
				"assigned": incident.assigned_units.size(),
			})
		_incident_layer.set_zoom_level(_city_view.camera.zoom_level())
		_incident_layer.set_view_rect(_city_view.camera.visible_world_rect())
		_incident_layer.set_incidents(incident_rows)
		_incident_layer.set_selected(_selected_incident_id)
		_incident_layer.advance(delta if _simulation.running else 0.0)
	if _route_layer != null:
		_route_layer.set_zoom_level(_city_view.camera.zoom_level())
		_route_layer.set_view_rect(_city_view.camera.visible_world_rect())
		_route_layer.set_routes(_route_rows())
		_route_layer.advance(delta if _simulation.running else 0.0)
	if _traffic_layer != null:
		_traffic_layer.set_traffic(_simulation.traffic)
		_traffic_layer.set_view_rect(_city_view.camera.visible_world_rect())
		_traffic_layer.advance(delta if _simulation.running else 0.0)
	if _weather_layer != null and _simulation.traffic != null:
		_weather_layer.set_weather(_simulation.traffic.weather, _simulation.traffic.weather_intensity)
		_weather_layer.set_view_rect(_city_view.camera.visible_world_rect())
		_weather_layer.advance(delta if _simulation.running else 0.0)


## Direction the unit is travelling, in radians, from the path segment it is
## currently on. NAN when the unit has no path (the marker then points north).
func _unit_heading(unit: Unit) -> float:
	if unit == null or _simulation.network == null or unit.path.size() < 2:
		return NAN
	var index := clampi(unit.path_index, 0, unit.path.size() - 2)
	var from: Vector2 = _simulation.network.node_positions[unit.path[index]]
	var to: Vector2 = _simulation.network.node_positions[unit.path[index + 1]]
	if from.distance_to(to) <= 0.0001:
		return NAN
	return (to - from).angle()


## Stations and hospitals shown on the map: where units start and where
## casualties are transported. Hospital rows carry live bed usage so a full
## hospital is visible before an ambulance is sent.
func _station_rows() -> Array[Dictionary]:
	var rows: Array[Dictionary] = []
	for station in _simulation.stations:
		rows.append({
			"kind": "station",
			"id": station.id,
			"position": station.position,
			"service": station.service,
			"name": _station_label(station.service),
		})
	for hospital in _simulation.hospitals:
		rows.append({
			"kind": "hospital",
			"id": int(hospital.get("id", 0)),
			"position": hospital.get("position", Vector2.ZERO),
			"name": str(hospital.get("name", "Hospital")),
			"patients": int(hospital.get("patients", 0)),
			"capacity": int(hospital.get("capacity", 0)),
		})
	return rows


func _station_label(service: String) -> String:
	match service.strip_edges().to_lower():
		"police":
			return "POLICE HQ"
		"fire":
			return "FIRE HQ"
		"ambulance":
			return "MEDIC HQ"
		_:
			return "%s HQ" % service.to_upper()



## Polyline routes for responding units. A selected unit always owns the map
## (one clear route); otherwise the selected call's responses are shown, and
## with nothing selected every active response is drawn. Capped so a busy
## shift stays cheap. Each row carries its driven progress, an ETA label and
## the unit state so the route layer can draw travelled vs remaining road.
func _route_rows() -> Array[Dictionary]:
	var rows: Array[Dictionary] = []
	if _simulation.network == null:
		return rows
	var selected_unit: Unit = _simulation.units.get(_selected_unit_id)
	for unit in _simulation.units.values():
		if rows.size() >= 8:
			break
		if unit.state != "en_route" and unit.state != "transporting":
			continue
		if selected_unit != null and unit.id != selected_unit.id:
			continue
		if selected_unit == null and _selected_incident_id >= 0 and unit.target_incident_id != _selected_incident_id:
			continue
		if unit.path.size() < 2:
			continue
		var points := PackedVector2Array([unit.position])
		var start := clampi(unit.path_index, 0, unit.path.size() - 1)
		var stop := mini(unit.path.size(), start + RouteLayer.MAX_POINTS)
		for index in range(start, stop):
			var node: Vector2 = _simulation.network.node_positions[unit.path[index]]
			if points[points.size() - 1].distance_to(node) > 0.5:
				points.append(node)
		if points.size() < 2:
			continue
		var total := _simulation.network.path_length(unit.path)
		var progress := clampf(unit.path_travelled / maxf(total, 0.001), 0.0, 1.0)
		rows.append({
			"points": points,
			"color": UiTheme.service_color(unit.service),
			"active": unit.id == _selected_unit_id,
			"progress": progress,
			"label": RouteLayer.format_eta(_unit_eta_minutes(unit)),
			"state": unit.state,
		})
	return rows


func _on_dialogue_choice(index: int) -> void:
	var call_id := _dialogue_incident_id
	if not _simulation.incidents.has(call_id):
		_dialogue_panel.close_panel()
		return
	var incident: Incident = _simulation.incidents[call_id]
	var choices := incident.intake_choices()
	if index < 0 or index >= choices.size():
		return
	_dialogue_panel.record_response(str(choices[index].get("text", "")))
	var node := _simulation.answer_call(call_id, index)
	if node.has("dispatch_status"):
		_dialogue_panel.record_system(str(node["dispatch_status"]))
	if _is_dialogue_finished(call_id):
		_dialogue_panel.finish_call(str(node.get("text", "")))
	else:
		var next_choices: Array[Dictionary] = []
		next_choices.assign(node.get("choices", []))
		_dialogue_panel.show_call(str(node.get("text", "")), next_choices)
	_refresh_command_bar()


## Keep the call open in the background, close the sheet and bring Dispatch
## forward so units can be sent mid-conversation.
func _on_dialogue_dispatch_requested() -> void:
	_dialogue_panel.close_panel()
	if _narrow_tabs != null and not _drawer_open:
		_drawer_open = true
		_apply_layout()
	if _narrow_tabs != null:
		_focus_tray_tab(_dispatch_panel)
	_refresh_hint()


func _on_dialogue_closed() -> void:
	# Keep `_dialogue_incident_id` pointing at this call: the periodic UI
	# refresh must not re-open a dialogue the player just closed. Selecting
	# the call again resets it explicitly.
	if _tutorial != null:
		_tutorial.set_suspended(false)
	_refresh_hint()


func _is_dialogue_finished(incident_id: int) -> bool:
	if not _simulation.incidents.has(incident_id):
		return true
	var incident: Incident = _simulation.incidents[incident_id]
	if incident.caller_left:
		return true
	return incident.dialogue == null or (incident.nature_known and incident.location_known and incident.dialogue.is_finished())


func _on_speed_changed(speed: float) -> void:
	if _simulation.clock:
		_simulation.clock.set_speed(speed)
	# A speed press is also the "start the shift" gesture, so the suggested
	# action in the hint always works.
	if not _simulation.running and _simulation.clock != null and not _simulation.clock.paused:
		_simulation.start()
	if _tutorial != null and _simulation.running and _simulation.clock != null and not _simulation.clock.paused:
		_tutorial.notify_action("start_shift")
	_sync_pause_ui()
	_refresh_hint()


func _on_pause_toggled() -> void:
	if _simulation.clock:
		_simulation.clock.toggle_pause()
	if _tutorial != null and _simulation.clock != null and not _simulation.clock.paused:
		_tutorial.notify_action("start_shift")
	_sync_pause_ui()
	_refresh_hint()


## One source of truth for the pause buttons: the HUD and the floating touch
## control always reflect the clock, whichever one the player used.
func _sync_pause_ui() -> void:
	if _simulation.clock == null:
		return
	if _hud != null:
		_hud.set_speed_state(_simulation.clock.speed, _simulation.clock.paused)
	if _touch_controls != null:
		_touch_controls.set_paused(_simulation.clock.paused)


func _refresh_incidents() -> void:
	var rows: Array[Dictionary] = []
	for row in _incident_rows.values():
		rows.append(row)
	_incident_panel.set_incidents(rows)
	_update_calls_tab_title(rows.size())


func _update_calls_tab_title(count: int) -> void:
	if _narrow_tabs == null or _incident_panel == null:
		return
	# On desktop the Calls panel lives in the left column, not in the phone tray;
	# asking the TabContainer about a foreign control logs an engine error.
	if _incident_panel.get_parent() != _narrow_tabs:
		return
	var index := _narrow_tabs.get_tab_idx_from_control(_incident_panel)
	if index < 0:
		return
	_narrow_tabs.set_tab_title(index, "Calls (%d)" % count if count > 0 else "Calls")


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
		"title": incident.public_title(),
		"severity": incident.severity if incident.nature_known else 1,
		"district": (_simulation.city.district_at(incident.position) if _simulation.city else "") if incident.location_known else "Location unknown",
		"elapsed": int(incident.elapsed_minutes),
		"services": incident.definition.services if incident.nature_known else [],
		"stage": incident.stage,
		"casualties": incident.casualties,
		"danger": incident.danger,
		"progress": incident.progress_ratio(),
		"units": incident.assigned_units.size(),
		"escalation": incident.escalation_level,
	}


func _apply_layout() -> void:
	var mode := MobileLayout.mode_for(size)
	if OS.has_feature("android") or OS.has_feature("ios"):
		mode = "phone_portrait" if size.y > size.x else "phone_landscape"
	var dock := MobileLayout.panel_dock(mode)
	var layout := _panel_mode(mode)
	_place_toasts(mode)
	_place_dialogue(mode, dock)
	var stacked := mode != "desktop"
	if layout != _layout_mode or stacked != _stacked:
		_layout_mode = layout
		_stacked = stacked
		_hq_button.visible = not stacked
		_save_button.visible = not stacked
		if _hud_guide_button != null:
			_hud_guide_button.visible = not stacked
		if _hud_audio_button != null:
			_hud_audio_button.visible = not stacked
		if stacked:
			_place_in_tabs(mode, dock)
		else:
			_place_in_columns(true)
	else:
		_resize_tabs(mode, dock)
	# Touch cluster follows the tray on every resize (rotation, keyboard) and
	# switches to a compact two-column grid on phones. It is shown wherever the
	# phone/tablet tray is used: those layouts are touch-first even when the
	# host (a CI runner or a desktop window) has no touchscreen.
	if _touch_controls != null:
		_touch_controls.set_touch_enabled(MobileLayout.should_stack_panels(mode))
		_touch_controls.set_compact(MobileLayout.touch_cluster_compact(mode))
		var tray_height := _tray_height(dock) if stacked else 0.0
		var tray_width := _sheet_width(mode) if stacked else 0.0
		var margins := MobileLayout.touch_cluster_margins(mode, tray_height, tray_width)
		_touch_controls.set_bottom_margin(margins.y)
		_touch_controls.set_right_margin(margins.x)
	_layout_command_bar(mode, dock)


## Panel-internal density: phones portrait use the compact narrow widgets,
## everything else in the tray uses medium, desktop uses the full layout.
func _panel_mode(mode: String) -> String:
	if mode == "desktop":
		return "wide"
	if mode == "phone_portrait":
		return "narrow"
	return "medium"


func _tray_height(dock: Dictionary) -> float:
	return clampf(size.y * float(dock.get("tray_height_ratio", 0.4)), 240.0, 560.0)


func _sheet_width(_mode: String) -> float:
	return clampf(size.x * 0.44, 300.0, 430.0)


func _hud_height() -> float:
	if _hud == null:
		return 48.0
	return maxf(_hud.size.y, 48.0)


func _apply_content_scale() -> void:
	var window := get_window()
	if window == null:
		return
	var factor := MobileLayout.content_scale_factor(Vector2(window.size))
	if OS.has_feature("android") or OS.has_feature("ios"):
		var physical := Vector2(window.size)
		var stretch := minf(physical.x / 1280.0, physical.y / 720.0)
		if stretch > 0.0:
			factor = clampf(physical.x / (stretch * (480.0 if physical.y > physical.x else 900.0)), 1.0, 5.0)
	if not is_equal_approx(window.content_scale_factor, factor):
		window.content_scale_factor = factor


## Back / Escape closes the topmost overlay before the platform quits the app.
func _input(event: InputEvent) -> void:
	if not event.is_action_pressed("ui_cancel"):
		return
	if _dialogue_panel != null and _dialogue_panel.visible:
		_dialogue_panel.close_panel()
		_dialogue_panel.visible = false
		accept_event()
	elif _management_panel != null and _management_panel.visible:
		_close_management()
		accept_event()
	elif _save_menu != null and _save_menu.visible:
		_close_save_menu()
		accept_event()
	elif _career_panel != null and _career_panel.visible:
		_close_career()
		accept_event()
	elif _tutorial != null and _tutorial.is_active():
		_tutorial.skip()
		accept_event()


func _on_map_tapped(world_position: Vector2) -> void:
	if _city_view == null or _city_view.camera == null or not _simulation.running:
		return
	var zoom := maxf(_city_view.camera.zoom_level(), 0.0001)
	# Fingers are imprecise: use the same generous radius as vehicle picking.
	var tolerance := UnitLayer.hit_radius(zoom, true)
	var best_incident := -1
	var incident_distance := tolerance
	for incident in _simulation.incidents.values():
		if not incident.location_known:
			continue
		var distance: float = incident.position.distance_to(world_position)
		if distance < incident_distance:
			best_incident = incident.id
			incident_distance = distance
	var best_unit := _map_unit_at(world_position)
	var unit_distance := tolerance
	if best_unit >= 0:
		unit_distance = _unit_display_positions.get(best_unit, _simulation.units[best_unit].position).distance_to(world_position)
	if best_incident >= 0 and (best_unit < 0 or incident_distance <= unit_distance):
		var send_id := _selected_unit_id
		_on_incident_selected(best_incident)
		if send_id >= 0 and _simulation.units.has(send_id):
			var selected: Unit = _simulation.units[send_id]
			if selected.is_available():
				var ids: Array[int] = [send_id]
				_on_dispatch_requested(ids)
		return
	if best_unit >= 0:
		_on_unit_selected(best_unit)
		return
	_clear_command_unit()


func _on_touch_zoom(factor: float) -> void:
	if _city_view != null and _city_view.camera != null:
		_city_view.camera.zoom_at(_city_view.size * 0.5, factor)


func _focus_map_on(world_position: Vector2) -> void:
	if _city_view == null or _city_view.camera == null:
		return
	_city_view.camera.centre_on(world_position)


func _on_touch_centre() -> void:
	if _city_view == null or _city_view.camera == null:
		return
	if _selected_unit_id >= 0 and _simulation.units.has(_selected_unit_id):
		_city_view.camera.centre_on(_simulation.units[_selected_unit_id].position)
	elif _selected_incident_id >= 0 and _simulation.incidents.has(_selected_incident_id) and _simulation.incidents[_selected_incident_id].location_known:
		_city_view.camera.centre_on(_simulation.incidents[_selected_incident_id].position)
	else:
		_city_view.camera.fit_to_bounds()


func _on_touch_pause() -> void:
	_on_pause_toggled()


func _on_touch_dispatch() -> void:
	if _selected_incident_id >= 0 and _selected_unit_id >= 0:
		var ids: Array[int] = [_selected_unit_id]
		_on_dispatch_requested(ids)
		_touch_controls.set_dispatch_available(false)


func _update_touch_actions() -> void:
	if _touch_controls != null:
		var can_send := _simulation.incidents.has(_selected_incident_id) and _simulation.units.has(_selected_unit_id)
		if can_send:
			can_send = _simulation.units[_selected_unit_id].is_available()
		_touch_controls.set_dispatch_available(can_send)
	_refresh_command_bar()


## One-line "what to do now" guidance for the HUD.
func _refresh_hint() -> void:
	var hint := ""
	if _simulation.shift_complete:
		hint = "Shift complete - open Tactical to start the next shift"
	elif not _simulation.running:
		hint = "Tap a speed (1x) to start the shift"
	elif _simulation.clock != null and _simulation.clock.paused:
		hint = "Paused - tap II to continue"
	elif _selected_incident_id >= 0 and _simulation.incidents.has(_selected_incident_id):
		var incident: Incident = _simulation.incidents[_selected_incident_id]
		if incident.stage == "reported":
			hint = "Tap a vehicle, then an incident marker to dispatch"
		elif incident.stage == "dispatched":
			hint = "Units en route - use Tactical when they arrive"
		else:
			hint = "Use Tactical actions to resolve the call"
	elif _selected_unit_id >= 0:
		hint = "Tap an incident marker to send the selected unit"
	elif not _simulation.incidents.is_empty():
		hint = "Tap a call on the map or in the Calls list"
	else:
		hint = "Quiet shift - patrols are covering the city"
	_hud.set_hint(hint)


func _place_toasts(mode: String) -> void:
	if _toasts == null:
		return
	var toast_width := minf(ToastFeed.MAX_WIDTH, maxf(size.x - 24.0, 120.0))
	var top := 64.0
	if mode != "desktop":
		top = _hud_height() + 8.0
	_toasts.offset_left = (size.x - toast_width) * 0.5
	_toasts.offset_right = _toasts.offset_left + toast_width
	_toasts.offset_top = top
	_toasts.offset_bottom = top + 240.0


## Keeps the call dialogue reachable and readable in every layout: a modal in
## the middle on desktop, a sheet above the tray on phones, and over the map
## next to the side tray in landscape.
func _place_dialogue(mode: String, _dock: Dictionary) -> void:
	if _dialogue_panel == null:
		return
	_dialogue_panel.set_anchors_preset(Control.PRESET_TOP_LEFT)
	var top := _hud_height() + 4.0
	if mode == "phone_portrait":
		_dialogue_panel.offset_left = 6.0
		_dialogue_panel.offset_right = size.x - 6.0
		_dialogue_panel.offset_bottom = size.y - COMMAND_BAR_HEIGHT - 4.0
		_dialogue_panel.offset_top = maxf(top, size.y * 0.45)
	else:
		var width := minf(340.0, size.x * 0.48)
		_dialogue_panel.offset_left = size.x - width - 4.0
		_dialogue_panel.offset_right = size.x - 4.0
		_dialogue_panel.offset_top = top
		_dialogue_panel.offset_bottom = size.y - 4.0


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
	_place(_dispatch_panel, _left_column)
	_place(_unit_panel, _right_column)
	_place(_tactical_panel, _right_column)
	for panel in [_incident_panel, _dispatch_panel, _unit_panel, _tactical_panel]:
		panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_incident_panel.custom_minimum_size = Vector2(0, 200)
	_dispatch_panel.custom_minimum_size = Vector2(0, 200)
	_unit_panel.custom_minimum_size = Vector2(0, 200)
	_tactical_panel.custom_minimum_size = Vector2(0, 200)


func _place_in_tabs(mode: String, dock: Dictionary) -> void:
	_wide_layer.visible = false
	if _narrow_tabs == null:
		_narrow_tabs = TabContainer.new()
		add_child(_narrow_tabs)
		move_child(_narrow_tabs, _dialogue_panel.get_index())
		_style_mobile_tabs()
	_narrow_tabs.visible = _drawer_open
	_resize_tabs(mode, dock)
	_place(_incident_panel, _narrow_tabs)
	_update_calls_tab_title(_incident_rows.size())
	_place(_unit_panel, _narrow_tabs)
	_place(_dispatch_panel, _narrow_tabs)
	_place(_tactical_panel, _narrow_tabs)
	_place(_more_panel(), _narrow_tabs)


## Docks the tab tray at the bottom on portrait phones and on the right for
## landscape phones/tablets, so the map always keeps a usable area.
func _resize_tabs(mode: String, dock: Dictionary) -> void:
	if _narrow_tabs == null:
		return
	if mode == "phone_portrait":
		_narrow_tabs.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
		_narrow_tabs.offset_left = 0.0
		_narrow_tabs.offset_right = 0.0
		_narrow_tabs.offset_top = -_tray_height(dock)
		_narrow_tabs.offset_bottom = 0.0
	else:
		_narrow_tabs.set_anchors_preset(Control.PRESET_RIGHT_WIDE)
		_narrow_tabs.offset_left = -_sheet_width(mode)
		_narrow_tabs.offset_right = 0.0
		_narrow_tabs.offset_top = _hud_height()
		_narrow_tabs.offset_bottom = 0.0


## Large, thumb-friendly tabs for the phone tray.
func _style_mobile_tabs() -> void:
	# The Calls tab carries a live count ("Calls (3)"), so the five tabs must
	# still fit the narrowest landscape tray (316 px) when it is at its widest.
	# 15 px text with 4 px horizontal padding leaves headroom for two digits.
	_narrow_tabs.add_theme_font_size_override("font_size", 15)
	var selected := UiTheme.box(UiTheme.PANEL_ALT, UiTheme.POLICE, 0)
	selected.border_width_bottom = 3
	_narrow_tabs.add_theme_stylebox_override("tab_selected", UiTheme.padded(selected, 4, 14))
	_narrow_tabs.add_theme_stylebox_override("tab_unselected", UiTheme.padded(UiTheme.box(UiTheme.BACKGROUND), 4, 14))
	_narrow_tabs.add_theme_stylebox_override("tab_hovered", UiTheme.padded(UiTheme.box(UiTheme.PANEL_HOVER), 4, 14))


## Fifth tray tab with the secondary screens so nothing is unreachable on a
## phone. Scrollable so the list never clips on a short landscape tray.
func _more_panel() -> Control:
	if _more_tab != null:
		return _more_tab.get_parent()
	var scroll := ScrollContainer.new()
	scroll.name = "More"
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	_more_tab = VBoxContainer.new()
	_more_tab.name = "MoreList"
	_more_tab.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_more_tab.add_theme_constant_override("separation", 10)
	scroll.add_child(_more_tab)
	# Volume is the most frequently used control here, so it stays above the
	# fold even when the landscape tray is short.
	_audio_button = Button.new()
	_audio_button.custom_minimum_size = Vector2(0, 56)
	_audio_button.add_theme_font_size_override("font_size", 18)
	_audio_button.pressed.connect(_cycle_audio_level)
	UiTheme.style_primary_button(_audio_button)
	_update_audio_button()
	_more_tab.add_child(_audio_button)
	var entries := [
		["TUTORIAL", "Replay the guided call, dispatch and tactics tour", _on_guide_pressed],
		["FLEET", "Rank, stations, vehicles and personnel", _toggle_career],
		["SAVES", "Save or load a campaign", _toggle_save_menu],
	]
	for entry in entries:
		var button := Button.new()
		button.text = str(entry[0])
		button.tooltip_text = str(entry[1])
		button.custom_minimum_size = Vector2(0, 56)
		button.add_theme_font_size_override("font_size", 18)
		UiTheme.style_primary_button(button)
		button.pressed.connect(entry[2])
		_more_tab.add_child(button)
	return scroll


## Cycles the master volume between 100%, 50% and mute on the phone More tab.
func _cycle_audio_level() -> void:
	_audio_level_index = (_audio_level_index + 1) % _audio_levels.size()
	if _audio != null:
		var level := _audio_levels[_audio_level_index]
		for category in ["ui", "sfx", "ambience"]:
			_audio.set_volume(str(category), level)
	_update_audio_button()


func _update_audio_button() -> void:
	var text := "SOUND  %d%%" % roundi(_audio_levels[_audio_level_index] * 100.0)
	if _audio_button != null:
		_audio_button.text = text
		_audio_button.tooltip_text = "Cycle the master volume (100 / 50 / mute)"
	if _hud_audio_button != null:
		_hud_audio_button.text = "SOUND %d%%" % roundi(_audio_levels[_audio_level_index] * 100.0)
		_hud_audio_button.tooltip_text = "Master volume: press to cycle (100 / 50 / mute)"



func _place(panel: Control, parent: Control) -> void:
	if panel.get_parent() == parent:
		return
	if panel.get_parent() != null:
		panel.get_parent().remove_child(panel)
	parent.add_child(panel)


func _build_command_bar() -> void:
	_command_bar = PanelContainer.new()
	_command_bar.name = "MapCommand"
	_command_bar.mouse_filter = Control.MOUSE_FILTER_STOP
	_command_bar.add_theme_stylebox_override("panel", UiTheme.padded(UiTheme.box(UiTheme.PANEL, UiTheme.BORDER, 1, 3), 6, 2))
	add_child(_command_bar)
	move_child(_command_bar, _dialogue_panel.get_index())
	var content := VBoxContainer.new()
	content.add_theme_constant_override("separation", 4)
	_command_bar.add_child(content)
	_command_label = Label.new()
	_command_label.add_theme_font_size_override("font_size", 15)
	_command_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_command_label.clip_text = true
	content.add_child(_command_label)
	var buttons := HBoxContainer.new()
	buttons.add_theme_constant_override("separation", 4)
	content.add_child(buttons)
	_answer_button = _command_button(buttons, "ANSWER", _answer_selected_call)
	_clear_button = _command_button(buttons, "CLEAR", _clear_command_unit)
	_clear_button.hide()
	_drawer_button = _command_button(buttons, "PANEL", _toggle_drawer)
	_locate_button = _command_button(buttons, "MAP", _reset_map_view)
	_refresh_command_bar()

func _command_button(parent: Control, text: String, action: Callable) -> Button:
	var button := Button.new()
	button.text = text
	button.custom_minimum_size = Vector2(0, 44)
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button.add_theme_font_size_override("font_size", 14)
	button.focus_mode = Control.FOCUS_NONE
	button.pressed.connect(action)
	parent.add_child(button)
	return button

## Height reserved at the bottom of the map for the command bar. The bar's
## content minimum is 74 px with phone font scaling, so 72 px let it overlap
## the open tray by 2 px; 76 keeps a gap at every tested resolution.
const COMMAND_BAR_HEIGHT := 76.0

func _layout_command_bar(mode: String, dock: Dictionary) -> void:
	if _command_bar == null:
		return
	var left := 0.0
	var right := 0.0
	var bottom := 0.0
	var top := _hud_height()
	if mode == "phone_portrait":
		bottom = _tray_height(dock) if _drawer_open else 0.0
	elif mode != "desktop":
		right = _sheet_width(mode) if _drawer_open else 0.0
	else:
		left = 336.0
		right = 368.0
		top = maxf(top, 64.0)
	if _narrow_tabs != null and mode != "desktop":
		_narrow_tabs.visible = _drawer_open
	_city_view.offset_left = left
	_city_view.offset_right = -right
	_city_view.offset_top = top
	_city_view.offset_bottom = -bottom - COMMAND_BAR_HEIGHT
	var width := maxf(230.0, minf(430.0, size.x - left - right - 12.0))
	_command_bar.position = Vector2(left + 6.0, size.y - bottom - COMMAND_BAR_HEIGHT)
	_command_bar.size = Vector2(width, COMMAND_BAR_HEIGHT - 2.0)
	_drawer_button.visible = mode != "desktop"
	_drawer_button.text = "HIDE" if _drawer_open else "QUEUE %d" % _simulation.incidents.size()
	# Phones already have the floating centre button; MAP would be a duplicate.
	_locate_button.visible = mode == "desktop"
	_place_dialogue(mode, dock)


func _refresh_command_bar() -> void:
	if _command_bar == null:
		return
	var call: Incident = _simulation.incidents.get(_selected_incident_id)
	var unit: Unit = _simulation.units.get(_selected_unit_id)
	_command_bar.visible = _simulation.running
	var text := "Tap a vehicle, then a call - or drag one onto it"
	if unit != null:
		text = "%s | %s" % [unit.unit_name, "tap a call to send" if unit.is_available() else unit.state.replace("_", " ").to_upper()]
		var target: Incident = _simulation.incidents.get(unit.target_incident_id)
		if target != null and (unit.state == "en_route" or unit.state == "transporting"):
			text += " → %s" % target.public_title()
			var eta := _unit_eta_minutes(unit)
			if eta >= 0.0:
				text += " ~%dm" % maxi(1, roundi(eta))
	elif call != null:
		text = call.public_title() if not call.nature_known else "%s | P%d" % [call.public_title(), call.severity]
	if call != null and unit == null:
		if call.location_known:
			text += " | " + call.address_label().to_upper()
		else:
			text += " | LOCATION UNKNOWN"
		if call.nature_known:
			var district := _simulation.city.district_at(call.position) if _simulation.city != null else ""
			var services: Array[String] = []
			for service in call.definition.services:
				services.append(UiTheme.service_short_name(service))
			if not district.is_empty():
				text += " | " + district
			text += " | " + "/".join(services)
	_command_label.text = text
	_drawer_button.text = "HIDE" if _drawer_open else "QUEUE %d" % _simulation.incidents.size()
	var finished := call == null or _is_dialogue_finished(call.id)
	_answer_button.disabled = finished
	_answer_button.text = "RESUME" if call != null and not finished and _dialogue_incident_id == call.id else "ANSWER"
	_answer_button.visible = call != null
	_clear_button.visible = unit != null
	_clear_button.disabled = unit == null

func _clear_command_unit() -> void:
	_selected_unit_id = -1
	_unit_panel.select(-1)
	_dispatch_panel.clear_selection()
	_update_touch_actions()
	_refresh_hint()

func _answer_selected_call() -> void:
	var incident: Incident = _simulation.incidents.get(_selected_incident_id)
	if incident == null or _is_dialogue_finished(incident.id):
		return
	if _dialogue_incident_id != incident.id:
		_dialogue_panel.begin_call(
			"CALL #%03d" % incident.id,
			incident.caller_label(),
			incident.voice_profile()
		)
	_dialogue_incident_id = incident.id
	_dialogue_panel.show_call(incident.caller_text(), incident.intake_choices())
	if _audio != null:
		_audio.play("radio_squelch")
	if _tutorial != null:
		_tutorial.set_suspended(true)
	_refresh_command_bar()

func _toggle_drawer() -> void:
	_drawer_open = not _drawer_open
	_apply_layout()

func _map_unit_at(world: Vector2) -> int:
	if not _simulation.running or _city_view.camera == null:
		return -1
	var zoom := maxf(_city_view.camera.zoom_level(), 0.001)
	var rows: Array[Dictionary] = []
	for unit in _simulation.units.values():
		rows.append({"id": unit.id, "position": unit.position})
	return UnitLayer.nearest_unit(rows, _unit_display_positions, world, UnitLayer.hit_radius(zoom, true))


## Dragging a vehicle is a dispatch gesture, so only units that can respond
## start a drag. Busy vehicles are still selectable through [method _map_unit_at].
func _map_drag_unit_at(world: Vector2) -> int:
	var id := _map_unit_at(world)
	if id < 0 or not _simulation.units.has(id):
		return -1
	return id if _simulation.units[id].is_available() else -1

func _on_unit_dropped(unit_id: int, world: Vector2) -> void:
	if not _simulation.units.has(unit_id):
		return
	_on_unit_selected(unit_id)
	var best := -1
	var distance := UnitLayer.hit_radius(maxf(_city_view.camera.zoom_level(), 0.0001), true)
	for call in _simulation.incidents.values():
		if not call.location_known:
			continue
		var d: float = call.position.distance_to(world)
		if d < distance:
			best = call.id
			distance = d
	if best >= 0:
		_on_incident_selected(best)
		var ids: Array[int] = [unit_id]
		_on_dispatch_requested(ids)

func _reset_map_view() -> void:
	if _city_view != null and _city_view.camera != null:
		_city_view.camera.fit_to_bounds()
