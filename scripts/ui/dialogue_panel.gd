class_name DialoguePanel
extends UiPanel
## Caller dialogue popup: caller text, branching choice buttons and a close button.

signal choice_selected(index: int)
signal closed
## The player wants to leave the call open but send units right now.
signal dispatch_requested

var _frame: PanelContainer
var _caller_label: Label
var _choices_box: VBoxContainer
var _pending_call: Dictionary = {}
var _title: Label
var _transcript := ""
var _last_line := ""
var _call_scroll: ScrollContainer
var _voice_enabled := true
var _voice_button: Button
var _voice_index := 0
var _voice_pitch := 1.0
var _voice_rate := 1.0
var _call_history: Dictionary = {}
var _current_call := ""


func _build_ui() -> void:
	custom_minimum_size = Vector2(320.0, 180.0)
	visible = false

	_frame = PanelContainer.new()
	_frame.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_frame.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_frame)

	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", UiTheme.SPACE_MD)
	_frame.add_child(root)

	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", UiTheme.SPACE_SM)
	root.add_child(header)
	_title = _label("112 | LIVE CALL", 16, UiTheme.AMBULANCE)
	_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_title.clip_text = true
	header.add_child(_title)
	var units_button := Button.new()
	units_button.text = "UNITS"
	units_button.tooltip_text = "Keep the call open and send units now"
	units_button.custom_minimum_size = Vector2(_touch_height(), _touch_height())
	units_button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	units_button.pressed.connect(func() -> void: dispatch_requested.emit())
	header.add_child(units_button)

	_voice_button = Button.new()
	_voice_button.text = "VOICE"
	_voice_button.toggle_mode = true
	_voice_button.set_pressed_no_signal(true)
	_voice_button.custom_minimum_size.y = 44
	_voice_button.toggled.connect(_toggle_voice)
	header.add_child(_voice_button)

	var close_button := Button.new()
	close_button.text = "MINIMISE"
	close_button.tooltip_text = "Close call"
	close_button.focus_mode = Control.FOCUS_ALL
	close_button.custom_minimum_size = Vector2(_touch_height(), _touch_height())
	close_button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	close_button.pressed.connect(close_panel)
	header.add_child(close_button)

	_caller_label = _label("", UiTheme.FONT_SIZE_MD, UiTheme.TEXT)
	_caller_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_caller_label.custom_minimum_size = Vector2(0.0, 48.0)
	var scroll := ScrollContainer.new()
	_call_scroll = scroll
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root.add_child(scroll)
	var conversation := VBoxContainer.new()
	conversation.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(conversation)
	conversation.add_child(_caller_label)

	# Choices stay outside the transcript scroll: with a long call the answer
	# buttons used to be pushed below the fold where a thumb could not reach
	# them. They are the most important controls in the sheet, so they get a
	# fixed slice at the bottom and the transcript gets the rest.
	_choices_box = VBoxContainer.new()
	_choices_box.add_theme_constant_override("separation", UiTheme.SPACE_XS)
	root.add_child(_choices_box)

	_apply_pending_call()


func show_call(text: String, choices: Array[Dictionary]) -> void:
	if _choices_box == null:
		_pending_call = {"text": text, "choices": choices}
		return
	if text != _last_line:
		_transcript += "CALLER: " + text + "\n\n"
		_last_line = text
		_speak_caller(text)
	_caller_label.text = _transcript
	call_deferred("_scroll_to_latest")
	_clear_children(_choices_box)
	for index in choices.size():
		var choice := choices[index]
		var button := Button.new()
		var response := str(choice.get("text", "Option %d" % (index + 1)))
		button.tooltip_text = response
		var response_label := _label(response, 15)
		response_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		response_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		response_label.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		response_label.offset_left = 8
		response_label.offset_right = -8
		response_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		button.add_child(response_label)
		button.alignment = HORIZONTAL_ALIGNMENT_LEFT
		button.clip_text = true
		button.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		button.focus_mode = Control.FOCUS_ALL
		button.custom_minimum_size = Vector2(0.0, maxf(_touch_height(), 24.0 + ceilf(float(response.length()) / 28.0) * 20.0))
		button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		button.pressed.connect(_on_choice_pressed.bind(index))
		_choices_box.add_child(button)
	if choices.is_empty():
		var empty := _label("Call complete — continue on the map.", UiTheme.FONT_SIZE_SM, UiTheme.MUTED)
		_choices_box.add_child(empty)
	visible = true
	if is_inside_tree() and _choices_box.get_child_count() > 0:
		var first := _choices_box.get_child(0)
		if first is Button:
			(first as Button).grab_focus()


func close_panel() -> void:
	if not visible:
		return
	visible = false
	if _voice_enabled and tts_available():
		DisplayServer.tts_stop()
	closed.emit()


func _apply_pending_call() -> void:
	if _pending_call.is_empty():
		return
	var text := str(_pending_call.get("text", ""))
	var choices: Array[Dictionary] = []
	var raw: Variant = _pending_call.get("choices", [])
	if typeof(raw) == TYPE_ARRAY:
		var items: Array = raw
		for item in items:
			if typeof(item) == TYPE_DICTIONARY:
				var choice: Dictionary = item
				choices.append(choice)
	_pending_call.clear()
	show_call(text, choices)


func _on_choice_pressed(index: int) -> void:
	choice_selected.emit(index)


func _unhandled_key_input(event: InputEvent) -> void:
	if visible and event.is_action_pressed("ui_cancel"):
		close_panel()
		accept_event()


func _on_layout_mode_changed(mode: String) -> void:
	if _caller_label == null:
		return
	var font_size := UiTheme.FONT_SIZE_SM if mode == "narrow" else UiTheme.FONT_SIZE_MD
	_caller_label.add_theme_font_size_override("font_size", font_size)
	for child in _choices_box.get_children():
		if child is Button:
			(child as Button).add_theme_font_size_override("font_size", font_size)


func reset_call_history() -> void:
	_call_history.clear()
	_current_call = ""
	_transcript = ""
	_last_line = ""

func begin_call(title: String, caller_label: String = "", voice: Dictionary = {}) -> void:
	if not _current_call.is_empty():
		_call_history[_current_call] = {"transcript": _transcript, "last_line": _last_line}
	_current_call = title
	var history: Dictionary = _call_history.get(title, {})
	_transcript = str(history.get("transcript", ""))
	_last_line = str(history.get("last_line", ""))
	_voice_index = int(voice.get("voice_index", posmod(title.hash(), 97)))
	_voice_pitch = float(voice.get("pitch", 0.90 + float(_voice_index % 5) * 0.05))
	_voice_rate = float(voice.get("rate", 0.92 + float(_voice_index % 7) * 0.04))
	if _title != null:
		_title.text = "112 | " + title
		if not caller_label.is_empty():
			_title.text += " | " + caller_label

func record_response(text: String) -> void:
	_transcript += "YOU: " + text + "\n\n"

func finish_call(text: String) -> void:
	var empty: Array[Dictionary] = []
	show_call(text, empty)
	_caller_label.text += "\nCALL ENDED. Continue dispatch on the map."
	_clear_children(_choices_box)
	var button := Button.new()
	button.text = "BACK TO MAP"
	button.custom_minimum_size.y = 56
	button.pressed.connect(close_panel)
	_choices_box.add_child(button)

func _scroll_to_latest() -> void:
	if _call_scroll != null:
		_call_scroll.scroll_vertical = int(_call_scroll.get_v_scroll_bar().max_value)

func record_system(text: String) -> void:
	_transcript += text + "\n\n"

## Whether text-to-speech can be used without spamming engine errors.
##
## Linux builds report the TTS feature even when no speech-dispatcher is
## running (CI, containers, many desktops), and every call then logs
## `Parameter "synth" is null`. The shipped targets are Windows, Android and
## Web, so voice is limited to platforms where the backend is dependable; the
## call transcript is always readable without it.
static func tts_available() -> bool:
	if not DisplayServer.has_feature(DisplayServer.FEATURE_TEXT_TO_SPEECH):
		return false
	return (
		OS.has_feature("android")
		or OS.has_feature("ios")
		or OS.has_feature("windows")
		or OS.has_feature("web")
		or OS.has_feature("macos")
	)

func _toggle_voice(enabled: bool) -> void:
	_voice_enabled = enabled
	if not tts_available():
		return
	if enabled:
		_speak_caller(_last_line)
	else:
		DisplayServer.tts_stop()

func _speak_caller(text: String) -> void:
	if not _voice_enabled or text.is_empty() or not tts_available():
		return
	var voices := DisplayServer.tts_get_voices_for_language("en")
	if not voices.is_empty():
		DisplayServer.tts_speak(text, voices[_voice_index % voices.size()], 85, _voice_pitch, _voice_rate, 0, true)
