class_name TutorialPanel
extends UiPanel
## Interactive onboarding overlay for SIGNAL 112.
##
## A dark overlay card that walks the player through the core loop: the city
## map, incoming calls, dispatching, on-scene tactics, headquarters, patrols
## and saving. Built entirely in code like the other UI widgets. The lead calls
## `start()` (normally only when `load_completed()` is false) and reacts to
## `finished`; the panel hides itself and persists the completed flag.

signal step_changed(index: int, step: Dictionary)
signal finished()

const SAVE_PATH := "user://tutorial.cfg"
const SAVE_SECTION := "tutorial"
const SAVE_KEY := "completed"
const SAVE_VERSION := 1

const CARD_WIDTH := 560.0
const CARD_WIDTH_MEDIUM := 480.0
const CARD_WIDTH_NARROW_MAX := 420.0
const CARD_WIDTH_NARROW_MIN := 280.0
const CARD_PADDING_H := 32
const CARD_PADDING_V := 28
const TITLE_FONT_SIZE := 26
const TITLE_FONT_SIZE_NARROW := 20
const PROGRESS_HEIGHT := 4.0
const ACTION_BUTTON_WIDTH := 96.0
const BODY_MIN_HEIGHT := 64.0
const BODY_MIN_HEIGHT_NARROW := 48.0

const DEFAULT_STEPS: Array[Dictionary] = [
	{
		"title": "Welcome to SIGNAL 112",
		"text": "You dispatch police, fire and ambulance in one city. This short tour teaches the loop by doing: a call arrives, you send units, then you command them on scene.",
		"hint": "Skip at any time - the tour will not block the game."
	},
	{
		"title": "The city map",
		"text": "Roads, districts, calls and units live on the map. Drag with one finger or the mouse to pan, pinch or scroll to zoom, and tap a marker to inspect it.",
		"hint": "Tap a call marker to open it."
	},
	{
		"title": "Start the shift",
		"text": "The shift clock drives calls, traffic and unit movement. Press a speed button to begin - 1x is real time for the city, and you can pause whenever you need to think.",
		"hint": "Press 1x or faster in the top bar.",
		"action": "start_shift"
	},
	{
		"title": "Incoming calls",
		"text": "Calls arrive with branching dialogue. Your replies set flags that change severity and which services are needed.",
		"hint": "Tap a call in the Calls tab or on the map to answer it.",
		"action": "select_call"
	},
	{
		"title": "Dispatching units",
		"text": "In Dispatch, tick the units you want and press DISPATCH. The nearest unit usually arrives first, but service match and fatigue matter.",
		"hint": "Open Dispatch, tick one unit and press DISPATCH.",
		"action": "dispatch_unit"
	},
	{
		"title": "Tactical actions",
		"text": "When units reach the scene, the Tactical tab unlocks actions per service: pursue and cordon for police, spread control and rescue for fire, triage and transport for ambulance.",
		"hint": "Wait for arrival, open Tactical and run one action.",
		"action": "tactical_action"
	},
	{
		"title": "Headquarters",
		"text": "Headquarters spends your budget on crew, equipment, training and specialists. Better-equipped crews resolve incidents faster.",
		"hint": "Recruitment and equipment cost money; deployed units add upkeep."
	},
	{
		"title": "Patrols",
		"text": "Between calls, patrol idle units from the Units tab. Patrolling units are already on the street and respond faster.",
		"hint": "Rest tired crews - fatigue slows them down."
	},
	{
		"title": "Saving your shift",
		"text": "Save from the Saves menu at any time. Career progress, money and reputation carry over between shifts.",
		"hint": "Load a save and pick up exactly where you left off."
	}
]

## Tray tab that should be in front while a step waits for an action. The shell
## uses this so the player never has to guess where the next tap belongs.
const ACTION_FOCUS := {
	"select_call": "calls",
	"dispatch_unit": "dispatch",
	"tactical_action": "tactical",
	"patrol_unit": "units",
}

var _steps: Array[Dictionary] = []
var _index := 0
var _active := false
var _money := 0
var _has_money := false
var _context := ""

var _card: PanelContainer
var _center: CenterContainer
var _counter_label: Label
var _title_label: Label
var _meta_label: Label
var _progress_bar: ProgressBar
var _body_label: Label
var _hint_label: Label
var _skip_button: Button
var _next_button: Button
var _footer_spacer: Control


func _build_ui() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var overlay := ColorRect.new()
	overlay.color = UiTheme.with_alpha(UiTheme.BACKGROUND, 0.55)
	overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	# Never block the game: action-gated steps need the map and tray tappable.
	overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(overlay)

	_center = CenterContainer.new()
	_center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_center)

	_card = PanelContainer.new()
	_card.custom_minimum_size = Vector2(CARD_WIDTH, 0.0)
	# The card is guidance, not a modal: taps on its background must still reach
	# the map underneath, while its buttons keep working normally.
	_card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_center.add_child(_card)

	var content := VBoxContainer.new()
	content.mouse_filter = Control.MOUSE_FILTER_IGNORE
	content.add_theme_constant_override("separation", UiTheme.SPACE_MD)
	_card.add_child(content)

	_build_header(content)
	_build_body(content)
	_build_footer(content)

	_apply_meta()
	_render_step()
	visible = _active


func _build_header(parent: VBoxContainer) -> void:
	var header := HBoxContainer.new()
	header.mouse_filter = Control.MOUSE_FILTER_IGNORE
	header.add_theme_constant_override("separation", UiTheme.SPACE_SM)
	parent.add_child(header)
	header.add_child(_section_label("Tutorial"))
	header.add_child(_spacer())
	_counter_label = _label("0 / 0", UiTheme.FONT_SIZE_XS, UiTheme.MUTED)
	header.add_child(_counter_label)

	_title_label = _label("", TITLE_FONT_SIZE, UiTheme.TEXT)
	_title_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	parent.add_child(_title_label)

	_meta_label = _label("", UiTheme.FONT_SIZE_XS, UiTheme.AMBULANCE)
	_meta_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_meta_label.visible = false
	parent.add_child(_meta_label)

	_progress_bar = ProgressBar.new()
	_progress_bar.min_value = 0.0
	_progress_bar.max_value = 1.0
	_progress_bar.step = 0.001
	_progress_bar.value = 0.0
	_progress_bar.show_percentage = false
	_progress_bar.custom_minimum_size = Vector2(0.0, PROGRESS_HEIGHT)
	_progress_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(_progress_bar)


func _build_body(parent: VBoxContainer) -> void:
	_body_label = _label("", UiTheme.FONT_SIZE_MD, UiTheme.TEXT)
	_body_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_body_label.custom_minimum_size = Vector2(0.0, BODY_MIN_HEIGHT)
	parent.add_child(_body_label)

	_hint_label = _label("", UiTheme.FONT_SIZE_SM, UiTheme.AMBULANCE)
	_hint_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_hint_label.visible = false
	parent.add_child(_hint_label)


func _build_footer(parent: VBoxContainer) -> void:
	parent.add_child(_rule())

	var footer := HBoxContainer.new()
	footer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	footer.add_theme_constant_override("separation", UiTheme.SPACE_MD)
	parent.add_child(footer)

	_skip_button = _action_button("SKIP", "Skip the tutorial")
	_skip_button.pressed.connect(skip)
	footer.add_child(_skip_button)

	_footer_spacer = _spacer()
	footer.add_child(_footer_spacer)

	_next_button = _action_button("NEXT", "Go to the next tutorial step")
	_next_button.pressed.connect(next_step)
	UiTheme.style_primary_button(_next_button)
	footer.add_child(_next_button)


## Opens the tutorial at the first step. An empty array uses `DEFAULT_STEPS`.
func start(steps: Array[Dictionary] = []) -> void:
	var source: Array[Dictionary] = steps
	if source.is_empty():
		source = DEFAULT_STEPS
	_steps = _normalise_steps(source)
	_index = 0
	_active = not _steps.is_empty()
	visible = _active
	_render_step()
	if _active:
		step_changed.emit(_index, current_step())


## Advances one step; on the last step this finishes the tutorial.
func next_step() -> void:
	if not _active:
		return
	if _index + 1 >= _steps.size():
		_finish()
		return
	_index += 1
	_render_step()
	step_changed.emit(_index, current_step())


## Ends the tutorial early. The completed flag is still persisted so it is not
## auto-shown again; use `reset_completed()` to replay it.
func skip() -> void:
	if not _active:
		return
	_finish()


func current_step() -> Dictionary:
	if _index < 0 or _index >= _steps.size():
		return {}
	return _steps[_index].duplicate(true)


func current_index() -> int:
	return _index


## Fraction of steps reached, from 0.0 to 1.0 (the last step is 1.0).
func progress() -> float:
	if _steps.is_empty():
		return 0.0
	return clampf(float(_index + 1) / float(_steps.size()), 0.0, 1.0)


func is_active() -> bool:
	return _active


## Tray tab ("calls" / "dispatch" / "tactical" / "units") the current step needs
## in front, or "" when the step is informational.
static func focus_for_action(action_id: String) -> String:
	return str(ACTION_FOCUS.get(action_id.strip_edges(), ""))


func current_focus() -> String:
	if not _active:
		return ""
	return focus_for_action(str(current_step().get("action", "")))


## Temporarily hides the card (for example while a call dialogue needs the
## space) without ending the tutorial. `false` restores it.
func set_suspended(suspended: bool) -> void:
	if _card != null:
		_card.visible = not suspended and _active


## Optional context shown above the progress bar, for example the district.
func set_context(text: String) -> void:
	_context = text.strip_edges()
	_apply_meta()


## Optional current budget shown next to the context.
func set_money(value: int) -> void:
	_money = value
	_has_money = true
	_apply_meta()


## Persists the completed flag; called automatically when the tutorial ends.
static func save_completed() -> void:
	var config := ConfigFile.new()
	config.set_value(SAVE_SECTION, "version", SAVE_VERSION)
	config.set_value(SAVE_SECTION, SAVE_KEY, true)
	var error := config.save(SAVE_PATH)
	if error != OK:
		push_warning("TutorialPanel: could not write %s (%s)" % [SAVE_PATH, error_string(error)])


## True only when a readable config file stores a boolean completed flag.
## Missing, corrupt or malformed files simply count as not completed.
static func load_completed() -> bool:
	if not FileAccess.file_exists(SAVE_PATH):
		return false
	var config := ConfigFile.new()
	if config.load(SAVE_PATH) != OK:
		return false
	if not config.has_section_key(SAVE_SECTION, SAVE_KEY):
		return false
	var value: Variant = config.get_value(SAVE_SECTION, SAVE_KEY, false)
	if typeof(value) != TYPE_BOOL:
		return false
	return bool(value)


## Removes the stored flag so the tutorial can be shown again.
static func reset_completed() -> void:
	if FileAccess.file_exists(SAVE_PATH):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(SAVE_PATH))


func _finish() -> void:
	_active = false
	visible = false
	save_completed()
	finished.emit()


func _normalise_steps(source: Array[Dictionary]) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for index in source.size():
		var raw: Dictionary = source[index]
		var step: Dictionary = raw.duplicate(true)
		var title := str(step.get("title", "")).strip_edges()
		step["title"] = title if not title.is_empty() else ("Step %d" % (index + 1))
		if not step.has("text"):
			step["text"] = ""
		if not step.has("hint"):
			step["hint"] = ""
		if not step.has("action"):
			step["action"] = ""
		result.append(step)
	return result


func _render_step() -> void:
	if _counter_label == null:
		return
	var total := _steps.size()
	if total == 0:
		_counter_label.text = "0 / 0"
		_title_label.text = ""
		_body_label.text = ""
		_hint_label.text = ""
		_hint_label.visible = false
		_progress_bar.value = 0.0
		_next_button.text = "NEXT"
		_next_button.disabled = true
		_skip_button.disabled = true
		return
	_next_button.disabled = false
	_skip_button.disabled = false
	var step := current_step()
	_counter_label.text = "%d / %d" % [_index + 1, total]
	_title_label.text = str(step.get("title", ""))
	_body_label.text = str(step.get("text", ""))
	var hint := str(step.get("hint", "")).strip_edges()
	var action := str(step.get("action", "")).strip_edges()
	_hint_label.text = ("Now: %s" % hint) if not action.is_empty() else (("Hint: %s" % hint) if not hint.is_empty() else "")
	_hint_label.visible = not _hint_label.text.is_empty()
	_progress_bar.value = progress()
	if not action.is_empty():
		_next_button.text = "DO THE ACTION"
		_next_button.disabled = true
	else:
		_next_button.text = "FINISH" if _index >= total - 1 else "NEXT"


## Called by the game shell when the player performs a core-loop action. If the
## current tutorial step waits for that action, the tutorial advances itself.
func notify_action(action_id: String) -> void:
	if not _active:
		return
	var step := current_step()
	if str(step.get("action", "")) == action_id:
		next_step()


## A call can close before the player finishes the step it was teaching: the
## scene stabilises on its own, it fails, or it was a false alarm. Without this
## the tutorial would wait forever for a dispatch or tactical action on a call
## that no longer exists. Selection is left alone - another call can fulfil it.
func notify_call_closed() -> void:
	if not _active:
		return
	var action := str(current_step().get("action", ""))
	if action == "dispatch_unit" or action == "tactical_action":
		next_step()


func _apply_meta() -> void:
	if _meta_label == null:
		return
	var parts: Array[String] = []
	if not _context.is_empty():
		parts.append(_context)
	if _has_money:
		parts.append(Hud.format_money(_money))
	_meta_label.text = _join_text(parts, "  ·  ")
	_meta_label.visible = not parts.is_empty()


func _action_button(text: String, tooltip: String) -> Button:
	var button := Button.new()
	button.text = text
	button.tooltip_text = tooltip
	button.focus_mode = Control.FOCUS_ALL
	button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	button.custom_minimum_size = Vector2(ACTION_BUTTON_WIDTH, MIN_TOUCH_SIZE)
	return button


func _rule() -> ColorRect:
	var line := ColorRect.new()
	line.color = UiTheme.BORDER
	line.custom_minimum_size = Vector2(0.0, 1.0)
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return line


func _on_layout_mode_changed(mode: String) -> void:
	if _card == null:
		return
	var narrow := mode == "narrow"
	var card_width := CARD_WIDTH
	var padding_h := CARD_PADDING_H
	var padding_v := CARD_PADDING_V
	if _center != null:
		# Keep the card over the map, clear of the HUD and the phone tray.
		if narrow:
			_center.offset_left = 8.0
			_center.offset_right = -8.0
			_center.offset_top = 112.0
			_center.offset_bottom = -size.y * 0.40
		elif mode == "medium":
			_center.offset_left = 12.0
			_center.offset_right = -size.x * 0.44 - 12.0
			_center.offset_top = 118.0
			_center.offset_bottom = -12.0
		else:
			_center.offset_left = 0.0
			_center.offset_right = 0.0
			_center.offset_top = 0.0
			_center.offset_bottom = 0.0
	if mode == "medium":
		card_width = clampf(size.x * 0.5 - 24.0, 300.0, CARD_WIDTH_MEDIUM)
		padding_h = 24
		padding_v = 24
	elif narrow:
		var available := size.x - 16.0
		var target := available if available > 0.0 else CARD_WIDTH_NARROW_MAX
		card_width = clampf(target, CARD_WIDTH_NARROW_MIN, CARD_WIDTH_NARROW_MAX)
		padding_h = 16
		padding_v = 14
	_card.custom_minimum_size.x = card_width
	_card.add_theme_stylebox_override(
		"panel",
		UiTheme.padded(UiTheme.box(UiTheme.PANEL, UiTheme.BORDER, 1, 8), padding_h, padding_v)
	)
	_title_label.add_theme_font_size_override(
		"font_size", TITLE_FONT_SIZE_NARROW if narrow else TITLE_FONT_SIZE
	)
	_body_label.add_theme_font_size_override(
		"font_size", 14 if narrow else UiTheme.FONT_SIZE_MD
	)
	_body_label.custom_minimum_size.y = BODY_MIN_HEIGHT_NARROW if narrow else BODY_MIN_HEIGHT
	_hint_label.add_theme_font_size_override(
		"font_size", UiTheme.FONT_SIZE_XS if narrow else UiTheme.FONT_SIZE_SM
	)
	# Touch layouts get full-width 44 px actions; desktop keeps them compact.
	_footer_spacer.visible = not narrow
	_skip_button.size_flags_horizontal = (
		Control.SIZE_EXPAND_FILL if narrow else Control.SIZE_SHRINK_BEGIN
	)
	_next_button.size_flags_horizontal = (
		Control.SIZE_EXPAND_FILL if narrow else Control.SIZE_SHRINK_END
	)
	_skip_button.custom_minimum_size.y = MIN_TOUCH_SIZE
	_next_button.custom_minimum_size.y = MIN_TOUCH_SIZE
