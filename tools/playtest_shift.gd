extends SceneTree
## Complete scripted career shift driven through the real UI.
##
## Boots the real scene, starts a career shift, and keeps taking calls the way a
## player would: select the call row, answer the caller dialogue, tick units in
## Dispatch, press DISPATCH, wait for arrival and run the enabled Tactical
## actions until the call closes, then take the next one - until the shift
## goals complete. It verifies the end-of-shift summary and the NEXT SHIFT
## button with real pointer input.
##
## Usage (needs a display, e.g. under xvfb-run):
##   xvfb-run -a godot --path . -s tools/playtest_shift.gd -- \
##       --sizes 480x900,900x480,1280x720 --out /tmp/opencode/playtest-shift
##
## Exit code 0 = every size completed a shift, 1 = a check failed.

const CALL_GUARD := 14
const ACTION_GUARD := 400

var _checks := 0
var _failures: Array[String] = []
var _shell: Control = null
var _out_dir := "/tmp/opencode/playtest-shift"
var _sizes: Array[Vector2i] = [Vector2i(480, 900), Vector2i(900, 480), Vector2i(1280, 720)]
var _size_labels: Array[String] = ["portrait", "landscape", "desktop"]


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var index := 0
	while index < args.size():
		match str(args[index]):
			"--out":
				index += 1
				if index < args.size():
					_out_dir = str(args[index])
			"--sizes":
				index += 1
				if index < args.size():
					_sizes = []
					for part in str(args[index]).split(",", false):
						var dims := part.split("x")
						if dims.size() == 2:
							_sizes.append(Vector2i(int(dims[0]), int(dims[1])))
		index += 1
	DirAccess.make_dir_recursive_absolute(_out_dir)
	_run.call_deferred()


func _run() -> void:
	for size in _sizes:
		var label := _label_for_size(size)
		await _play_shift(size, label)
	_finish()


func _label_for_size(size: Vector2i) -> String:
	match size:
		Vector2i(480, 900):
			return "portrait"
		Vector2i(900, 480):
			return "landscape"
		Vector2i(1280, 720):
			return "desktop"
	return "%dx%d" % [size.x, size.y]


func _play_shift(size: Vector2i, label: String) -> void:
	print("--- full shift %s %dx%d ---" % [label, size.x, size.y])
	var shell := await _boot(size)
	var sim = shell._simulation
	_check(not sim.shift_complete, "%s shift starts incomplete" % label)
	var shift_start_minutes: float = sim.clock.total_minutes
	var xp_before: int = sim.career.xp

	# Pause is a real toggle on the HUD.
	await _click(shell._hud._pause_button)
	_check(sim.clock.paused, "%s HUD pause button pauses the clock" % label)
	await _click(shell._hud._pause_button)
	_check(not sim.clock.paused, "%s HUD pause button resumes the clock" % label)

	var speed_button: Button = shell._hud._speed_button_by_value.get(4.0)
	await _click(speed_button)
	_check(sim.running and is_equal_approx(sim.clock.speed, 4.0), "%s shift runs at 4x" % label)

	var calls_seen := 0
	var calls_resolved := 0
	var calls_failed := 0
	var handled: Dictionary = {}
	var stats := {"max_concurrent": 0, "seen": {}}
	var shot_incoming := false
	var shot_dispatch := false
	var shot_tactical := false
	while not sim.shift_complete and calls_seen < CALL_GUARD:
		var incident := await _next_call(shell, handled, stats)
		if incident == null:
			_check(false, "%s a call arrives for call %d" % [label, calls_seen + 1])
			break
		handled[incident.id] = true
		calls_seen += 1
		print("  call %d: %s (id %d, services %s)" % [calls_seen, incident.definition.title, incident.id, str(incident.definition.services)])
		if not shot_incoming:
			shot_incoming = true
			await _save("incoming_%s" % label)
		var outcome := await _work_call(shell, incident, label, not shot_dispatch, not shot_tactical, stats)
		shot_dispatch = shot_dispatch or outcome.get("saw_dispatch", false)
		shot_tactical = shot_tactical or outcome.get("saw_tactical", false)
		if bool(outcome.get("resolved", false)):
			calls_resolved += 1
		elif bool(outcome.get("closed", false)):
			calls_failed += 1
		# Let the result card settle, then move on with NEXT CALL. The
		# end-of-shift summary is verified below instead of being skipped.
		await _frames(4)
		if not sim.shift_complete and shell._tactical_panel.result_visible():
			await _click(shell._tactical_panel._next_button)

	print("  calls seen %d, resolved %d, failed %d, shift complete %s" % [
		calls_seen, calls_resolved, calls_failed, str(sim.shift_complete)
	])
	var shift_minutes: float = sim.clock.total_minutes - shift_start_minutes
	var max_concurrent := int(stats.get("max_concurrent", 0))
	var distinct_calls := (stats.get("seen", {}) as Dictionary).size()
	print("  shift metrics: %.0f game minutes, max %d concurrent calls, %d distinct calls, XP +%d, bonus $%d" % [
		shift_minutes, max_concurrent, distinct_calls, sim.career.xp - xp_before, roundi(sim.shift_bonus)
	])
	_check(max_concurrent >= 2, "%s the shift paces simultaneous calls" % label)
	_check(distinct_calls >= 3, "%s a shift produces a varied call mix" % label)
	_check(sim.career.xp > xp_before, "%s the shift awards career XP" % label)
	_check(sim.shift_bonus > 0.0, "%s completing the shift pays a bonus" % label)
	_check(sim.shift_complete, "%s shift completes within %d calls" % [label, CALL_GUARD])
	if sim.shift_complete:
		_check(sim.clock.paused, "%s shift completion pauses the clock" % label)
		await _focus_tab(shell, shell._tactical_panel)
		await _frames(4)
		_check(shell._tactical_panel.result_visible(), "%s shift summary card is visible" % label)
		_check(shell._tactical_panel._next_button.text == "NEXT SHIFT", "%s summary offers NEXT SHIFT" % label)
		_check(
			shell._tactical_panel._result_detail.text.contains("shift bonus"),
			"%s summary shows the completion bonus" % label
		)
		_check(shell._tactical_panel._fleet_button.visible, "%s summary offers fleet management" % label)
		await _save("shift_summary_%s" % label)
		await _click(shell._tactical_panel._fleet_button)
		_check(shell._career_panel.visible, "%s MANAGE FLEET opens the career screen" % label)
		await _click(shell._career_panel._close_button)
		_check(not shell._career_panel.visible, "%s career screen closes again" % label)
		var shift_signal := [0]
		shell._tactical_panel.next_shift_requested.connect(func() -> void: shift_signal[0] += 1)
		await _click(shell._tactical_panel._next_button)
		_check(shift_signal[0] == 1, "%s NEXT SHIFT emits the request" % label)
		_check(not sim.shift_complete, "%s NEXT SHIFT clears the summary" % label)
		_check(not sim.clock.paused, "%s NEXT SHIFT resumes the clock" % label)
		await _save("next_shift_%s" % label)
	else:
		await _save("shift_incomplete_%s" % label)
	shell.queue_free()
	await _frames(6)


## Records queue pressure and every call ever seen for the shift metrics.
func _sample_stats(sim, stats: Dictionary) -> void:
	stats["max_concurrent"] = maxi(int(stats.get("max_concurrent", 0)), sim.incidents.size())
	var seen: Dictionary = stats.get("seen", {})
	for open_id in sim.incidents.keys():
		seen[open_id] = true
	stats["seen"] = seen


## Waits for a call that has not been worked yet, or ticks time until one arrives.
## Prefers the most urgent call the station can actually staff right now - a
## player triages by both severity and whether a free unit exists - and records
## queue pressure in `stats` for the shift metrics.
func _next_call(shell: Control, handled: Dictionary, stats: Dictionary = {}) -> Incident:
	var sim = shell._simulation
	for i in 1200:
		_sample_stats(sim, stats)
		var best: Incident = null
		var best_ready := false
		for incident in sim.incidents.values():
			if handled.has(incident.id):
				continue
			var ready := _can_staff(sim, incident)
			var more_urgent := false
			if best == null:
				more_urgent = true
			elif ready != best_ready:
				more_urgent = ready
			elif incident.severity > best.severity:
				more_urgent = true
			elif incident.severity == best.severity and incident.danger > best.danger:
				more_urgent = true
			if more_urgent:
				best = incident
				best_ready = ready
		if best != null:
			return best
		sim.tick(1.0)
		await process_frame
	return null


## True when a free unit exists for every service the call needs and there are
## enough free units in total for its required team.
func _can_staff(sim, incident: Incident) -> bool:
	var free := {}
	for unit in sim.units.values():
		if unit.is_available():
			free[unit.service] = int(free.get(unit.service, 0)) + 1
	var total := 0
	for service in incident.definition.services:
		var count := int(free.get(service, 0))
		if count <= 0:
			return false
		total += count
	return total >= int(incident.definition.required_units)


## One complete call: select, dialogue, dispatch, arrival, tactical resolution.
func _work_call(shell: Control, incident: Incident, label: String, shot_dispatch: bool, shot_tactical: bool, stats: Dictionary = {}) -> Dictionary:
	var outcome := {"closed": false, "resolved": false, "saw_dispatch": false, "saw_tactical": false}
	var sim = shell._simulation
	var incident_id := incident.id

	# Select the call through its row in the Calls list.
	await _focus_tab(shell, shell._incident_panel)
	var row: Button = shell._incident_panel._row_buttons.get(incident_id)
	# The list refreshes on the UI cadence; wait for the new call to appear.
	for i in 180:
		if is_instance_valid(row):
			break
		await process_frame
		row = shell._incident_panel._row_buttons.get(incident_id)
	if not is_instance_valid(row):
		_check(false, "%s call row exists for the selected call" % label)
		return outcome
	# The calls list is scrollable; bring the row into the viewport first, like
	# a player would, otherwise the click lands outside the clipped list.
	_scroll_into_view(row)
	await _frames(2)
	# Rows are rebuilt when the queue changes; never click a freed button.
	row = shell._incident_panel._row_buttons.get(incident_id)
	if is_instance_valid(row):
		await _click(row)
	if shell._selected_incident_id != incident_id:
		# One retry: the row may have been re-sorted between scroll and tap.
		row = shell._incident_panel._row_buttons.get(incident_id)
		if is_instance_valid(row):
			_scroll_into_view(row)
			await _frames(2)
			row = shell._incident_panel._row_buttons.get(incident_id)
			if is_instance_valid(row):
				await _click(row)
	_check(shell._selected_incident_id == incident_id, "%s tapping the call row selects it" % label)
	if shell._selected_incident_id != incident_id:
		var live: Button = shell._incident_panel._row_buttons.get(incident_id)
		var hovered: Control = root.gui_get_hovered_control()
		print("  row tap missed call %d: row=%s rect=%s hovered=%s incident_alive=%s" % [
			incident_id,
			str(live != null),
			str(live.get_global_rect() if live != null else Rect2()),
			str(hovered.name if hovered != null else "<none>"),
			str(sim.incidents.has(incident_id)),
		])
	if not sim.incidents.has(incident_id):
		outcome["closed"] = true
		return outcome

	# Calls do not open automatically: ANSWER is the explicit action, exactly
	# like the phone command bar.
	if not shell._dialogue_panel.visible:
		if shell._answer_button == null or shell._answer_button.disabled:
			print("  ANSWER blocked: selected=%d button=%s disabled=%s text=%s" % [
				shell._selected_incident_id,
				str(shell._answer_button != null),
				str(shell._answer_button.disabled if shell._answer_button != null else true),
				str(shell._answer_button.text if shell._answer_button != null else ""),
			])
		await _click(shell._answer_button)
	if not shell._dialogue_panel.visible and sim.incidents.has(incident_id):
		var pending: Incident = sim.incidents[incident_id]
		print("  ANSWER did not open call %d: caller_left=%s nature=%s location=%s dialogue_finished=%s answers=%d button_enabled=%s" % [
			incident_id,
			str(pending.caller_left),
			str(pending.nature_known),
			str(pending.location_known),
			str(pending.dialogue != null and pending.dialogue.is_finished()),
			pending.intake_choices().size(),
			str(shell._answer_button != null and not shell._answer_button.disabled),
		])
	_check(shell._dialogue_panel.visible or not sim.incidents.has(incident_id), "%s ANSWER opens the caller dialogue" % label)

	# Answer every intake question and dialogue node with real taps.
	var guard := 0
	while shell._dialogue_panel.visible and guard < 24:
		var choice := _first_button(shell._dialogue_panel._choices_box)
		if choice == null:
			break
		await _click(choice)
		guard += 1
	_check(not shell._dialogue_panel.visible, "%s caller dialogue completes" % label)

	# Dispatch: wait briefly for a free unit, then tick + send. A player does
	# not stand still for an hour - if the station is empty the call is left
	# for later and another call is worked instead.
	await _focus_tab(shell, shell._dispatch_panel)
	var available := 0
	for i in 45:
		available = shell._dispatch_panel._available.size()
		if available > 0:
			break
		_sample_stats(sim, stats)
		sim.tick(1.0)
		await process_frame
	if available <= 0:
		print("  no unit available for call %d; leaving it for later" % incident_id)
		return outcome
	# The player ticks units one by one; there is no auto-team button. Tick
	# enough units for the call's required team, one per needed service first.
	var covered := {}
	for unit_id in incident.assigned_units:
		if sim.units.has(unit_id):
			covered[sim.units[unit_id].service] = true
	var ticked_ids := await _tick_team(shell, incident, covered)
	_check(not ticked_ids.is_empty(), "%s units are ticked individually" % label)
	var dispatch_button: Button = shell._dispatch_panel._dispatch_button
	if dispatch_button == null or dispatch_button.disabled or not dispatch_button.is_visible_in_tree():
		print("  dispatch blocked: button=%s disabled=%s visible=%s selected=%s available=%d" % [
			str(dispatch_button != null),
			str(dispatch_button.disabled if dispatch_button != null else true),
			str(dispatch_button.is_visible_in_tree() if dispatch_button != null else false),
			str(shell._dispatch_panel.selected_unit_ids()),
			available,
		])
	await _click(dispatch_button)
	# A unit may be taken by another call between the refresh and the tap. The
	# game warns and keeps the call open; wait for a free unit and retry.
	var attempts := 0
	while incident.assigned_units.is_empty() and attempts < 2 and sim.incidents.has(incident_id):
		attempts += 1
		for i in 30:
			_sample_stats(sim, stats)
			sim.tick(1.0)
		await _frames(2)
		await _tick_team(shell, incident, covered)
		await _click(shell._dispatch_panel._dispatch_button)
	if not sim.incidents.has(incident_id):
		# The call closed while the team was being assembled; the dispatch
		# button correctly disables for a closed call.
		outcome["closed"] = true
		return outcome
	_check(not incident.assigned_units.is_empty(), "%s DISPATCH assigns units" % label)
	outcome["saw_dispatch"] = true
	if shot_dispatch:
		await _save("dispatch_%s" % label)
	if incident.assigned_units.is_empty():
		return outcome

	# Fast-forward the world until the first unit arrives (no UI needed).
	var first_unit := int(incident.assigned_units[0])
	for i in 1200:
		if not sim.incidents.has(incident_id):
			break
		if sim.units.has(first_unit) and sim.units[first_unit].state == "on_scene":
			break
		_sample_stats(sim, stats)
		sim.tick(1.0)
	if not sim.incidents.has(incident_id):
		outcome["closed"] = true
		return outcome
	var on_scene: bool = sim.units.has(first_unit) and sim.units[first_unit].state == "on_scene"
	_check(on_scene, "%s unit arrives on scene" % label)
	if not on_scene:
		return outcome
	await _frames(8)
	await _focus_tab(shell, shell._tactical_panel)
	await _frames(4)
	# The first unit on scene may be the wrong service for this call; keep
	# watching as the rest of the team arrives instead of declaring failure on
	# one frame.
	var first_action: Button = null
	for i in 90:
		if not sim.incidents.has(incident_id):
			break
		shell._show_incident(sim.incidents[incident_id])
		await _frames(1)
		first_action = _first_enabled_action(shell)
		if first_action != null:
			break
		_sample_stats(sim, stats)
		sim.tick(1.0)
	_check(first_action != null or not sim.incidents.has(incident_id), "%s a tactical action unlocks on arrival" % label)
	if first_action == null and sim.incidents.has(incident_id):
		var stuck: Incident = sim.incidents[incident_id]
		var reasons: Array[String] = []
		for action_row in shell._tactical_panel._actions:
			reasons.append("%s:%s" % [str(action_row.get("id", "")), str(action_row.get("reason", ""))])
		print("  no action for call %d: stage=%s on_scene=%s actions=%s assigned=%s" % [
			incident_id, stuck.stage, str(sim.services_on_scene(stuck)), str(reasons), str(stuck.assigned_units)
		])
	outcome["saw_tactical"] = first_action != null
	if shot_tactical:
		await _save("tactical_%s" % label)

	# Work the scene with real action taps until the call or shift closes.
	for i in ACTION_GUARD:
		if not sim.incidents.has(incident_id) or sim.shift_complete:
			break
		await _focus_tab(shell, shell._tactical_panel)
		# The call can close while the tab is being focused; never index a
		# freed incident.
		if not sim.incidents.has(incident_id) or sim.shift_complete:
			break
		shell._show_incident(sim.incidents[incident_id])
		await _frames(2)
		var action := _first_enabled_action(shell)
		if action != null:
			await _click(action)
		else:
			_sample_stats(sim, stats)
			sim.tick(2.0)
		await process_frame
	outcome["closed"] = not sim.incidents.has(incident_id)
	if outcome["closed"]:
		var detail: String = shell._tactical_panel._result_detail.text
		# The end-of-shift summary can replace the call report; both are a
		# successful close from the player's point of view.
		outcome["resolved"] = detail.contains("Reward") or detail.contains("resolved")
		print("  call %d closed (%s): %s" % [incident_id, "resolved" if outcome["resolved"] else "failed", detail])
	else:
		print("  call %d did not close inside the action guard" % incident_id)
	return outcome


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
	if shell._tutorial != null and shell._tutorial.is_active():
		shell._tutorial.skip()
		await _frames(4)
	return shell


## Ticks units like a player assembling a team: first one per needed service,
## then extra units until the call's required team size is covered. Re-reads
## the checkbox list before every tap because the panel refreshes, and only
## counts a unit once the checkbox really reports as selected.
func _tick_team(shell: Control, incident: Incident, covered: Dictionary) -> Array[int]:
	var ids: Array[int] = []
	var needed: Array = incident.definition.services
	var required := maxi(needed.size(), int(incident.definition.required_units))
	for service in needed:
		if covered.has(service):
			continue
		var id := await _tick_one_unit(shell, [service])
		if id > 0:
			ids.append(id)
			covered[service] = true
	var assigned := incident.assigned_units.size() + ids.size()
	while assigned < required:
		var id := await _tick_one_unit(shell, needed)
		if id <= 0:
			break
		ids.append(id)
		assigned += 1
	return ids


## Taps the first free unit of one of `services` and verifies it stayed ticked.
func _tick_one_unit(shell: Control, services: Array) -> int:
	for attempt in 3:
		for row in shell._dispatch_panel._available:
			var service := str(row.get("service", ""))
			if not services.has(service):
				continue
			var id := int(row.get("id", 0))
			if shell._dispatch_panel.selected_unit_ids().has(id):
				return id
			var box: CheckBox = shell._dispatch_panel._checkboxes.get(id)
			if box == null or not is_instance_valid(box) or not box.is_visible_in_tree():
				continue
			_scroll_into_view(box)
			await _frames(1)
			box = shell._dispatch_panel._checkboxes.get(id)
			if box == null or not is_instance_valid(box):
				continue
			await _click(box)
			if shell._dispatch_panel.selected_unit_ids().has(id):
				return id
		await _frames(2)
	return -1


func _focus_tab(shell: Control, panel: Control) -> void:
	# The phone shell starts with the queue drawer closed (minimal HUD), so a
	# player taps QUEUE before using a tray tab. Do the same here.
	if shell._narrow_tabs != null and not shell._narrow_tabs.visible:
		await _click(shell._drawer_button)
	if shell._narrow_tabs != null and shell._narrow_tabs.visible:
		shell._narrow_tabs.current_tab = panel.get_index()
	await _frames(2)


## Scrolls the nearest ScrollContainer so `control` is inside its viewport.
func _scroll_into_view(control: Control) -> void:
	if control == null:
		return
	var parent := control.get_parent()
	while parent != null and not (parent is ScrollContainer):
		parent = parent.get_parent()
	if parent is ScrollContainer:
		(parent as ScrollContainer).ensure_control_visible(control)


func _first_enabled_action(shell: Control) -> Button:
	if shell._tactical_panel == null:
		return null
	for child in shell._tactical_panel._actions_box.get_children():
		if child is Button and not child.disabled and child.is_visible_in_tree():
			return child
	return null


func _first_button(parent: Node) -> Button:
	if parent == null:
		return null
	for child in parent.get_children():
		if child is Button and child.is_visible_in_tree():
			return child
	return null


func _click(control: Control) -> bool:
	if control == null or not is_instance_valid(control) or not control.is_visible_in_tree():
		return false
	var pos := _to_window(control.get_global_rect().get_center())
	var motion := InputEventMouseMotion.new()
	motion.position = pos
	motion.global_position = pos
	Input.parse_input_event(motion)
	await process_frame
	if not is_instance_valid(control):
		return false
	var press := InputEventMouseButton.new()
	press.button_index = MOUSE_BUTTON_LEFT
	press.pressed = true
	press.position = pos
	press.global_position = pos
	Input.parse_input_event(press)
	await process_frame
	if not is_instance_valid(control):
		return false
	var release := InputEventMouseButton.new()
	release.button_index = MOUSE_BUTTON_LEFT
	release.pressed = false
	release.position = pos
	release.global_position = pos
	Input.parse_input_event(release)
	await _frames(3)
	return true


func _to_window(pos: Vector2) -> Vector2:
	var logical := _shell.size if _shell != null else Vector2(root.size)
	if logical.x <= 0.0 or logical.y <= 0.0:
		return pos
	var window := Vector2(DisplayServer.window_get_size())
	return pos * (window / logical)


func _frames(count: int) -> void:
	for i in count:
		await process_frame


func _save(label: String) -> void:
	await RenderingServer.frame_post_draw
	var image := root.get_texture().get_image()
	if image == null:
		return
	var path := "%s/%s.png" % [_out_dir, label]
	image.save_png(path)
	print("  saved ", path)


func _check(condition: bool, label: String) -> void:
	_checks += 1
	if not condition:
		_failures.append(label)
		print("FAIL ", label)


func _finish() -> void:
	print("Shift playtest checks: %d, failures: %d" % [_checks, _failures.size()])
	for failure in _failures:
		print("  FAILED: ", failure)
	quit(0 if _failures.is_empty() else 1)
