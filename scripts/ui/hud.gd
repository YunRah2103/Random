class_name Hud
extends UiPanel
## Compact top bar: shift clock, budget, reputation, goal progress and speed controls.

signal speed_changed(speed: float)
signal pause_toggled()

const SPEEDS: Array[float] = [1.0, 2.0, 4.0, 8.0]
const BAR_HEIGHT := 60.0
const BAR_HEIGHT_STACKED := 88.0

var _bar: PanelContainer
var _content: VBoxContainer
var _status_row: HBoxContainer
var _speed_row: HBoxContainer
var _speed_buttons: HBoxContainer
var _clock_label: Label
var _money_label: Label
var _reputation_label: Label
var _goal_label: Label
var _goal_bar: ProgressBar
var _hint_label: Label
var _reputation_block: VBoxContainer
var _goal_block: VBoxContainer
var _separators: Array[ColorRect] = []
var _speed_group: ButtonGroup
var _pause_button: Button
var _speed_button_by_value: Dictionary = {}
var _speed := 1.0
var _paused := false


func _build_ui() -> void:
	custom_minimum_size = Vector2(320.0, BAR_HEIGHT)
	anchor_right = 1.0
	offset_bottom = BAR_HEIGHT

	_bar = PanelContainer.new()
	_bar.anchor_right = 1.0
	_bar.offset_bottom = BAR_HEIGHT
	_bar.mouse_filter = Control.MOUSE_FILTER_STOP
	_bar.add_theme_stylebox_override("panel", UiTheme.box(UiTheme.PANEL, UiTheme.BORDER, 1, 0))
	add_child(_bar)

	var outer := _margin(UiTheme.SPACE_LG, UiTheme.SPACE_SM)
	_bar.add_child(outer)

	_content = VBoxContainer.new()
	_content.add_theme_constant_override("separation", UiTheme.SPACE_XS)
	outer.add_child(_content)

	_status_row = HBoxContainer.new()
	_status_row.add_theme_constant_override("separation", UiTheme.SPACE_MD)
	_content.add_child(_status_row)

	var clock_block := VBoxContainer.new()
	clock_block.add_theme_constant_override("separation", 0)
	clock_block.add_child(_section_label("Shift clock"))
	_clock_label = _label("DAY 1  08:00", UiTheme.FONT_SIZE_LG, UiTheme.TEXT)
	clock_block.add_child(_clock_label)
	_status_row.add_child(clock_block)

	_add_separator()

	var money_block := VBoxContainer.new()
	money_block.add_theme_constant_override("separation", 0)
	money_block.add_child(_section_label("Budget"))
	_money_label = _label(Hud.format_money(0), UiTheme.FONT_SIZE_LG, UiTheme.AMBULANCE)
	money_block.add_child(_money_label)
	_status_row.add_child(money_block)

	_add_separator()

	_reputation_block = VBoxContainer.new()
	_reputation_block.add_theme_constant_override("separation", 0)
	_reputation_block.add_child(_section_label("Reputation"))
	_reputation_label = _label("100", UiTheme.FONT_SIZE_LG, UiTheme.AMBULANCE)
	_reputation_block.add_child(_reputation_label)
	_status_row.add_child(_reputation_block)

	_add_separator()

	_goal_block = VBoxContainer.new()
	_goal_block.add_theme_constant_override("separation", 0)
	_goal_block.add_child(_section_label("Shift goal"))
	_goal_label = _label("Keep the city safe", UiTheme.FONT_SIZE_SM, UiTheme.TEXT)
	_goal_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_goal_label.clip_text = true
	_goal_block.add_child(_goal_label)
	_goal_bar = ProgressBar.new()
	_goal_bar.custom_minimum_size = Vector2(180.0, 4.0)
	_goal_bar.max_value = 100.0
	_goal_bar.show_percentage = false
	_goal_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_goal_block.add_child(_goal_bar)
	_status_row.add_child(_goal_block)

	_hint_label = _label("", UiTheme.FONT_SIZE_SM, UiTheme.MUTED)
	_hint_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_hint_label.clip_text = true
	_hint_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_status_row.add_child(_hint_label)

	_speed_row = HBoxContainer.new()
	_speed_row.alignment = BoxContainer.ALIGNMENT_END
	_speed_row.visible = false
	_content.add_child(_speed_row)

	_speed_buttons = HBoxContainer.new()
	_speed_buttons.add_theme_constant_override("separation", UiTheme.SPACE_XS)
	_status_row.add_child(_speed_buttons)
	_build_speed_buttons()


func _build_speed_buttons() -> void:
	_speed_group = ButtonGroup.new()
	_speed_group.allow_unpress = false

	_pause_button = _make_speed_button("II", "Pause the simulation")
	_pause_button.toggled.connect(_on_pause_toggled)
	_speed_buttons.add_child(_pause_button)

	for speed in SPEEDS:
		var label := "%dx" % int(speed)
		var button := _make_speed_button(label, "Run at %s speed" % label)
		button.button_group = _speed_group
		button.pressed.connect(_on_speed_pressed.bind(speed))
		_speed_buttons.add_child(button)
		_speed_button_by_value[speed] = button

	var default_button: Button = _speed_button_by_value[1.0]
	default_button.set_pressed_no_signal(true)


func _make_speed_button(text: String, tooltip: String) -> Button:
	var button := Button.new()
	button.text = text
	button.tooltip_text = tooltip
	button.toggle_mode = true
	button.focus_mode = Control.FOCUS_ALL
	button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	button.custom_minimum_size = Vector2(MIN_TOUCH_SIZE, MIN_TOUCH_SIZE)
	button.add_theme_font_size_override("font_size", UiTheme.FONT_SIZE_SM)
	return button


func _add_separator() -> void:
	var line := _separator()
	_separators.append(line)
	_status_row.add_child(line)


func _on_layout_mode_changed(mode: String) -> void:
	_reputation_block.visible = mode == "wide"
	_goal_block.visible = mode == "wide"

	for index in _separators.size():
		var show_line := index == 0
		if mode == "wide":
			show_line = true
		elif mode == "medium":
			show_line = index < 2
		_separators[index].visible = show_line

	var clock_size := UiTheme.FONT_SIZE_LG + 2
	var value_size := UiTheme.FONT_SIZE_LG
	var goal_width := 180.0
	if mode == "medium":
		clock_size = UiTheme.FONT_SIZE_LG
		value_size = UiTheme.FONT_SIZE_LG
		goal_width = 140.0
	elif mode == "narrow":
		clock_size = 18
		value_size = 18
		goal_width = 90.0
	_clock_label.add_theme_font_size_override("font_size", clock_size)
	_money_label.add_theme_font_size_override("font_size", value_size)
	_reputation_label.add_theme_font_size_override("font_size", value_size)
	_goal_bar.custom_minimum_size.x = goal_width

	# The 8x speed is a desktop convenience; phones keep a single compact row.
	var fast_button: Button = _speed_button_by_value.get(8.0)
	if fast_button != null:
		fast_button.visible = mode != "narrow"

	# Only the narrow phone layout stacks the speed row; landscape phones have
	# enough width for a single compact bar, which gives the tray 48 px back.
	if mode == "narrow":
		if _speed_buttons.get_parent() != _speed_row:
			_speed_buttons.reparent(_speed_row, false)
		if _hint_label.get_parent() != _speed_row:
			_hint_label.reparent(_speed_row, false)
		_speed_row.move_child(_hint_label, 0)
		_hint_label.add_theme_font_size_override("font_size", 14)
		_hint_label.hide()
		_speed_row.visible = true
		_set_bar_height(BAR_HEIGHT_STACKED)
	else:
		if _speed_buttons.get_parent() != _status_row:
			_speed_buttons.reparent(_status_row, false)
		if _hint_label.get_parent() != _status_row:
			_hint_label.reparent(_status_row, false)
		_status_row.move_child(_hint_label, _goal_block.get_index() + 1)
		_hint_label.add_theme_font_size_override("font_size", UiTheme.FONT_SIZE_SM)
		_hint_label.visible = mode == "wide"
		_speed_row.visible = false
		_set_bar_height(BAR_HEIGHT)


func _set_bar_height(height: float) -> void:
	custom_minimum_size.y = height
	offset_bottom = height
	_bar.offset_bottom = height


func _on_pause_toggled(pressed: bool) -> void:
	_paused = pressed
	pause_toggled.emit()


func _on_speed_pressed(speed: float) -> void:
	_speed = speed
	_paused = false
	_pause_button.set_pressed_no_signal(false)
	speed_changed.emit(speed)


## Reflects the clock state without emitting signals (used by the lead when wiring).
func set_speed_state(speed: float, paused: bool) -> void:
	_speed = speed
	_paused = paused
	_pause_button.set_pressed_no_signal(paused)
	for key in _speed_button_by_value:
		var speed_button: Button = _speed_button_by_value[key]
		speed_button.set_pressed_no_signal(false)
	var button: Button = _speed_button_by_value.get(speed)
	if button != null:
		button.set_pressed_no_signal(true)


func current_speed() -> float:
	return _speed


## Appends a compact action button (HQ, Saves, Career) to the status row.
func add_action_button(text: String, tooltip: String) -> Button:
	var button := Button.new()
	button.text = text
	button.tooltip_text = tooltip
	button.focus_mode = Control.FOCUS_ALL
	button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	button.custom_minimum_size = Vector2(0.0, MIN_TOUCH_SIZE)
	button.add_theme_font_size_override("font_size", UiTheme.FONT_SIZE_SM)
	_status_row.add_child(button)
	return button


func is_paused() -> bool:
	return _paused


func set_clock_text(text: String) -> void:
	_clock_label.text = text


func set_money(value: int) -> void:
	_money_label.text = Hud.format_money(value)
	_money_label.add_theme_color_override("font_color", UiTheme.DANGER if value < 0 else UiTheme.AMBULANCE)


func set_reputation(value: float) -> void:
	var clamped := clampf(value, 0.0, 100.0)
	_reputation_label.text = "%d" % roundi(clamped)
	var color := UiTheme.AMBULANCE
	if clamped < 40.0:
		color = UiTheme.DANGER
	elif clamped < 70.0:
		color = UiTheme.WARNING
	_reputation_label.add_theme_color_override("font_color", color)


## `progress` is a 0-1 ratio; values above 1 are treated as a percentage.
func set_shift_goal(text: String, progress: float) -> void:
	_goal_label.text = text
	var ratio := progress
	if ratio > 1.0:
		ratio /= 100.0
	_goal_bar.value = clampf(ratio, 0.0, 1.0) * 100.0


## One-line contextual guidance shown next to the goal.
func set_hint(text: String) -> void:
	if _hint_label != null:
		_hint_label.text = text


static func format_money(value: int) -> String:
	var negative := value < 0
	var digits := str(absi(value))
	var grouped := ""
	var counter := 0
	for index in range(digits.length() - 1, -1, -1):
		grouped = digits[index] + grouped
		counter += 1
		if counter % 3 == 0 and index > 0:
			grouped = "," + grouped
	return ("-$" if negative else "$") + grouped


static func format_clock(day: int, hour: int, minute: int) -> String:
	return "DAY %d  %02d:%02d" % [day, hour, minute]


static func format_speed(speed: float) -> String:
	if is_zero_approx(speed):
		return "PAUSED"
	return "%dx" % int(speed)
