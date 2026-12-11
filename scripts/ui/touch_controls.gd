class_name TouchControls
extends Control
## Floating touch controls for the map: zoom, centre, pause and dispatch.
##
## Sits above the map and only shows when a touch device is available. In
## landscape/tablet layouts the shell adds a right margin so the cluster never
## covers the tray. Buttons are at least 56 px so they stay usable on phones.

signal zoom_in()
signal zoom_out()
signal centre_requested()
signal pause_toggled()
signal dispatch_requested()

const BUTTON_SIZE := 56.0
const BUTTON_GAP := 10.0
const MARGIN := 16.0

var _root: GridContainer
var _zoom_in_button: Button
var _zoom_out_button: Button
var _centre_button: Button
var _pause_button: Button
var _dispatch_button: Button
var _touch_enabled := true
var _compact := false
var _right_margin := MARGIN
var _bottom_margin := MARGIN


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	# `set_anchors_preset` keeps the current (zero) rect and writes negative
	# offsets; the offsets must be reset too so the cluster fills the viewport.
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_build()
	_apply_visibility()
	_apply_offsets()


func _build() -> void:
	_root = GridContainer.new()
	_root.columns = 1
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_theme_constant_override("h_separation", int(BUTTON_GAP))
	_root.add_theme_constant_override("v_separation", int(BUTTON_GAP))
	_root.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	_root.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_root.grow_vertical = Control.GROW_DIRECTION_BEGIN
	add_child(_root)

	_zoom_in_button = _make_button("+", UiTheme.TEXT, "Zoom in")
	_zoom_in_button.pressed.connect(zoom_in.emit)
	_root.add_child(_zoom_in_button)

	_zoom_out_button = _make_button("−", UiTheme.TEXT, "Zoom out")
	_zoom_out_button.pressed.connect(zoom_out.emit)
	_root.add_child(_zoom_out_button)

	_centre_button = _make_button("◎", UiTheme.AMBULANCE, "Centre on the selected call or unit")
	_centre_button.pressed.connect(centre_requested.emit)
	_root.add_child(_centre_button)

	_pause_button = _make_button("II", UiTheme.WARNING, "Pause or resume the shift")
	_pause_button.pressed.connect(pause_toggled.emit)
	_root.add_child(_pause_button)

	_dispatch_button = _make_button("DISPATCH", UiTheme.POLICE, "Dispatch the selected unit to the selected call")
	_dispatch_button.pressed.connect(dispatch_requested.emit)
	_root.add_child(_dispatch_button)


func _make_button(text: String, accent: Color, tooltip: String) -> Button:
	var button := Button.new()
	button.text = text
	button.tooltip_text = tooltip
	button.focus_mode = Control.FOCUS_NONE
	button.mouse_filter = Control.MOUSE_FILTER_STOP
	button.custom_minimum_size = Vector2(BUTTON_SIZE, BUTTON_SIZE)
	button.add_theme_font_size_override("font_size", 20 if text.length() <= 2 else 12)
	button.add_theme_color_override("font_color", accent)
	button.add_theme_color_override("font_hover_color", UiTheme.TEXT)
	button.add_theme_color_override("font_pressed_color", UiTheme.TEXT)
	var normal := UiTheme.box(UiTheme.with_alpha(UiTheme.PANEL, 0.86), UiTheme.with_alpha(accent, 0.55), 2, 28)
	button.add_theme_stylebox_override("normal", normal)
	button.add_theme_stylebox_override("hover", UiTheme.box(UiTheme.with_alpha(UiTheme.PANEL_HOVER, 0.95), accent, 2, 28))
	button.add_theme_stylebox_override("pressed", UiTheme.box(UiTheme.with_alpha(accent, 0.3), accent, 2, 28))
	return button


## Shows or hides the cluster (the shell enables it when a touch screen exists).
func set_touch_enabled(enabled: bool) -> void:
	_touch_enabled = enabled
	_apply_visibility()


func touch_enabled() -> bool:
	return _touch_enabled


## Phone layouts use two columns so the cluster stays out of the map's way.
func set_compact(enabled: bool) -> void:
	_compact = enabled
	if _root != null:
		_root.columns = 2 if _compact else 1


func is_compact() -> bool:
	return _compact


## The dispatch button only makes sense while a unit and a call are selected.
func set_dispatch_available(available: bool) -> void:
	if _dispatch_button != null:
		_dispatch_button.disabled = not available


## Reflects the pause state on the pause button label.
func set_paused(paused: bool) -> void:
	if _pause_button != null:
		_pause_button.text = "▶" if paused else "II"


func button_size() -> Vector2:
	return Vector2(BUTTON_SIZE, BUTTON_SIZE)


## Keeps the cluster clear of the bottom tray on phones.
func set_bottom_margin(pixels: float) -> void:
	_bottom_margin = maxf(pixels, 0.0)
	_apply_offsets()


## Keeps the cluster clear of the right-docked tray in landscape.
func set_right_margin(pixels: float) -> void:
	_right_margin = maxf(pixels, 0.0)
	_apply_offsets()


func cluster_size() -> Vector2:
	if _root == null:
		return Vector2.ZERO
	return _root.get_combined_minimum_size()


func _apply_offsets() -> void:
	if _root == null:
		return
	_root.offset_right = -_right_margin
	_root.offset_bottom = -_bottom_margin


func _apply_visibility() -> void:
	visible = _touch_enabled
