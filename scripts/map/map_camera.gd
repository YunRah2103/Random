class_name MapCamera
extends Node2D
## Pan/zoom view transform for the city map.
##
## World space is metres with y down; screen space is pixels. This node's
## position and scale *are* the view transform, so a MapRenderer parented under
## it draws world geometry in the right place on screen:
## [code]screen = world * zoom + position[/code].
##
## Mouse wheel, left/middle drag, touch drag, pinch, magnify and pan gestures
## are handled in [method _unhandled_input] (or forwarded by CityView through
## [method handle_input]). Panning is clamped so the city can never leave the
## viewport, and zooming never goes below the fit-to-bounds level or above
## [constant MAX_ZOOM].

signal view_changed
## Emitted when a finger taps the map (short press, no drag), in world metres.
signal tapped(world_position: Vector2)
## Emitted when a finger presses and holds without moving, in world metres.
signal long_pressed(world_position: Vector2)
signal unit_dropped(unit_id: int, world_position: Vector2)
## Hit test for a vehicle under a press, in world metres. Integration sets
## this to select any vehicle; [member drag_unit_at] can restrict dragging.
var unit_at: Callable
## Optional hit test for vehicles that may be dragged to a call. When unset,
## [member unit_at] is used. Busy units stay tappable but are not draggable.
var drag_unit_at: Callable
var _drag_unit := -1
var _drag_world := Vector2.ZERO
var _drag_start_world := Vector2.ZERO
var _drag_preview: Line2D

const MIN_ZOOM := 0.02
const MAX_ZOOM := 8.0
const WHEEL_STEP := 1.12
const DRAG_BUTTON := MOUSE_BUTTON_LEFT
const TOUCH_PAN_GESTURE_SCALE := 12.0
## Movement (in pixels) beyond which a touch is a drag rather than a tap.
const TAP_SLOP := 18.0
## Seconds a stationary touch must last to count as a long press.
const LONG_PRESS_SECONDS := 0.5
## The default view zooms in until the smaller screen side spans ~750 m, so
## roads, unit labels and road names are readable instead of a tiny overview.
const READABLE_METERS_PER_SHORT_SIDE := 750.0
const READABLE_ZOOM_MIN := 0.35
const READABLE_ZOOM_MAX := 0.80

var bounds: Rect2 = Rect2(0.0, 0.0, 1000.0, 1000.0)
var viewport_size: Vector2 = Vector2(1280.0, 720.0)

var _zoom := 0.5
var _auto_fit := true
var _mouse_dragging := false
var _mouse_start := Vector2.ZERO
var _mouse_moved := false
var _touches: Dictionary = {}
var _touch_start: Dictionary = {}
var _touch_moved: Dictionary = {}
var _touch_events_seen := false
var _pinch_distance := 0.0
var _pinch_center := Vector2.ZERO


## Sets the city rectangle and viewport, then fits the whole city on screen.
func setup(city_bounds: Rect2, size: Vector2) -> void:
	bounds = Rect2(
		city_bounds.position,
		Vector2(maxf(city_bounds.size.x, 1.0), maxf(city_bounds.size.y, 1.0))
	)
	viewport_size = Vector2(maxf(size.x, 1.0), maxf(size.y, 1.0))
	fit_to_bounds()


## Zooms so the complete city fits the viewport and centres it.
func fit_to_bounds() -> void:
	_auto_fit = true
	_zoom = clampf(_fit_zoom(), MIN_ZOOM, MAX_ZOOM)
	scale = Vector2(_zoom, _zoom)
	position = viewport_size * 0.5 - bounds.get_center() * _zoom
	_clamp_position()
	view_changed.emit()


## Zooms in from the fitted overview to a readable working level, centred on
## the city. An explicit [param target_zoom] overrides the viewport-derived
## default (used by tests). Never zooms out past the fitted view.
func focus_readable(target_zoom: float = -1.0) -> void:
	var readable := target_zoom
	if readable <= 0.0:
		readable = minf(viewport_size.x, viewport_size.y) / READABLE_METERS_PER_SHORT_SIDE
	readable = clampf(readable, READABLE_ZOOM_MIN, READABLE_ZOOM_MAX)
	readable = clampf(readable, _min_zoom(), MAX_ZOOM)
	if readable <= _zoom + 0.0001:
		return
	_zoom = readable
	scale = Vector2(_zoom, _zoom)
	position = viewport_size * 0.5 - bounds.get_center() * _zoom
	_auto_fit = false
	_clamp_position()
	view_changed.emit()


## Called when the Control owning the map is resized.
func set_viewport_size(size: Vector2) -> void:
	var new_size := Vector2(maxf(size.x, 1.0), maxf(size.y, 1.0))
	if new_size.is_equal_approx(viewport_size):
		return
	var world_center := screen_to_world(viewport_size * 0.5)
	viewport_size = new_size
	if _auto_fit:
		fit_to_bounds()
		return
	_zoom = clampf(_zoom, _min_zoom(), MAX_ZOOM)
	scale = Vector2(_zoom, _zoom)
	position = viewport_size * 0.5 - world_center * _zoom
	_clamp_position()
	view_changed.emit()


## Zooms by [param factor] while keeping the world point under
## [param screen_pos] anchored to that screen position.
func zoom_at(screen_pos: Vector2, factor: float) -> void:
	if factor <= 0.0 or is_equal_approx(factor, 1.0):
		return
	var world_anchor := screen_to_world(screen_pos)
	_zoom = clampf(_zoom * factor, _min_zoom(), MAX_ZOOM)
	scale = Vector2(_zoom, _zoom)
	position = screen_pos - world_anchor * _zoom
	_auto_fit = false
	_clamp_position()
	view_changed.emit()


## Moves the map by a screen-space delta (content follows the pointer).
func pan(screen_delta: Vector2) -> void:
	if screen_delta.length_squared() < 0.000001:
		return
	position += screen_delta
	_auto_fit = false
	_clamp_position()
	view_changed.emit()


## Centres the view on a world position, keeping the current zoom.
func centre_on(world_position: Vector2) -> void:
	_auto_fit = false
	position = viewport_size * 0.5 - world_position * _zoom
	_clamp_position()
	view_changed.emit()


func world_to_screen(world: Vector2) -> Vector2:
	return world * _zoom + position


func screen_to_world(screen: Vector2) -> Vector2:
	return (screen - position) / _zoom


func zoom_level() -> float:
	return _zoom


## True while two or more fingers are on the map, i.e. a pinch/pan gesture.
func is_multi_touch() -> bool:
	return _touches.size() >= 2


## World rectangle covered by the viewport, in metres.
func visible_world_rect() -> Rect2:
	return Rect2(screen_to_world(Vector2.ZERO), viewport_size / _zoom)


## Smallest zoom allowed: the fit level, clamped to the global zoom limits.
func min_zoom() -> float:
	return _min_zoom()


func _unhandled_input(event: InputEvent) -> void:
	if handle_input(event):
		get_viewport().set_input_as_handled()


## Processes one input event. Returns true when the event changed the view.
func handle_input(event: InputEvent) -> bool:
	# On touch devices Godot also emits emulated mouse events; handling both
	# would pan twice per finger. Prefer the real touch stream once one arrives.
	if (event is InputEventMouseButton or event is InputEventMouseMotion) and _touch_events_seen:
		return false
	var handled := false
	if event is InputEventMouseButton:
		handled = _handle_mouse_button(event as InputEventMouseButton)
	elif event is InputEventMouseMotion:
		if _mouse_dragging:
			var motion := event as InputEventMouseMotion
			if motion.position.distance_to(_mouse_start) > TAP_SLOP:
				_mouse_moved = true
			if _mouse_moved:
				if _drag_unit >= 0:
					_drag_world = screen_to_world(motion.position)
					_update_drag_preview()
				else:
					pan(motion.relative)
			handled = true
	elif event is InputEventScreenTouch:
		handled = _handle_screen_touch(event as InputEventScreenTouch)
	elif event is InputEventScreenDrag:
		handled = _handle_screen_drag(event as InputEventScreenDrag)
	elif event is InputEventMagnifyGesture:
		var magnify := event as InputEventMagnifyGesture
		zoom_at(magnify.position, magnify.factor)
		handled = true
	elif event is InputEventPanGesture:
		var pan_gesture := event as InputEventPanGesture
		pan(-pan_gesture.delta * TOUCH_PAN_GESTURE_SCALE)
		handled = true
	return handled


## Classifies a completed single-finger touch as "tap", "long_press" or "drag".
static func classify_touch(start: Vector2, current: Vector2, duration: float) -> String:
	if start.distance_to(current) > TAP_SLOP:
		return "drag"
	if duration >= LONG_PRESS_SECONDS:
		return "long_press"
	return "tap"



func _handle_mouse_button(button: InputEventMouseButton) -> bool:
	if not button.pressed:
		if button.button_index == DRAG_BUTTON or button.button_index == MOUSE_BUTTON_MIDDLE:
			var was_dragging := _mouse_dragging
			_mouse_dragging = false
			if was_dragging and _mouse_moved and _drag_unit >= 0:
				unit_dropped.emit(_drag_unit, screen_to_world(button.position))
			_drag_unit = -1
			_update_drag_preview()
			if was_dragging and not _mouse_moved and button.button_index == MOUSE_BUTTON_LEFT:
				tapped.emit(screen_to_world(button.position))
			return was_dragging
		return false
	match button.button_index:
		MOUSE_BUTTON_WHEEL_UP:
			zoom_at(button.position, WHEEL_STEP)
			return true
		MOUSE_BUTTON_WHEEL_DOWN:
			zoom_at(button.position, 1.0 / WHEEL_STEP)
			return true
		DRAG_BUTTON, MOUSE_BUTTON_MIDDLE:
			_mouse_dragging = true
			_mouse_start = button.position
			_mouse_moved = false
			_drag_start_world = screen_to_world(button.position)
			_drag_world = _drag_start_world
			_drag_unit = _drag_candidate(_drag_start_world) if button.button_index == MOUSE_BUTTON_LEFT else -1
			return true
	return false


## Vehicle that a press at [param world] may drag. Selection uses the broader
## [member unit_at]; dragging only starts on a unit that can respond.
func _drag_candidate(world: Vector2) -> int:
	if drag_unit_at.is_valid():
		return int(drag_unit_at.call(world))
	if unit_at.is_valid():
		return int(unit_at.call(world))
	return -1


func _handle_screen_touch(touch: InputEventScreenTouch) -> bool:
	_touch_events_seen = true
	if touch.pressed:
		_touches[touch.index] = touch.position
		_touch_start[touch.index] = {"position": touch.position, "time": Time.get_ticks_msec()}
		_touch_moved[touch.index] = false
		if _touches.size() == 1:
			_drag_start_world = screen_to_world(touch.position)
			_drag_world = _drag_start_world
			_drag_unit = _drag_candidate(_drag_start_world)
		else:
			# A second finger turns the gesture into pinch/pan: cancel any
			# vehicle drag and make sure releasing either finger never taps.
			_drag_unit = -1
			for index in _touches:
				_touch_moved[index] = true
			_update_drag_preview()
			# Establish the pinch baseline now, so the very first drag event
			# already zooms instead of only measuring.
			var indices := _touches.keys()
			var first: Vector2 = _touches[indices[0]]
			var second: Vector2 = _touches[indices[1]]
			_pinch_distance = first.distance_to(second)
			_pinch_center = (first + second) * 0.5
	else:
		var start: Dictionary = _touch_start.get(touch.index, {})
		var moved: bool = _touch_moved.get(touch.index, true)
		_touches.erase(touch.index)
		_touch_start.erase(touch.index)
		_touch_moved.erase(touch.index)
		if _touches.is_empty():
			if moved and _drag_unit >= 0:
				unit_dropped.emit(_drag_unit, screen_to_world(touch.position))
			_drag_unit = -1
			_update_drag_preview()
		if not start.is_empty() and not moved and _touches.is_empty():
			var duration := float(Time.get_ticks_msec() - int(start["time"])) / 1000.0
			var start_pos: Vector2 = start["position"]
			match classify_touch(start_pos, touch.position, duration):
				"tap":
					tapped.emit(screen_to_world(touch.position))
				"long_press":
					long_pressed.emit(screen_to_world(touch.position))
	if _touches.size() < 2:
		_pinch_distance = 0.0
		_pinch_center = Vector2.ZERO
	return true


func _handle_screen_drag(drag: InputEventScreenDrag) -> bool:
	if not _touches.has(drag.index):
		return false
	_touches[drag.index] = drag.position
	var start: Dictionary = _touch_start.get(drag.index, {})
	if not start.is_empty() and (drag.position - Vector2(start["position"])).length() > TAP_SLOP:
		_touch_moved[drag.index] = true
	var indices := _touches.keys()
	if indices.size() < 2:
		if _drag_unit >= 0:
			_drag_world = screen_to_world(drag.position)
			_update_drag_preview()
		elif bool(_touch_moved.get(drag.index, false)):
			pan(drag.relative)
		return true
	for index in indices:
		_touch_moved[index] = true
	var first: Vector2 = _touches[indices[0]]
	var second: Vector2 = _touches[indices[1]]
	var center := (first + second) * 0.5
	var distance := first.distance_to(second)
	if _pinch_distance > 1.0 and distance > 1.0:
		var world_anchor := screen_to_world(_pinch_center)
		_zoom = clampf(_zoom * (distance / _pinch_distance), _min_zoom(), MAX_ZOOM)
		scale = Vector2(_zoom, _zoom)
		position = center - world_anchor * _zoom
		_auto_fit = false
		_clamp_position()
		view_changed.emit()
	_pinch_distance = distance
	_pinch_center = center
	return true


func _fit_zoom() -> float:
	return minf(viewport_size.x / bounds.size.x, viewport_size.y / bounds.size.y)


func _min_zoom() -> float:
	return clampf(_fit_zoom(), MIN_ZOOM, MAX_ZOOM)


func _clamp_position() -> void:
	position.x = _clamp_axis(position.x, bounds.position.x, bounds.size.x, viewport_size.x)
	position.y = _clamp_axis(position.y, bounds.position.y, bounds.size.y, viewport_size.y)


func _clamp_axis(offset: float, start: float, length: float, viewport: float) -> float:
	var scaled_length := length * _zoom
	if scaled_length <= viewport:
		return (viewport - scaled_length) * 0.5 - start * _zoom
	return clampf(offset, viewport - (start + length) * _zoom, -start * _zoom)

func _ready() -> void:
	_drag_preview = Line2D.new()
	_drag_preview.z_index = 100
	_drag_preview.default_color = Color(0.65, 0.93, 1.0, 0.95)
	_drag_preview.antialiased = true
	add_child(_drag_preview)

func _update_drag_preview() -> void:
	if _drag_preview == null:
		return
	_drag_preview.visible = _drag_unit >= 0 and not _drag_start_world.is_equal_approx(_drag_world)
	_drag_preview.width = 2.0 / maxf(_zoom, 0.001)
	_drag_preview.points = PackedVector2Array([_drag_start_world, _drag_world])
