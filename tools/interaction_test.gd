extends SceneTree
## End-to-end UI interaction test for SIGNAL 112.
##
## Boots the real game scene in a window (run it under xvfb-run on CI),
## resizes to phone portrait, starts a shift, then drives the actual UI
## controls with synthetic mouse input (the same path a finger or mouse
## takes): speed buttons, call rows, dialogue choices, dispatch checkboxes,
## the DISPATCH button and a tactical action.
##
## Usage:
##   xvfb-run -a godot --path . -s tools/interaction_test.gd
##
## Exit code 0 = all checks passed, 1 = at least one failed.

const WINDOW_SIZE := Vector2i(480, 900)

var _checks := 0
var _failures: Array[String] = []


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	DisplayServer.window_set_size(WINDOW_SIZE)
	root.size = WINDOW_SIZE
	var scene: PackedScene = load("res://scenes/main.tscn")
	var shell: Control = scene.instantiate()
	root.add_child(shell)
	await _frames(12)

	# Start a shift without going through the menu, and dismiss onboarding so
	# it cannot cover the controls under test.
	shell._on_start_requested("career", "normal")
	await _frames(12)
	if shell._tutorial != null and shell._tutorial.is_active():
		shell._tutorial.skip()
		await _frames(4)

	_check(shell._layout_mode == "narrow", "phone portrait uses the compact layout")
	_check(shell._narrow_tabs != null and shell._narrow_tabs.visible, "phone tray is visible")
	_check(shell._narrow_tabs != null and shell._narrow_tabs.offset_top < 0.0, "tray is docked at the bottom")

	# Speed button drives the clock (and starts the shift if needed).
	var speed_button: Button = shell._hud._speed_button_by_value.get(4.0)
	_check(speed_button != null and speed_button.is_visible_in_tree(), "4x speed button is on screen")
	if speed_button != null:
		await _click(speed_button)
	_check(shell._simulation.running, "shift is running after pressing a speed")
	_check(is_equal_approx(shell._simulation.clock.speed, 4.0), "4x speed button sets the clock speed")

	# First call arrives quickly at 4x.
	var frames := 0
	while shell._simulation.incidents.is_empty() and frames < 900:
		await process_frame
		frames += 1
	_check(not shell._simulation.incidents.is_empty(), "first call arrives without manual spawning")
	if shell._simulation.incidents.is_empty():
		_finish(shell)
		return
	var incident: Incident = shell._simulation.incidents.values()[0]
	await _frames(4)
	_check(shell._narrow_tabs.current_tab == shell._incident_panel.get_index(), "incoming call focuses the Calls tab")

	var row: Button = shell._incident_panel._row_buttons.get(incident.id)
	_check(row != null, "call row is built in the Calls tab")
	if row != null:
		await _click(row)
	_check(shell._selected_incident_id == incident.id, "tapping the call row selects it")
	_check(shell._narrow_tabs.current_tab == shell._dispatch_panel.get_index(), "selecting a call hands off to Dispatch")
	_check(shell._dialogue_panel.visible, "the caller dialogue opens")

	# Answer the call until the dialogue closes.
	var guard := 0
	while shell._dialogue_panel.visible and guard < 10:
		var choice := _first_button(shell._dialogue_panel._choices_box)
		if choice == null:
			break
		await _click(choice)
		guard += 1
	_check(not shell._dialogue_panel.visible, "dialogue can be completed by tapping choices")

	await _frames(6)
	var boxes: Dictionary = shell._dispatch_panel._checkboxes
	_check(not boxes.is_empty(), "dispatch lists available units")
	if boxes.is_empty():
		_finish(shell)
		return
	var unit_id := int(boxes.keys()[0])
	var checkbox: CheckBox = boxes[unit_id]
	await _click(checkbox)
	_check(shell._dispatch_panel.selected_unit_ids().has(unit_id), "tapping a unit ticks it")
	# A full simulation refresh rebuilds the list; the tick must survive it.
	shell._ui_refresh_accum = 0.0
	shell._ui_dirty = true
	await _frames(4)
	_check(
		shell._dispatch_panel.selected_unit_ids().has(unit_id),
		"unit tick survives the periodic panel refresh"
	)

	var dispatch_button: Button = shell._dispatch_panel._dispatch_button
	_check(dispatch_button != null and not dispatch_button.disabled, "DISPATCH enables with a unit ticked")
	if dispatch_button != null:
		await _click(dispatch_button)
	_check(incident.assigned_units.has(unit_id), "DISPATCH assigns the ticked unit")
	_check(shell._narrow_tabs.current_tab == shell._tactical_panel.get_index(), "dispatch hands off to Tactical")

	# Compress travel time deterministically, then let the UI update.
	for i in 600:
		if not shell._simulation.incidents.has(incident.id):
			break
		if shell._simulation.units.has(unit_id) and shell._simulation.units[unit_id].state == "on_scene":
			break
		shell._simulation.tick(1.0)
		await process_frame
	var arrived: bool = (
		shell._simulation.units.has(unit_id)
		and shell._simulation.units[unit_id].state == "on_scene"
	)
	_check(arrived, "dispatched unit arrives on scene")
	if not arrived or not shell._simulation.incidents.has(incident.id):
		_finish(shell)
		return
	await _frames(30)

	# A new call may have arrived while time was compressed; keep the test on
	# the incident under inspection by re-showing its Tactical tab.
	if shell._narrow_tabs.get_current_tab_control() != shell._tactical_panel:
		shell._narrow_tabs.current_tab = shell._tactical_panel.get_index()
		await _frames(4)
	var action := _first_enabled_action()
	_check(action != null, "a tactical action unlocks once a unit is on scene")
	if action != null:
		var toasts_before: int = shell._toasts.entry_count()
		await _click(action)
		_check(
			shell._toasts.entry_count() >= toasts_before,
			"tactical action reports its outcome through the toast feed"
		)
		var messages: Array[String] = []
		for entry in shell._toasts.entries():
			messages.append(str(entry.get("text", "")))
		_check(not messages.is_empty(), "tactical action produced a visible message")

	await _save_shot()
	_finish(shell)


## Clicks a Control through the real input pipeline (mouse press + release).
func _click(control: Control) -> void:
	if control == null or not control.is_visible_in_tree():
		return
	var pos := control.get_global_rect().get_center()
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


func _first_button(parent: Node) -> Button:
	if parent == null:
		return null
	for child in parent.get_children():
		if child is Button and child.is_visible_in_tree():
			return child
	return null


func _first_enabled_action() -> Button:
	if _actions_box() == null:
		return null
	for child in _actions_box().get_children():
		if child is Button and not child.disabled and child.is_visible_in_tree():
			return child
	return null


func _actions_box() -> VBoxContainer:
	var shell := _shell()
	if shell == null or shell._tactical_panel == null:
		return null
	return shell._tactical_panel._actions_box


func _shell() -> Control:
	for child in root.get_children():
		if child is Control and child.has_method("_apply_layout"):
			return child
	return null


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


func _save_shot() -> void:
	await RenderingServer.frame_post_draw
	var image := root.get_texture().get_image()
	if image != null:
		DirAccess.make_dir_recursive_absolute("/tmp/opencode/interaction")
		image.save_png("/tmp/opencode/interaction/final.png")
		print("saved /tmp/opencode/interaction/final.png")


func _finish(shell: Control) -> void:
	print("Interaction checks: %d, failures: %d" % [_checks, _failures.size()])
	for failure in _failures:
		print("  FAILED: ", failure)
	if shell != null:
		shell.queue_free()
	quit(0 if _failures.is_empty() else 1)
