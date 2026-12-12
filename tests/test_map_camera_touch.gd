extends RefCounted
## Tests for touch-aware camera behaviour: anchoring, clamping and tap classification.


func test_zoom_at_keeps_anchor() -> String:
	var camera := MapCamera.new()
	camera.setup(Rect2(0.0, 0.0, 2000.0, 1500.0), Vector2(800.0, 600.0))
	var anchor := Vector2(240.0, 180.0)
	var world_before := camera.screen_to_world(anchor)
	camera.zoom_at(anchor, 1.8)
	var world_after := camera.screen_to_world(anchor)
	var result := ""
	if not world_before.is_equal_approx(world_after):
		result = "zoom_at moved the anchor: %s -> %s" % [world_before, world_after]
	camera.free()
	return result


func test_zoom_limits() -> String:
	var camera := MapCamera.new()
	camera.setup(Rect2(0.0, 0.0, 2000.0, 1500.0), Vector2(800.0, 600.0))
	camera.zoom_at(Vector2(400.0, 300.0), 100000.0)
	var result := ""
	if camera.zoom_level() > MapCamera.MAX_ZOOM + 0.001:
		result = "zoom exceeded MAX_ZOOM"
	elif camera.zoom_level() < camera.min_zoom() - 0.001:
		result = "zoom fell below the fit level"
	camera.free()
	return result


func test_pan_clamps_to_bounds() -> String:
	var camera := MapCamera.new()
	camera.setup(Rect2(0.0, 0.0, 2000.0, 1500.0), Vector2(800.0, 600.0))
	camera.zoom_at(Vector2(400.0, 300.0), 2.0)
	camera.pan(Vector2(100000.0, 100000.0))
	var origin := camera.screen_to_world(Vector2.ZERO)
	if origin.x > 0.01 or origin.y > 0.01:
		camera.free()
		return "pan should clamp at the left/top edge, got %s" % origin
	camera.pan(Vector2(-100000.0, -100000.0))
	var corner := camera.screen_to_world(camera.viewport_size)
	camera.free()
	if corner.x < 1999.99 or corner.y < 1499.99:
		return "pan should clamp at the right/bottom edge, got %s" % corner
	return ""


func test_touch_classification() -> String:
	if MapCamera.classify_touch(Vector2(10, 10), Vector2(14, 12), 0.1) != "tap":
		return "a short still touch should be a tap"
	if MapCamera.classify_touch(Vector2(10, 10), Vector2(11, 10), 0.8) != "long_press":
		return "a long still touch should be a long press"
	if MapCamera.classify_touch(Vector2(10, 10), Vector2(60, 10), 0.1) != "drag":
		return "a moving touch should be a drag"
	if MapCamera.classify_touch(Vector2(10, 10), Vector2(60, 10), 0.9) != "drag":
		return "movement should win over duration"
	return ""


func test_touch_tap_emits_world_position() -> String:
	var camera := MapCamera.new()
	camera.setup(Rect2(0.0, 0.0, 2000.0, 1500.0), Vector2(800.0, 600.0))
	var received: Array[Vector2] = []
	camera.tapped.connect(func(position: Vector2) -> void: received.append(position))
	var press := InputEventScreenTouch.new()
	press.index = 0
	press.pressed = true
	press.position = Vector2(300.0, 200.0)
	camera.handle_input(press)
	var release := InputEventScreenTouch.new()
	release.index = 0
	release.pressed = false
	release.position = Vector2(302.0, 201.0)
	camera.handle_input(release)
	var result := ""
	if received.size() != 1:
		result = "a tap should emit tapped once, got %d" % received.size()
	elif not received[0].is_equal_approx(camera.screen_to_world(Vector2(302.0, 201.0))):
		result = "tapped should report the world position of the release"
	camera.free()
	return result


func test_touch_drag_does_not_tap() -> String:
	var camera := MapCamera.new()
	camera.setup(Rect2(0.0, 0.0, 2000.0, 1500.0), Vector2(800.0, 600.0))
	var taps := 0
	camera.tapped.connect(func(_position: Vector2) -> void: taps += 1)
	var press := InputEventScreenTouch.new()
	press.index = 0
	press.pressed = true
	press.position = Vector2(100.0, 100.0)
	camera.handle_input(press)
	var drag := InputEventScreenDrag.new()
	drag.index = 0
	drag.position = Vector2(260.0, 180.0)
	drag.relative = Vector2(160.0, 80.0)
	camera.handle_input(drag)
	var release := InputEventScreenTouch.new()
	release.index = 0
	release.pressed = false
	release.position = Vector2(260.0, 180.0)
	camera.handle_input(release)
	var result := ""
	if taps != 0:
		result = "a drag must not emit tapped"
	camera.free()
	return result


func test_mouse_still_works() -> String:
	var camera := MapCamera.new()
	camera.setup(Rect2(0.0, 0.0, 2000.0, 1500.0), Vector2(800.0, 600.0))
	var result := ""
	var zoom_before := camera.zoom_level()
	var wheel := InputEventMouseButton.new()
	wheel.button_index = MOUSE_BUTTON_WHEEL_UP
	wheel.pressed = true
	wheel.position = Vector2(400.0, 300.0)
	if not camera.handle_input(wheel):
		result = "wheel input should be handled"
	elif camera.zoom_level() <= zoom_before:
		result = "wheel up should zoom in"
	if result.is_empty():
		var press := InputEventMouseButton.new()
		press.button_index = MOUSE_BUTTON_LEFT
		press.pressed = true
		press.position = Vector2(100.0, 100.0)
		camera.handle_input(press)
		var before := camera.position
		var motion := InputEventMouseMotion.new()
		motion.relative = Vector2(25.0, 15.0)
		camera.handle_input(motion)
		if camera.position == before:
			result = "left-drag should pan"
	camera.free()
	return result


func test_vehicle_drag_emits_one_dispatch_drop() -> String:
	var camera := MapCamera.new()
	camera.setup(Rect2(0, 0, 2000, 1500), Vector2(800, 600))
	camera.unit_at = func(_world: Vector2) -> int: return 17
	var dropped: Array[int] = []
	var targets: Array[Vector2] = []
	var taps: Array[Vector2] = []
	camera.unit_dropped.connect(func(id: int, world: Vector2) -> void:
		dropped.append(id)
		targets.append(world)
	)
	camera.tapped.connect(func(world: Vector2) -> void: taps.append(world))
	var press := InputEventScreenTouch.new()
	press.index = 0
	press.position = Vector2(120, 120)
	press.pressed = true
	camera.handle_input(press)
	var old_position := camera.position
	var drag := InputEventScreenDrag.new()
	drag.index = 0
	drag.position = Vector2(280, 240)
	drag.relative = Vector2(160, 120)
	camera.handle_input(drag)
	var release := InputEventScreenTouch.new()
	release.index = 0
	release.position = drag.position
	release.pressed = false
	camera.handle_input(release)
	var result := ""
	if dropped != [17] or targets.size() != 1:
		result = "vehicle drag must emit exactly one drop"
	elif not taps.is_empty() or old_position != camera.position:
		result = "vehicle drag must not pan or also tap"
	elif not targets[0].is_equal_approx(camera.screen_to_world(release.position)):
		result = "drop target must match the world coordinate"
	camera.free()
	return result

func test_two_finger_gesture_never_dispatches() -> String:
	var camera := MapCamera.new()
	camera.setup(Rect2(0, 0, 2000, 1500), Vector2(800, 600))
	camera.unit_at = func(_world: Vector2) -> int: return 17
	var dropped: Array[int] = []
	camera.unit_dropped.connect(func(id: int, _world: Vector2) -> void: dropped.append(id))
	for index in range(2):
		var touch := InputEventScreenTouch.new()
		touch.index = index
		touch.position = Vector2(100 + 100 * index, 100)
		touch.pressed = true
		camera.handle_input(touch)
	var drag := InputEventScreenDrag.new()
	drag.index = 1
	drag.position = Vector2(260, 180)
	drag.relative = Vector2(60, 80)
	camera.handle_input(drag)
	for index in range(2):
		var touch := InputEventScreenTouch.new()
		touch.index = index
		touch.position = Vector2(100 + 100 * index, 100)
		touch.pressed = false
		camera.handle_input(touch)
	camera.free()
	return "" if dropped.is_empty() else "pinching must never dispatch a vehicle"


## Two fingers moving apart zoom the map, and releasing them never taps or
## dispatches - the gesture is consumed by the pinch.
func test_pinch_zooms_and_never_taps() -> String:
	var camera := MapCamera.new()
	camera.setup(Rect2(0, 0, 2000, 1500), Vector2(800, 600))
	camera.zoom_at(Vector2(400, 300), 2.0)
	camera.unit_at = func(_world: Vector2) -> int: return 17
	var taps: Array[Vector2] = []
	var drops: Array[int] = []
	camera.tapped.connect(func(world: Vector2) -> void: taps.append(world))
	camera.unit_dropped.connect(func(id: int, _world: Vector2) -> void: drops.append(id))
	var zoom_before := camera.zoom_level()
	var first := InputEventScreenTouch.new()
	first.index = 0
	first.position = Vector2(300, 300)
	first.pressed = true
	camera.handle_input(first)
	var second := InputEventScreenTouch.new()
	second.index = 1
	second.position = Vector2(400, 300)
	second.pressed = true
	camera.handle_input(second)
	if not camera.is_multi_touch():
		camera.free()
		return "two pressed fingers should count as multi-touch"
	var drag := InputEventScreenDrag.new()
	drag.index = 1
	drag.position = Vector2(520, 300)
	drag.relative = Vector2(120, 0)
	camera.handle_input(drag)
	if camera.zoom_level() <= zoom_before:
		var message := "spreading two fingers should zoom in (%f -> %f)" % [zoom_before, camera.zoom_level()]
		camera.free()
		return message
	for index in range(2):
		var release := InputEventScreenTouch.new()
		release.index = index
		release.position = Vector2(300, 300) if index == 0 else Vector2(520, 300)
		release.pressed = false
		camera.handle_input(release)
	var result := ""
	if not taps.is_empty():
		result = "a pinch must not emit a tap"
	elif not drops.is_empty():
		result = "a pinch must not dispatch a vehicle"
	elif camera.is_multi_touch():
		result = "all fingers released should end multi-touch"
	camera.free()
	return result


## Selection and dragging can use different hit tests: a busy unit is
## selectable but must not start a dispatch drag.
func test_drag_hit_test_is_separate_from_selection() -> String:
	var camera := MapCamera.new()
	camera.setup(Rect2(0, 0, 2000, 1500), Vector2(800, 600))
	camera.zoom_at(Vector2(400, 300), 2.0)
	camera.unit_at = func(_world: Vector2) -> int: return 9
	camera.drag_unit_at = func(_world: Vector2) -> int: return -1
	var dropped: Array[int] = []
	camera.unit_dropped.connect(func(id: int, _world: Vector2) -> void: dropped.append(id))
	var pan_before := camera.position
	var press := InputEventScreenTouch.new()
	press.index = 0
	press.position = Vector2(200, 200)
	press.pressed = true
	camera.handle_input(press)
	var drag := InputEventScreenDrag.new()
	drag.index = 0
	drag.position = Vector2(320, 260)
	drag.relative = Vector2(120, 60)
	camera.handle_input(drag)
	var release := InputEventScreenTouch.new()
	release.index = 0
	release.position = drag.position
	release.pressed = false
	camera.handle_input(release)
	var result := ""
	if not dropped.is_empty():
		result = "a non-draggable unit must not be dropped"
	elif camera.position.is_equal_approx(pan_before):
		result = "dragging a non-draggable unit should pan the map instead"
	camera.free()
	return result
