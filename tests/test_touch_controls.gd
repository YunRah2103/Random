extends RefCounted
## Widget tests for the on-screen touch control cluster.


func test_buttons_exist_and_emit() -> String:
	var controls := TouchControls.new()
	var root: Window = (Engine.get_main_loop() as SceneTree).root
	root.add_child(controls)
	var counts: Dictionary = {"zoom_in": 0, "zoom_out": 0, "centre": 0, "pause": 0, "dispatch": 0}
	controls.zoom_in.connect(func() -> void: counts["zoom_in"] += 1)
	controls.zoom_out.connect(func() -> void: counts["zoom_out"] += 1)
	controls.centre_requested.connect(func() -> void: counts["centre"] += 1)
	controls.pause_toggled.connect(func() -> void: counts["pause"] += 1)
	controls.dispatch_requested.connect(func() -> void: counts["dispatch"] += 1)
	for button in _buttons(controls):
		button.pressed.emit()
	var result := ""
	for key in counts:
		if int(counts[key]) != 1:
			result = "signal %s emitted %d times" % [key, int(counts[key])]
			break
	_despawn(controls)
	return result


func test_touch_enable_visibility() -> String:
	var controls := TouchControls.new()
	var root: Window = (Engine.get_main_loop() as SceneTree).root
	root.add_child(controls)
	var result := ""
	controls.set_touch_enabled(false)
	if controls.visible:
		result = "controls should hide when touch is disabled"
	elif controls.touch_enabled():
		result = "touch_enabled should report false"
	else:
		controls.set_touch_enabled(true)
		if not controls.visible:
			result = "controls should show when touch is enabled"
	_despawn(controls)
	return result


func test_button_sizes_are_touch_friendly() -> String:
	var controls := TouchControls.new()
	var root: Window = (Engine.get_main_loop() as SceneTree).root
	root.add_child(controls)
	var result := ""
	for button in _buttons(controls):
		if button.custom_minimum_size.x < 56.0 or button.custom_minimum_size.y < 56.0:
			result = "touch button '%s' is smaller than 56 px" % button.text
			break
	_despawn(controls)
	return result


func test_dispatch_and_pause_state() -> String:
	var controls := TouchControls.new()
	var root: Window = (Engine.get_main_loop() as SceneTree).root
	root.add_child(controls)
	var result := ""
	controls.set_dispatch_available(false)
	if not controls._dispatch_button.disabled:
		result = "dispatch should be disabled when unavailable"
	else:
		controls.set_dispatch_available(true)
		if controls._dispatch_button.disabled:
			result = "dispatch should be enabled when available"
		controls.set_paused(true)
		if controls._pause_button.text != "▶":
			result = "paused state should show a play icon, got '%s'" % controls._pause_button.text
	_despawn(controls)
	return result


func test_cluster_fills_parent_and_stays_on_screen() -> String:
	# Regression: `set_anchors_preset` alone preserved a zero-size rect at boot
	# and pushed every floating button off-screen, so taps could not reach it.
	var root: Window = (Engine.get_main_loop() as SceneTree).root
	var parent := Control.new()
	root.add_child(parent)
	parent.size = Vector2(480.0, 900.0)
	var controls := TouchControls.new()
	parent.add_child(controls)
	var result := ""
	if not controls.size.is_equal_approx(parent.size):
		result = "touch controls should fill the parent, got %s of %s" % [controls.size, parent.size]
	if result.is_empty():
		controls.set_compact(true)
		controls.set_bottom_margin(368.0)
		controls.set_right_margin(16.0)
		var cluster: Rect2 = controls._root.get_global_rect()
		var bounds := Rect2(Vector2.ZERO, parent.size)
		if cluster.position.x < -0.5 or cluster.position.y < -0.5:
			result = "cluster starts off-screen at %s" % cluster.position
		elif cluster.end.x > bounds.end.x + 0.5 or cluster.end.y > bounds.end.y + 0.5:
			result = "cluster overflows the viewport: %s vs %s" % [cluster, bounds]
		elif cluster.end.y > parent.size.y - 368.0 + 0.5:
			result = "cluster should sit above the bottom tray margin, got %s" % cluster
	root.remove_child(parent)
	parent.queue_free()
	return result


func test_compact_grid_and_margins() -> String:
	var controls := TouchControls.new()
	var root: Window = (Engine.get_main_loop() as SceneTree).root
	root.add_child(controls)
	var result := ""
	if controls._root.columns != 1:
		result = "expanded cluster should be one column"
	if not result.is_empty():
		_despawn(controls)
		return result
	controls.set_compact(true)
	if not controls.is_compact() or controls._root.columns != 2:
		result = "compact cluster should use two columns"
	controls.set_bottom_margin(368.0)
	controls.set_right_margin(328.0)
	if not is_equal_approx(controls._root.offset_bottom, -368.0):
		result = "bottom margin was not applied"
	if not is_equal_approx(controls._root.offset_right, -328.0):
		result = "right margin was not applied"
	var compact_size := controls.cluster_size()
	controls.set_compact(false)
	var expanded_size := controls.cluster_size()
	if compact_size.x <= expanded_size.x:
		result = "compact cluster should be wider but shorter than the stack"
	if compact_size.y >= expanded_size.y:
		result = "compact cluster should be shorter than the stack"
	_despawn(controls)
	return result


func _buttons(controls: TouchControls) -> Array[Button]:
	var buttons: Array[Button] = []
	for child in controls._root.get_children():
		if child is Button:
			buttons.append(child)
	return buttons


func _despawn(controls: TouchControls) -> void:
	var root: Window = (Engine.get_main_loop() as SceneTree).root
	root.remove_child(controls)
	controls.queue_free()
