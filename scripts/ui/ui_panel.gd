class_name UiPanel
extends Control
## Shared responsive base for the SIGNAL 112 widgets.
##
## Subclasses implement `_build_ui()` (called from `_ready`) and
## `_on_layout_mode_changed()` to adapt to wide / medium / narrow widths.
## Widgets are built entirely in code so no .tscn or external asset is needed.

const MIN_TOUCH_SIZE := 48.0
const WIDE_MIN_WIDTH := 1100.0
const MEDIUM_MIN_WIDTH := 720.0

var _layout_mode := ""


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_layout_mode = layout_mode_for_width(size.x)
	_build_ui()
	# `_build_ui` may anchor or size the widget, so resolve the mode again.
	var resolved := layout_mode_for_width(size.x)
	if resolved != _layout_mode:
		_layout_mode = resolved
	_on_layout_mode_changed(_layout_mode)
	resized.connect(_on_resized)


func _build_ui() -> void:
	pass


func _on_layout_mode_changed(_mode: String) -> void:
	pass


## Returns "wide" (>= 1100 px), "medium" (>= 720 px) or "narrow".
func layout_mode_for_width(width: float) -> String:
	return UiPanel.mode_for_width(width)


static func mode_for_width(width: float) -> String:
	if width >= WIDE_MIN_WIDTH:
		return "wide"
	if width >= MEDIUM_MIN_WIDTH:
		return "medium"
	return "narrow"


func current_layout_mode() -> String:
	return _layout_mode


func is_narrow() -> bool:
	return _layout_mode == "narrow"


func _on_resized() -> void:
	var mode := layout_mode_for_width(size.x)
	if mode == _layout_mode:
		return
	_layout_mode = mode
	_on_layout_mode_changed(mode)


func _label(text: String, font_size: int = 0, color: Color = Color.TRANSPARENT) -> Label:
	var label := Label.new()
	label.text = text
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.add_theme_font_size_override("font_size", font_size if font_size > 0 else UiTheme.FONT_SIZE_MD)
	label.add_theme_color_override("font_color", color if color.a > 0.0 else UiTheme.TEXT)
	return label


## Small caps caption used above values and sections.
func _section_label(text: String) -> Label:
	return _label(text.to_upper(), UiTheme.FONT_SIZE_XS, UiTheme.MUTED)


func _separator() -> ColorRect:
	var line := ColorRect.new()
	line.color = UiTheme.BORDER
	line.custom_minimum_size = Vector2(1.0, 20.0)
	line.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return line


## Minimum height for an interactive row or button in the current layout.
## Phones (narrow layout) get the larger 56 px target from the mobile policy.
func _touch_height(base: float = 0.0) -> float:
	return maxf(base, 56.0 if is_narrow() else MIN_TOUCH_SIZE)


func _spacer() -> Control:
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return spacer


func _margin(horizontal: int, vertical: int) -> MarginContainer:
	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", horizontal)
	margin.add_theme_constant_override("margin_right", horizontal)
	margin.add_theme_constant_override("margin_top", vertical)
	margin.add_theme_constant_override("margin_bottom", vertical)
	return margin


## Removes and frees every child immediately from the layout, deferring the delete.
func _clear_children(node: Node) -> void:
	if node == null:
		return
	for child in node.get_children():
		node.remove_child(child)
		child.queue_free()


func _join_text(parts: Array[String], separator: String) -> String:
	var joined := ""
	for part in parts:
		if not joined.is_empty():
			joined += separator
		joined += part
	return joined
