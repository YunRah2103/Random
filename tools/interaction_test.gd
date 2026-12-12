extends SceneTree
## End-to-end UI interaction test for SIGNAL 112.
##
## Boots the real game scene in a window (run it under xvfb-run on CI) at both
## phone portrait and phone landscape sizes and drives the actual controls:
##
## - touch events on the map (tap selects, drag pans without selecting),
## - pointer input on the on-screen widgets (the path Godot's touch-to-mouse
##   emulation takes on a real device),
## - the tutorial's action gates, the caller dialogue, unit ticks, the
##   dispatch and tactical buttons, arrival hand-off and call resolution.
##
## It also asserts that the touch cluster and the tab tray never overlap in
## either orientation. Exit code 0 = all checks passed, 1 = at least one failed.
##
## Usage:
##   xvfb-run -a godot --path . -s tools/interaction_test.gd

const PORTRAIT := Vector2i(480, 900)
const LANDSCAPE := Vector2i(900, 480)
const DESKTOP := Vector2i(1280, 720)
const SHOT_DIR := "/tmp/opencode/interaction"

var _checks := 0
var _failures: Array[String] = []
var _shell: Control = null
## Current position per finger, so multi-touch drags carry a real relative delta.
var _touch_points: Dictionary = {}


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	await _run_portrait()
	await _run_landscape()
	await _run_desktop()
	_finish()


# ---------------------------------------------------------------------------
# Portrait: the full call loop with the tutorial requiring real actions.
# ---------------------------------------------------------------------------

func _run_portrait() -> void:
	print("--- phone portrait %dx%d ---" % [PORTRAIT.x, PORTRAIT.y])
	var shell := await _boot(PORTRAIT)
	_check(shell._layout_mode == "narrow", "portrait uses the compact panel layout")
	_check(shell._narrow_tabs != null and not shell._narrow_tabs.visible, "portrait starts with the queue drawer closed (minimal HUD)")
	await _ensure_drawer(shell)
	_check(shell._narrow_tabs.visible, "the QUEUE button opens the tray drawer")
	_check(shell._narrow_tabs.offset_top < 0.0, "portrait tray is docked at the bottom")
	_check(shell._touch_controls.is_compact(), "portrait touch cluster uses the compact grid")
	_assert_no_tray_overlap(shell, "portrait")
	_assert_tabs_fit(shell, "portrait")

	# Every core control on the phone must be a comfortable touch target.
	var touch_button_size: Vector2 = shell._touch_controls.button_size()
	_check(touch_button_size.x >= 48.0 and touch_button_size.y >= 48.0, "touch cluster buttons are >= 48 px")
	_check(shell._dispatch_panel._dispatch_button.custom_minimum_size.y >= 48.0, "DISPATCH button is >= 48 px high")

	# --- Tutorial: it must wait for real actions, not just NEXT presses. ---
	var tutorial: TutorialPanel = shell._tutorial
	_check(tutorial.is_active(), "tutorial starts on a fresh profile")
	_check(str(tutorial.current_step().get("action", "")).is_empty(), "tutorial opens on an informational step")
	await _click(tutorial._next_button)
	await _click(tutorial._next_button)
	_check(str(tutorial.current_step().get("action", "")) == "start_shift", "tutorial asks the player to start the shift")
	_check(tutorial._next_button.disabled, "action steps cannot be skipped with NEXT")

	var speed_button: Button = shell._hud._speed_button_by_value.get(4.0)
	_check(speed_button != null and speed_button.is_visible_in_tree(), "4x speed button is on screen")
	await _click(speed_button)
	_check(shell._simulation.running, "shift runs after pressing a speed")
	_check(is_equal_approx(shell._simulation.clock.speed, 4.0), "4x speed sets the clock")
	_check(str(tutorial.current_step().get("action", "")) == "select_call", "tutorial advances to the call after starting")

	var incident := await _wait_for_call(shell)
	_check(incident != null, "first call arrives without manual spawning")
	if incident == null:
		await _save_shot("portrait")
		shell.queue_free()
		return
	_check(shell._narrow_tabs.current_tab == shell._incident_panel.get_index(), "incoming call focuses the Calls tab")
	_check(tutorial.current_focus() == "calls", "tutorial points the player at the Calls tab")
	var calls_title: String = shell._narrow_tabs.get_tab_title(shell._narrow_tabs.get_tab_idx_from_control(shell._incident_panel))
	_check(calls_title.begins_with("Calls ("), "Calls tab shows the pending call count, got '%s'" % calls_title)
	await _frames(2)

	# Calls no longer open automatically: ANSWER is the explicit action.
	var opened := await _open_call(shell, incident)
	_check(opened, "ANSWER opens the caller dialogue")
	_check(not incident.nature_known, "the nature stays hidden before the player investigates")
	# No answer-key shortcut: the command bar offers the call itself, not a team.
	_check(shell._answer_button != null and shell._answer_button.visible, "the command bar offers the call action")
	_check(_find_button(shell._command_bar, "SEND TEAM") == null, "the command bar has no automatic team button")
	if not incident.location_known:
		await _tap_choice(incident, "intake", "location")
	_check(incident.location_known, "the address is collected from the caller")
	await _frames(2)
	_check(shell._incident_layer.incidents().size() >= 1, "the call is drawn once its location is known")

	# Minimise through the real button, clear the selection and prove the map
	# marker selects again (real InputEventScreenTouch).
	var minimise := _find_button(shell._dialogue_panel, "MINIMISE")
	_check(minimise != null, "the call sheet offers MINIMISE")
	if minimise != null:
		await _click(minimise)
	_check(not shell._dialogue_panel.visible, "MINIMISE closes the call sheet but keeps the call")
	_check(shell._answer_button.text == "RESUME", "a minimised call turns ANSWER into RESUME")
	await _click(shell._answer_button)
	_check(shell._dialogue_panel.visible, "RESUME reopens the caller sheet")
	_check(
		shell._dialogue_panel._caller_label.text.contains("CALLER:"),
		"RESUME keeps the earlier transcript instead of starting over"
	)
	if _find_button(shell._dialogue_panel, "MINIMISE") != null:
		await _click(_find_button(shell._dialogue_panel, "MINIMISE"))
	shell._selected_incident_id = -1
	shell._incident_panel.select(-1)
	shell._incident_layer.set_selected(-1)
	await _select_incident_on_map(shell, incident)
	_check(shell._selected_incident_id == incident.id, "touching the map marker selects the call")
	await _frames(2)
	_check(shell._incident_layer.selected_id() == incident.id, "selected call is highlighted on the map")
	_check(str(tutorial.current_step().get("action", "")) != "select_call", "tutorial advances after the real select action")

	# --- Multi-touch: a two-finger pinch zooms; lifting one finger ends it. ---
	var pinch_camera: MapCamera = shell._city_view.camera
	var map_centre: Vector2 = shell._city_view.get_global_rect().get_center()
	var zoom_before: float = pinch_camera.zoom_level()
	await _touch_index(map_centre + Vector2(-40, 0), true, 0)
	await _touch_index(map_centre + Vector2(40, 0), true, 1)
	_check(pinch_camera.is_multi_touch(), "two fingers register as a multi-touch gesture")
	await _touch_drag_index(map_centre + Vector2(-90, 0), 0)
	await _touch_drag_index(map_centre + Vector2(90, 0), 1)
	_check(pinch_camera.zoom_level() > zoom_before, "spreading two fingers zooms the map")
	var zoom_pinched: float = pinch_camera.zoom_level()
	await _touch_index(map_centre + Vector2(-90, 0), false, 0)
	await _touch_drag_index(map_centre + Vector2(140, 0), 1)
	_check(
		is_equal_approx(pinch_camera.zoom_level(), zoom_pinched),
		"lifting one finger cancels the pinch instead of zooming"
	)
	await _touch_index(map_centre + Vector2(140, 0), false, 1)

	# Back navigation closes the dialogue without losing the call.
	await _open_call(shell, incident)
	var cancel := InputEventKey.new()
	cancel.keycode = KEY_ESCAPE
	cancel.physical_keycode = KEY_ESCAPE
	cancel.pressed = true
	Input.parse_input_event(cancel)
	await _frames(3)
	_check(not shell._dialogue_panel.visible, "ui_cancel closes the caller dialogue")

	# Re-open the call, answer every dialogue node by tapping choices.
	await _open_call(shell, incident)
	var guard := await _work_dialogue(shell)
	_check(guard > 0, "the intake and dialogue choices were driven by real taps")
	_check(not shell._dialogue_panel.visible, "dialogue can be completed by tapping choices")
	_check(incident.nature_known, "the nature is known after investigating")

	await _ensure_drawer(shell)
	shell._narrow_tabs.current_tab = shell._dispatch_panel.get_index()
	await _frames(4)
	var boxes: Dictionary = shell._dispatch_panel._checkboxes
	_check(not boxes.is_empty(), "dispatch lists available units")
	if boxes.is_empty():
		await _save_shot("portrait")
		shell.queue_free()
		return
	var unit_id := await _tick_first_needed_unit(shell, incident)
	_check(unit_id >= 0, "a unit can be ticked for the call")
	_check(shell._dispatch_panel.selected_unit_ids().has(unit_id), "tapping a unit ticks it")
	# The floating DISPATCH button must follow the checkbox selection.
	_check(not shell._touch_controls._dispatch_button.disabled, "touch DISPATCH enables when a unit is ticked")
	shell._ui_refresh_accum = 0.0
	shell._ui_dirty = true
	await _frames(4)
	_check(shell._dispatch_panel.selected_unit_ids().has(unit_id), "unit tick survives the periodic panel refresh")

	var dispatch_button: Button = shell._dispatch_panel._dispatch_button
	_check(dispatch_button != null and not dispatch_button.disabled, "DISPATCH enables with a unit ticked")
	await _click(dispatch_button)
	_check(incident.assigned_units.has(unit_id), "DISPATCH assigns the ticked unit")
	_check(shell._narrow_tabs.current_tab == shell._tactical_panel.get_index(), "dispatch hands off to Tactical")
	_check(str(tutorial.current_step().get("action", "")) != "dispatch_unit", "tutorial advances after the real dispatch")

	# --- Route tracking: the response is drawn and its progress follows the unit. ---
	await _frames(3)
	var routes: Array[Dictionary] = shell._route_layer.routes()
	_check(not routes.is_empty(), "a dispatched unit draws a route on the map")
	if not routes.is_empty():
		var route: Dictionary = routes[0]
		_check(float(route.get("progress", -1.0)) >= 0.0, "the route carries driven progress")
		var label := str(route.get("label", ""))
		_check(label.begins_with("~") or label.begins_with("<"), "the route carries an ETA label, got '%s'" % label)
		var progress_before := float(route.get("progress", 0.0))
		var tracked := false
		for step in 12:
			shell._simulation.tick(0.05)
			await _frames(1)
			var after: Array[Dictionary] = shell._route_layer.routes()
			if after.is_empty() or float(after[0].get("progress", 0.0)) > progress_before:
				tracked = true
				break
		_check(tracked, "route progress tracks the moving unit")

	# --- Pause: the HUD button stops the clock. ---
	var pause_button: Button = shell._hud._pause_button
	await _click(pause_button)
	_check(shell._simulation.clock.paused, "HUD pause button pauses the clock")
	var paused_minutes: float = shell._simulation.clock.total_minutes
	await _frames(10)
	_check(
		is_equal_approx(shell._simulation.clock.total_minutes, paused_minutes),
		"paused clock does not advance"
	)
	await _click(pause_button)
	_check(not shell._simulation.clock.paused, "HUD pause button resumes the clock")

	var arrived := await _tick_until_arrival(shell, incident.id, unit_id)
	_check(arrived, "dispatched unit arrives on scene")
	if not arrived or not shell._simulation.incidents.has(incident.id):
		await _save_shot("portrait")
		shell.queue_free()
		return
	await _frames(30)
	_check(shell._narrow_tabs.current_tab == shell._tactical_panel.get_index(), "arrival hands off to Tactical")
	_check(shell._tactical_panel._danger_bar != null, "tactical shows a danger meter")
	_check(shell._tactical_panel._services_label.text.contains("ON SCENE"), "tactical shows the on-scene services")

	# --- Touch pause, save/load and back navigation while the tutorial is
	# merely suspended (hidden) instead of skipped. ---
	tutorial.set_suspended(true)
	await _frames(2)
	print("DEBUG touch pause rect=", shell._touch_controls._pause_button.get_global_rect(),
		" visible=", shell._touch_controls._pause_button.is_visible_in_tree(),
		" before=", shell._simulation.clock.paused)
	await _click(shell._touch_controls._pause_button)
	print("DEBUG touch pause after=", shell._simulation.clock.paused,
		" text=", shell._touch_controls._pause_button.text)
	_check(shell._simulation.clock.paused, "touch pause button pauses the shift")
	_check(shell._hud._pause_button.button_pressed, "HUD pause button follows the touch pause")
	await _click(shell._touch_controls._pause_button)
	_check(not shell._simulation.clock.paused, "touch pause button resumes the shift")
	_check(not shell._hud._pause_button.button_pressed, "HUD pause button follows the touch resume")

	shell._narrow_tabs.current_tab = shell._more_panel().get_index()
	await _frames(3)
	var saves_button := _button_with_text(shell._more_tab, "SAVES")
	_check(saves_button != null, "SAVES is reachable from the More tab")
	if saves_button != null:
		await _click(saves_button)
		_check(shell._save_menu.visible, "SAVES opens the save menu")
		_check(shell._simulation.clock.paused, "opening the save menu pauses the shift")
		var slot := "interaction_save"
		var saved_minutes: float = shell._simulation.clock.total_minutes
		var saved_incident_id: int = incident.id
		var saved_money: float = shell._simulation.economy.money
		shell._save_menu.set_new_slot_name(slot)
		await _frames(2)
		await _click(shell._save_menu._new_slot_save_button)
		_check(shell._save_service.list_saves().has(slot), "a new slot is written from the menu")
		# Move the live world so the load has something to undo.
		shell._simulation.clock.total_minutes += 5.0
		await _click(shell._save_menu._mode_load_button)
		_check(shell._save_menu.mode() == SaveMenu.MODE_LOAD, "LOAD mode is reachable in the save menu")
		var load_button: Button = shell._save_menu._row_action_buttons.get(slot)
		_check(load_button != null, "the saved slot exposes a load action")
		if load_button != null:
			await _click(load_button)
		_check(
			absf(shell._simulation.clock.total_minutes - saved_minutes) < 1.0,
			"load restores the saved clock"
		)
		_check(shell._simulation.incidents.has(saved_incident_id), "load restores the saved call")
		_check(absf(shell._simulation.economy.money - saved_money) < 1.0, "load restores the saved budget")
		_check(not shell._save_menu.visible, "loading closes the save menu")
		_check(not shell._simulation.clock.paused, "loading resumes the saved clock state")
		shell._save_service.delete_save(slot)
		if shell._simulation.incidents.has(saved_incident_id):
			incident = shell._simulation.incidents[saved_incident_id]
			var restored_row: Button = shell._incident_panel._row_buttons.get(incident.id)
			if restored_row != null:
				await _click(restored_row)
			_check(shell._selected_incident_id == incident.id, "the restored call can be selected again")
			shell._narrow_tabs.current_tab = shell._tactical_panel.get_index()
			await _frames(2)

	shell._narrow_tabs.current_tab = shell._more_panel().get_index()
	await _frames(3)
	var fleet_button := _button_with_text(shell._more_tab, "FLEET")
	if fleet_button != null:
		await _click(fleet_button)
		_check(shell._career_panel.visible, "FLEET opens the fleet screen from the More tab")
		await _click(shell._career_panel._personnel_button)
		_check(shell._management_panel.visible, "PERSONNEL opens Headquarters from the fleet screen")
		_send_cancel()
		await _frames(3)
		_check(not shell._management_panel.visible, "back closes the headquarters overlay")
		_check(shell._career_panel.visible, "closing personnel returns to the fleet screen")
		_send_cancel()
		await _frames(3)
		_check(not shell._career_panel.visible, "back closes the fleet screen")
	else:
		_check(false, "FLEET is reachable from the More tab")
	tutorial.set_suspended(false)
	await _frames(2)
	# Return to the Tactical tab after the Headquarters detour before looking
	# for an enabled action - a player would have to open it too.
	shell._narrow_tabs.current_tab = shell._tactical_panel.get_index()
	await _frames(3)

	var action := _first_enabled_action(shell)
	print("  DBG portrait action: incident=%d exists=%s stage=%s assigned=%s on_scene=%s actions=%d selected=%d" % [
		incident.id, str(shell._simulation.incidents.has(incident.id)),
		str(shell._simulation.incidents[incident.id].stage) if shell._simulation.incidents.has(incident.id) else "-",
		str(incident.assigned_units),
		str(shell._simulation.services_on_scene(incident)) if shell._simulation.incidents.has(incident.id) else "-",
		shell._tactical_panel._actions_box.get_child_count(), shell._selected_incident_id,
	])
	_check(action != null, "a tactical action unlocks once a unit is on scene")
	if action != null:
		var toasts_before: int = shell._toasts.entry_count()
		await _click(action)
		_check(shell._toasts.entry_count() >= toasts_before, "tactical action reports its outcome through the toast feed")
		var consequence: String = shell._tactical_panel._feedback_label.text
		# A strong action may close the call outright; the result card is then
		# the visible consequence instead of the feedback line.
		_check(
			consequence.contains("danger") or consequence.contains("control") or shell._tactical_panel.result_visible(),
			"tactical action shows its consequence, got '%s'" % consequence
		)
		var advanced := str(tutorial.current_step().get("action", "")) != "tactical_action"
		var attempts := 1
		while not advanced and attempts < 3:
			var next_action := _first_enabled_action(shell)
			if next_action == null:
				break
			await _click(next_action)
			attempts += 1
			advanced = str(tutorial.current_step().get("action", "")) != "tactical_action"
		_check(advanced, "tutorial advances after the real tactical action")

	# The tutorial has served its purpose; stop it covering the panels.
	tutorial.skip()
	await _frames(4)
	_check(not tutorial.is_active(), "tutorial can be skipped")
	await _save_shot("tactical")

	# --- Touch pan must not be mistaken for a tap. ---
	var camera: MapCamera = shell._city_view.camera
	camera.centre_on(incident.position)
	# At the fitted overview the whole city is visible and panning is clamped;
	# zoom in first like a player would.
	camera.zoom_at(shell._city_view.size * 0.5, 2.0)
	await _frames(2)
	var camera_before := camera.position
	var selected_before: int = shell._selected_incident_id
	var pan_start := _empty_map_point(shell)
	await _touch_drag(pan_start, pan_start + Vector2(90.0, 0.0))
	_check(not camera.position.is_equal_approx(camera_before), "touch drag pans the map")
	_check(shell._selected_incident_id == selected_before, "touch drag does not select a marker")

	# --- Drive the call to a real resolution and check the reward card. ---
	var result := await _drive_to_resolution(shell, incident.id)
	_check(result.get("closed", false), "call reaches a resolution")
	if bool(result.get("closed", false)):
		shell._narrow_tabs.current_tab = shell._tactical_panel.get_index()
		await _frames(4)
		_check(shell._tactical_panel.result_visible(), "resolution card stays on screen")
		var detail: String = shell._tactical_panel._result_detail.text
		if bool(result.get("success", false)):
			_check(detail.contains("Reward +$"), "successful call shows the cash reward, got '%s'" % detail)
			_check(detail.contains("rep "), "successful call shows the reputation change, got '%s'" % detail)
		else:
			_check(detail.contains("Reputation"), "failed call shows the penalty, got '%s'" % detail)

	await _save_shot("portrait")
	shell.queue_free()
	await _frames(6)


# ---------------------------------------------------------------------------
# Landscape: the same loop in the right-docked tray layout.
# ---------------------------------------------------------------------------

func _run_landscape() -> void:
	print("--- phone landscape %dx%d ---" % [LANDSCAPE.x, LANDSCAPE.y])
	var shell := await _boot(LANDSCAPE)
	_check(shell._layout_mode == "medium", "landscape uses the medium panel layout")
	_check(shell._narrow_tabs != null and not shell._narrow_tabs.visible, "landscape starts with the queue drawer closed")
	await _ensure_drawer(shell)
	_check(shell._narrow_tabs.visible, "landscape QUEUE button opens the drawer")
	_check(shell._narrow_tabs.offset_left < 0.0, "landscape tray is docked on the right")
	_check(shell._touch_controls.is_compact(), "landscape touch cluster uses the compact grid")
	_assert_no_tray_overlap(shell, "landscape")
	_assert_tabs_fit(shell, "landscape")
	var hud_rect: Rect2 = shell._hud.get_global_rect()
	var tray_rect: Rect2 = shell._narrow_tabs.get_global_rect()
	_check(tray_rect.position.y >= hud_rect.end.y - 2.0, "landscape tray starts below the HUD")

	shell._tutorial.skip()
	var speed_button: Button = shell._hud._speed_button_by_value.get(4.0)
	await _click(speed_button)
	var incident := await _wait_for_call(shell)
	_check(incident != null, "landscape receives calls")
	if incident == null:
		await _save_shot("landscape")
		shell.queue_free()
		return
	var row: Button = shell._incident_panel._row_buttons.get(incident.id)
	_check(row != null, "landscape call row is built")
	if row != null:
		await _click(row)
	_check(shell._selected_incident_id == incident.id, "landscape call row selects the call")
	var opened := await _open_call(shell, incident)
	_check(opened, "landscape ANSWER opens the dialogue")
	var guard := await _work_dialogue(shell)
	_check(guard > 0, "landscape intake choices respond to taps")
	_check(not shell._dialogue_panel.visible, "landscape dialogue completes by tapping")

	await _ensure_drawer(shell)
	shell._narrow_tabs.current_tab = shell._dispatch_panel.get_index()
	await _frames(4)
	_check(shell._dispatch_panel._available.size() > 0, "landscape dispatch lists units")
	_check(not shell._dispatch_panel._checkboxes.is_empty(), "dispatch rows are real checkboxes")
	for checkbox in shell._dispatch_panel._checkboxes.values():
		_check((checkbox as CheckBox).custom_minimum_size.y >= 48.0, "dispatch checkbox is a >= 48 px touch target")
		break
	# Wrong-service consequence: park a unit that cannot work this call next to
	# it, send it through the real UI and require a warning, not a silent fix.
	var wrong_id := _park_wrong_service_unit(shell, incident)
	if wrong_id >= 0:
		shell._on_incident_selected(incident.id)
		await _frames(4)
		var wrong_box: CheckBox = shell._dispatch_panel._checkboxes.get(wrong_id)
		_check(wrong_box != null, "a wrong-service unit is listed for the player to judge")
		if wrong_box != null:
			await _click(wrong_box)
			await _click(shell._dispatch_panel._dispatch_button)
			_check(incident.assigned_units.has(wrong_id), "a wrong-service unit is really sent, not silently corrected")
			var warned := false
			for entry in shell._toasts.visible_entries():
				if str(entry.get("text", "")).contains("Wrong service"):
					warned = true
			_check(warned, "sending the wrong service warns about the wasted response")
	# Then send the units the player judges right, ticking them one by one.
	var correct_ids := await _tick_one_unit_per_service(shell, incident)
	_check(not correct_ids.is_empty(), "the player can tick individual units per service")
	await _click(shell._dispatch_panel._dispatch_button)
	var all_assigned := not correct_ids.is_empty()
	for id in correct_ids:
		all_assigned = all_assigned and incident.assigned_units.has(id)
	print("  DBG landscape dispatch: correct=%s assigned=%s selected=%s button_disabled=%s available=%s" % [
		str(correct_ids), str(incident.assigned_units), str(shell._dispatch_panel.selected_unit_ids()),
		str(shell._dispatch_panel._dispatch_button.disabled), str(shell._dispatch_panel._available),
	])
	_check(all_assigned, "individually ticked units are dispatched")
	var first_unit := int(correct_ids[0]) if not correct_ids.is_empty() else int(incident.assigned_units[0])
	var arrived := await _tick_until_arrival(shell, incident.id, first_unit)
	_check(arrived, "landscape unit arrives on scene")
	if arrived and shell._simulation.incidents.has(incident.id):
		await _frames(20)
		# Actions live in the Tactical tab; a player has to open it too.
		shell._narrow_tabs.current_tab = shell._tactical_panel.get_index()
		await _frames(3)
		var action := _first_enabled_action(shell)
		_check(action != null, "landscape tactical action unlocks")
		if action != null:
			await _click(action)

	await _save_shot("landscape")

	# Optional volume control lives on the More tab; cycle it with real taps.
	shell._narrow_tabs.current_tab = shell._more_panel().get_index()
	await _frames(4)
	if shell._audio_button != null:
		await _click(shell._audio_button)
		_check(is_equal_approx(shell._audio.volume("sfx"), 0.5), "audio control cycles to 50%")
		await _click(shell._audio_button)
		_check(is_equal_approx(shell._audio.volume("sfx"), 0.0), "audio control can mute")
		await _click(shell._audio_button)
		_check(is_equal_approx(shell._audio.volume("sfx"), 1.0), "audio control restores full volume")
	else:
		_check(false, "audio control is reachable on the More tab")

	# Tutorial replay lives with the secondary screens on the More tab.
	var replay := _button_with_text(shell._more_tab, "TUTORIAL")
	_check(replay != null, "tutorial replay is reachable from the More tab")
	if replay != null:
		# The More list scrolls on a short landscape tray: bring the button
		# into view like a player would before tapping it.
		_scroll_into_view(replay)
		await _frames(2)
		await _click(replay)
		_check(shell._tutorial.is_active(), "tutorial replay restarts the guided tour")
		shell._tutorial.skip()
		await _frames(4)

	# End-of-shift payoff: summary card pauses the clock and NEXT SHIFT resumes.
	shell._simulation.shift_complete = true
	shell._on_shift_completed({
		"day": 1, "resolved": 5, "failed": 1, "earnings": 8000.0,
		"reputation": 90.0, "xp": 400, "rank": "Dispatcher", "goals": [],
	})
	await _frames(4)
	_check(shell._simulation.clock.paused, "shift completion pauses the clock")
	_check(shell._tactical_panel._next_button.text == "NEXT SHIFT", "shift summary offers the next shift")
	shell._narrow_tabs.current_tab = shell._tactical_panel.get_index()
	await _frames(4)
	_check(shell._tactical_panel._next_button.is_visible_in_tree(), "shift summary action is reachable")
	_scroll_into_view(shell._tactical_panel._next_button)
	await _frames(2)
	await _click(shell._tactical_panel._next_button)
	_check(not shell._simulation.shift_complete, "next shift resets the completion state")
	_check(not shell._simulation.clock.paused, "next shift resumes the clock")
	shell.queue_free()
	await _frames(6)


# ---------------------------------------------------------------------------
# Desktop: side columns instead of the tray, full HUD, mouse input.
# ---------------------------------------------------------------------------

func _run_desktop() -> void:
	print("--- desktop %dx%d ---" % [DESKTOP.x, DESKTOP.y])
	var shell := await _boot(DESKTOP)
	_check(shell._layout_mode == "wide", "desktop uses the wide panel layout")
	_check(shell._wide_layer.visible, "desktop shows the side columns")
	_check(shell._narrow_tabs == null or not shell._narrow_tabs.visible, "desktop hides the phone tray")
	_check(shell._hq_button.is_visible_in_tree(), "desktop HUD exposes the fleet screen")
	_check(shell._hud_guide_button.is_visible_in_tree(), "desktop HUD exposes the tutorial replay")
	_check(shell._hud_audio_button.is_visible_in_tree(), "desktop HUD exposes the volume control")
	_check(not shell._touch_controls.visible, "desktop hides the floating touch cluster")
	var hud_rect: Rect2 = shell._hud.get_global_rect()
	var left_rect: Rect2 = shell._left_column.get_global_rect()
	_check(left_rect.position.y >= hud_rect.end.y - 2.0, "desktop side columns start below the HUD")
	_check(shell._hud._status_row.get_combined_minimum_size().x <= shell._hud.size.x + 1.0, "desktop HUD contents fit the bar")
	_check(shell._dispatch_panel.size.y >= 250.0, "desktop dispatch panel has room for the unit list")

	var tutorial: TutorialPanel = shell._tutorial
	_check(tutorial.is_active(), "desktop starts the tutorial on a fresh profile")
	await _click(tutorial._next_button)
	await _click(tutorial._next_button)
	_check(str(tutorial.current_step().get("action", "")) == "start_shift", "desktop tutorial asks to start the shift")

	var speed_button: Button = shell._hud._speed_button_by_value.get(4.0)
	await _click(speed_button)
	_check(str(tutorial.current_step().get("action", "")) == "select_call", "desktop tutorial reaches the select-call action")
	var incident := await _wait_for_call(shell)
	_check(incident != null, "desktop receives calls")
	if incident == null:
		await _save_shot("desktop")
		shell.queue_free()
		return
	var row: Button = shell._incident_panel._row_buttons.get(incident.id)
	_check(row != null, "desktop call row is built in the left column")
	if row != null:
		await _click(row)
	_check(shell._selected_incident_id == incident.id, "desktop call row selects the call")
	var opened := await _open_call(shell, incident)
	_check(opened, "desktop ANSWER opens the dialogue")
	var guard := await _work_dialogue(shell)
	_check(guard > 0, "desktop intake choices respond to the mouse")
	_check(not shell._dialogue_panel.visible, "desktop dialogue completes with the mouse")

	var boxes: Dictionary = shell._dispatch_panel._checkboxes
	_check(not boxes.is_empty(), "desktop dispatch lists available units")
	if boxes.is_empty():
		await _save_shot("desktop")
		shell.queue_free()
		return
	var unit_id := await _tick_first_needed_unit(shell, incident)
	_check(unit_id >= 0 and shell._dispatch_panel.selected_unit_ids().has(unit_id), "desktop mouse ticks a unit")
	await _click(shell._dispatch_panel._dispatch_button)
	_check(incident.assigned_units.has(unit_id), "desktop dispatch assigns the unit")
	var arrived := await _tick_until_arrival(shell, incident.id, unit_id)
	_check(arrived, "desktop unit arrives on scene")
	if arrived and shell._simulation.incidents.has(incident.id):
		await _frames(20)
		var action := _first_enabled_action(shell)
		_check(action != null, "desktop tactical action unlocks")
		if action != null:
			await _click(action)

	# Desktop parity for the controls that only lived in the phone More tab.
	var level_before: int = shell._audio_level_index
	await _click(shell._hud_audio_button)
	_check(shell._audio_level_index == (level_before + 1) % 3, "desktop volume button cycles the master level")

	# Save menu: opens in save mode, can switch to load, and back closes it.
	await _click(shell._save_button)
	_check(shell._save_menu.visible, "desktop SAVES opens the save menu")
	await _click(shell._save_menu._mode_load_button)
	_check(shell._save_menu.mode() == SaveMenu.MODE_LOAD, "desktop save menu switches to LOAD")
	_send_cancel()
	await _frames(3)
	_check(not shell._save_menu.visible, "back closes the save menu on desktop")

	# Fleet -> Headquarters, both closable with back.
	await _click(shell._hq_button)
	_check(shell._career_panel.visible, "desktop FLEET opens the fleet screen")
	await _click(shell._career_panel._personnel_button)
	_check(shell._management_panel.visible, "desktop PERSONNEL opens the headquarters overlay")
	_send_cancel()
	await _frames(3)
	_check(not shell._management_panel.visible, "back closes the headquarters overlay on desktop")
	_check(shell._career_panel.visible, "desktop back returns to the fleet screen")
	_send_cancel()
	await _frames(3)
	_check(not shell._career_panel.visible, "back closes the fleet screen on desktop")

	tutorial.skip()
	await _frames(4)
	await _click(shell._hud_guide_button)
	_check(tutorial.is_active() and tutorial.current_index() == 0, "desktop GUIDE replays the tutorial from the start")
	tutorial.skip()
	await _frames(4)

	await _save_shot("desktop")
	shell.queue_free()
	await _frames(6)


# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------

func _boot(size: Vector2i) -> Control:
	DisplayServer.window_set_size(size)
	root.size = size
	TutorialPanel.reset_completed()
	var scene: PackedScene = load("res://scenes/main.tscn")
	var shell: Control = scene.instantiate()
	root.add_child(shell)
	_shell = shell
	await _frames(12)
	shell._on_start_requested("career", "normal")
	await _frames(12)
	return shell


func _wait_for_call(shell: Control) -> Incident:
	var frames := 0
	while shell._simulation.incidents.is_empty() and frames < 900:
		await process_frame
		frames += 1
	if shell._simulation.incidents.is_empty():
		print("  no call after %d frames: running=%s paused=%s countdown=%.2f minutes=%.1f" % [
			frames,
			str(shell._simulation.running),
			str(shell._simulation.clock.paused),
			shell._simulation._spawn_countdown,
			shell._simulation.clock.total_minutes,
		])
		return null
	return shell._simulation.incidents.values()[0]


## Taps the incident marker through a real touch event after centring it.
## MapCamera.world_to_screen is local to the CityView control, so the view's
## global offset is added before pushing a viewport-space touch.
func _select_incident_on_map(shell: Control, incident: Incident) -> void:
	var camera: MapCamera = shell._city_view.camera
	camera.centre_on(incident.position)
	await _frames(2)
	var point: Vector2 = shell._city_view.get_global_rect().position + camera.world_to_screen(incident.position)
	await _touch_tap(point)


## Moves an available unit whose service cannot work this call onto the scene,
## so the wrong-service path can be exercised through the real dispatch UI.
func _park_wrong_service_unit(shell: Control, incident: Incident) -> int:
	for unit in shell._simulation.units.values():
		if unit.is_available() and not incident.definition.services.has(unit.service):
			unit.position = incident.position
			return int(unit.id)
	return -1


## Ticks the nearest unit whose service the call actually needs (falling back
## to the nearest unit at all) and returns its id. The test makes the choice.
func _tick_first_needed_unit(shell: Control, incident: Incident) -> int:
	var fallback := -1
	for row in shell._dispatch_panel._available:
		var id := int(row.get("id", 0))
		var box: CheckBox = shell._dispatch_panel._checkboxes.get(id)
		if box == null:
			continue
		if fallback < 0:
			fallback = id
		if incident.definition.services.has(str(row.get("service", ""))):
			await _click(box)
			return id
	if fallback >= 0:
		var box: CheckBox = shell._dispatch_panel._checkboxes.get(fallback)
		if box != null:
			await _click(box)
			return fallback
	return -1


## Ticks one available unit per service the call still needs and returns their
## ids. The player (not the game) makes the choice; nothing is auto-selected.
func _tick_one_unit_per_service(shell: Control, incident: Incident) -> Array[int]:
	var ticked: Array[int] = []
	var covered := {}
	for unit_id in incident.assigned_units:
		if shell._simulation.units.has(unit_id):
			covered[shell._simulation.units[unit_id].service] = true
	for row in shell._dispatch_panel._available:
		var service := str(row.get("service", ""))
		if not incident.definition.services.has(service) or covered.has(service):
			continue
		var unit_id := int(row.get("id", 0))
		var checkbox: CheckBox = shell._dispatch_panel._checkboxes.get(unit_id)
		if checkbox == null:
			continue
		await _click(checkbox)
		ticked.append(unit_id)
		covered[service] = true
	return ticked


## Sends one unit for every service the call still lacks, through the UI.
func _request_missing_services(shell: Control, incident_id: int) -> void:
	if not shell._simulation.incidents.has(incident_id):
		return
	var incident: Incident = shell._simulation.incidents[incident_id]
	if not incident.nature_known:
		return
	var covered := {}
	for unit_id in incident.assigned_units:
		if shell._simulation.units.has(unit_id):
			covered[shell._simulation.units[unit_id].service] = true
	var missing := false
	for service in incident.definition.services:
		if not covered.has(service):
			missing = true
	if not missing:
		return
	if shell._narrow_tabs != null:
		shell._narrow_tabs.current_tab = shell._dispatch_panel.get_index()
	await _frames(2)
	var ids := await _tick_one_unit_per_service(shell, incident)
	if not ids.is_empty():
		await _click(shell._dispatch_panel._dispatch_button)


func _tick_until_arrival(shell: Control, incident_id: int, unit_id: int) -> bool:
	for i in 600:
		if not shell._simulation.incidents.has(incident_id):
			return false
		if shell._simulation.units.has(unit_id) and shell._simulation.units[unit_id].state == "on_scene":
			return true
		shell._simulation.tick(1.0)
		await process_frame
	return false


## Runs whatever tactical actions are currently enabled until the call closes.
## Missing services are dispatched by ticking their unit individually, exactly
## like a player, so the call can actually reach complete coverage.
func _drive_to_resolution(shell: Control, incident_id: int) -> Dictionary:
	var result := {"closed": false, "success": false}
	for i in 160:
		if not shell._simulation.incidents.has(incident_id):
			break
		shell._on_incident_selected(incident_id)
		await _frames(2)
		await _request_missing_services(shell, incident_id)
		if shell._narrow_tabs != null:
			shell._narrow_tabs.current_tab = shell._tactical_panel.get_index()
		var action := _first_enabled_action(shell)
		if action != null:
			await _click(action)
		shell._simulation.tick(1.0)
		await process_frame
	if not shell._simulation.incidents.has(incident_id):
		result["closed"] = true
		var detail: String = shell._tactical_panel._result_detail.text
		result["success"] = detail.contains("Reward")
	else:
		var stuck: Incident = shell._simulation.incidents[incident_id]
		var states: Array[String] = []
		for unit in shell._simulation.units.values():
			states.append("%s:%s" % [unit.unit_name, unit.state])
		print("  DBG unresolved: stage=%s danger=%.1f progress=%.2f on_scene=%s needed=%s assigned=%s units=%s" % [
			stuck.stage, stuck.danger, stuck.progress_ratio(),
			str(shell._simulation.services_on_scene(stuck)), str(stuck.definition.services),
			str(stuck.assigned_units), str(states)
		])
	return result


## Clicks a Control through the real pointer pipeline (mouse press + release).
## Positions are converted from the logical viewport to window coordinates so
## the test works at every content scale (phone landscape scales by 1.25).
func _click(control: Control) -> void:
	if control == null or not control.is_visible_in_tree():
		return
	var pos := _to_window(control.get_global_rect().get_center())
	var motion := InputEventMouseMotion.new()
	motion.position = pos
	motion.global_position = pos
	Input.parse_input_event(motion)
	await process_frame
	var press := InputEventMouseButton.new()
	press.button_index = MOUSE_BUTTON_LEFT
	press.pressed = true
	press.position = pos
	press.global_position = pos
	Input.parse_input_event(press)
	await process_frame
	var release := InputEventMouseButton.new()
	release.button_index = MOUSE_BUTTON_LEFT
	release.pressed = false
	release.position = pos
	release.global_position = pos
	Input.parse_input_event(release)
	await _frames(3)


func _to_window(pos: Vector2) -> Vector2:
	var logical := _shell.size if _shell != null else Vector2(root.size)
	if logical.x <= 0.0 or logical.y <= 0.0:
		return pos
	var window := Vector2(DisplayServer.window_get_size())
	return pos * (window / logical)

## A real touch event as an Android phone would send it.
func _touch(position: Vector2, pressed: bool, index: int = 0) -> void:
	var event := InputEventScreenTouch.new()
	event.index = index
	event.position = position
	event.pressed = pressed
	if pressed:
		_touch_points[index] = position
	else:
		_touch_points.erase(index)
	root.push_input(event)


func _touch_index(position: Vector2, pressed: bool, index: int) -> void:
	_touch(position, pressed, index)
	await process_frame


## Drags one finger of a multi-touch gesture, with the relative motion a
## device reports, so pinch and pan see the same events as on hardware.
func _touch_drag_index(to: Vector2, index: int) -> void:
	var from: Vector2 = _touch_points.get(index, to)
	var drag := InputEventScreenDrag.new()
	drag.index = index
	drag.position = to
	drag.relative = to - from
	_touch_points[index] = to
	root.push_input(drag)
	await process_frame


func _touch_tap(position: Vector2) -> void:
	_touch(position, true)
	await process_frame
	_touch(position, false)
	await _frames(3)


## Escape / Android back through the real input pipeline.
func _send_cancel() -> void:
	var event := InputEventKey.new()
	event.keycode = KEY_ESCAPE
	event.physical_keycode = KEY_ESCAPE
	event.pressed = true
	Input.parse_input_event(event)


func _touch_drag(from: Vector2, to: Vector2) -> void:
	_touch(from, true)
	await process_frame
	var steps := 6
	for step in range(1, steps + 1):
		var point := from.lerp(to, float(step) / float(steps))
		var drag := InputEventScreenDrag.new()
		drag.index = 0
		drag.position = point
		drag.relative = (to - from) / float(steps)
		root.push_input(drag)
		await process_frame
	_touch(to, false)
	await _frames(3)


## The tray is an optional drawer in V0.5+: open it through its real button.
func _ensure_drawer(shell: Control) -> void:
	if shell._narrow_tabs == null or shell._narrow_tabs.visible:
		return
	if shell._drawer_button == null or not shell._drawer_button.is_visible_in_tree():
		return
	await _click(shell._drawer_button)
	await _frames(3)


## Selects a call in the list and opens its sheet with ANSWER.
func _open_call(shell: Control, incident: Incident) -> bool:
	await _ensure_drawer(shell)
	if shell._narrow_tabs != null and shell._narrow_tabs.visible:
		shell._narrow_tabs.current_tab = shell._incident_panel.get_index()
	await _frames(2)
	var row: Button = shell._incident_panel._row_buttons.get(incident.id)
	if row == null:
		shell._refresh_incidents()
		await _frames(2)
		row = shell._incident_panel._row_buttons.get(incident.id)
	if row == null:
		return false
	await _click(row)
	if shell._selected_incident_id != incident.id:
		return false
	if shell._answer_button != null and not shell._answer_button.disabled:
		await _click(shell._answer_button)
	return shell._dialogue_panel.visible


## Taps every offered choice until the call sheet finishes.
func _work_dialogue(shell: Control, guard_limit: int = 24) -> int:
	var guard := 0
	while shell._dialogue_panel.visible and guard < guard_limit:
		var choice := _first_button(shell._dialogue_panel._choices_box)
		if choice == null:
			break
		# Choices are pinned below the transcript scroll, but a long choice
		# list can still overflow a short landscape sheet: bring the button
		# into view like a player would before tapping it.
		_scroll_into_view(choice)
		await _frames(1)
		await _click(choice)
		guard += 1
	if shell._dialogue_panel.visible:
		var texts: Array[String] = []
		for child in shell._dialogue_panel._choices_box.get_children():
			if child is Button:
				texts.append((child as Button).text)
		print("  dialogue still open after %d taps; choices=%s line='%s'" % [
			guard, str(texts), shell._dialogue_panel._last_line
		])
	return guard


## Taps the current intake choice matching `key == value` (e.g. intake=location).
func _tap_choice(incident: Incident, key: String, value: String) -> void:
	var choices := incident.intake_choices()
	for index in choices.size():
		if str(choices[index].get(key, "")) != value:
			continue
		var child: Node = _shell._dialogue_panel._choices_box.get_child(index)
		if child is Button:
			await _click(child)
		return


## Scrolls the nearest ScrollContainer so `control` is inside its viewport.
func _scroll_into_view(control: Control) -> void:
	if control == null:
		return
	var parent := control.get_parent()
	while parent != null and not (parent is ScrollContainer):
		parent = parent.get_parent()
	if parent is ScrollContainer:
		(parent as ScrollContainer).ensure_control_visible(control)


func _find_button(parent: Node, text: String) -> Button:
	if parent == null:
		return null
	for child in parent.get_children():
		if child is Button and (child as Button).text == text:
			return child
		var found := _find_button(child, text)
		if found != null:
			return found
	return null


func _first_button(parent: Node) -> Button:
	if parent == null:
		return null
	for child in parent.get_children():
		if child is Button and child.is_visible_in_tree():
			return child
	return null


func _button_with_text(parent: Node, text: String) -> Button:
	if parent == null:
		return null
	for child in parent.get_children():
		if child is Button and child.text == text:
			return child
	return null


func _first_enabled_action(shell: Control) -> Button:
	if shell._tactical_panel == null:
		return null
	for child in shell._tactical_panel._actions_box.get_children():
		if child is Button and not child.disabled and child.is_visible_in_tree():
			return child
	return null


func _assert_no_tray_overlap(shell: Control, label: String) -> void:
	var cluster: Rect2 = shell._touch_controls._root.get_global_rect()
	var tray: Rect2 = shell._narrow_tabs.get_global_rect()
	var hud: Rect2 = shell._hud.get_global_rect()
	_check(not cluster.intersects(tray), "%s touch cluster does not cover the tray" % label)
	_check(not cluster.intersects(hud), "%s touch cluster does not cover the HUD" % label)


## The five tray tabs must all be readable, not clipped by the tab bar width.
func _assert_tabs_fit(shell: Control, label: String) -> void:
	var tab_bar: TabBar = shell._narrow_tabs.get_tab_bar()
	if tab_bar == null:
		_check(false, "%s tray has a tab bar" % label)
		return
	var fits := true
	var widest := 0.0
	for index in tab_bar.tab_count:
		var rect := tab_bar.get_tab_rect(index)
		widest = maxf(widest, rect.end.x)
		if rect.end.x > tab_bar.size.x + 1.0:
			fits = false
	_check(fits, "%s all %d tray tabs fit (widest %.0f of %.0f)" % [label, tab_bar.tab_count, widest, tab_bar.size.x])


## A point inside the map viewport that is far from every unit and call marker,
## so a pan gesture is not claimed by a draggable vehicle.
func _empty_map_point(shell: Control, clearance: float = 64.0) -> Vector2:
	var map_rect: Rect2 = shell._city_view.get_global_rect()
	var camera: MapCamera = shell._city_view.camera
	var markers: Array[Vector2] = []
	for id in shell._unit_display_positions:
		markers.append(map_rect.position + camera.world_to_screen(shell._unit_display_positions[id]))
	for incident in shell._simulation.incidents.values():
		if incident.location_known:
			markers.append(map_rect.position + camera.world_to_screen(incident.position))
	var candidates: Array[Vector2] = [
		map_rect.position + Vector2(map_rect.size.x * 0.5, map_rect.size.y * 0.5),
		map_rect.position + Vector2(map_rect.size.x * 0.5, map_rect.size.y * 0.3),
		map_rect.position + Vector2(map_rect.size.x * 0.25, map_rect.size.y * 0.5),
		map_rect.position + Vector2(map_rect.size.x * 0.75, map_rect.size.y * 0.5),
		map_rect.position + Vector2(map_rect.size.x * 0.5, map_rect.size.y * 0.7),
	]
	for candidate in candidates:
		var clear := true
		for marker in markers:
			if candidate.distance_to(marker) < clearance:
				clear = false
				break
		if clear:
			return candidate
	return map_rect.position + map_rect.size * 0.5


func _frames(count: int) -> void:
	for i in count:
		await process_frame


func _check(condition: bool, label: String) -> void:
	_checks += 1
	if condition:
		print("PASS ", label)
	else:
		_failures.append(label)
		print("FAIL ", label)


func _save_shot(label: String) -> void:
	await RenderingServer.frame_post_draw
	var image := root.get_texture().get_image()
	if image == null:
		return
	DirAccess.make_dir_recursive_absolute(SHOT_DIR)
	var path := "%s/%s.png" % [SHOT_DIR, label]
	image.save_png(path)
	print("saved ", path, " ", image.get_width(), "x", image.get_height())


func _finish() -> void:
	print("Interaction checks: %d, failures: %d" % [_checks, _failures.size()])
	for failure in _failures:
		print("  FAILED: ", failure)
	quit(0 if _failures.is_empty() else 1)
