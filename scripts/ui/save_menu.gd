class_name SaveMenu
extends UiPanel
## Save / load slot menu overlay.
##
## A full-screen dark overlay with a scrollable list of save slots. The lead
## populates it from `SaveService` with `set_slots()` and reacts to the emitted
## signals by saving, loading or deleting through the service. The menu is
## hidden by default; call `show()` to open it.

signal save_requested(slot: String)
signal load_requested(slot: String)
signal delete_requested(slot: String)
signal close_requested()

const MODE_SAVE := "save"
const MODE_LOAD := "load"

const CARD_WIDTH := 640.0
const CARD_WIDTH_MEDIUM := 520.0
const CARD_WIDTH_NARROW_MAX := 420.0
const CARD_WIDTH_NARROW_MIN := 280.0
const CARD_PADDING_H := 24
const CARD_PADDING_V := 20
const ACTION_BUTTON_WIDTH := 88.0
const LIST_MIN_HEIGHT := 200.0
const TITLE_FONT_SIZE := 26
const TITLE_FONT_SIZE_NARROW := 20

var _mode := MODE_SAVE
var _slots: Array[Dictionary] = []
var _selected_slot := ""
var _new_slot_name := ""

var _card: PanelContainer
var _title_label: Label
var _mode_hint: Label
var _mode_save_button: Button
var _mode_load_button: Button
var _list: VBoxContainer
var _empty_label: Label
var _new_slot_block: VBoxContainer
var _new_slot_edit: LineEdit
var _new_slot_save_button: Button
var _new_slot_hint: Label

# slot -> row widgets, rebuilt from `_slots` every refresh.
var _rows: Dictionary = {}
var _row_action_buttons: Dictionary = {}
var _row_delete_buttons: Dictionary = {}


func _build_ui() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	visible = false

	var overlay := ColorRect.new()
	overlay.color = UiTheme.with_alpha(UiTheme.BACKGROUND, 0.9)
	overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(overlay)

	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(center)

	_card = PanelContainer.new()
	_card.custom_minimum_size = Vector2(CARD_WIDTH, 0.0)
	_card.mouse_filter = Control.MOUSE_FILTER_STOP
	center.add_child(_card)

	var content := VBoxContainer.new()
	content.add_theme_constant_override("separation", UiTheme.SPACE_MD)
	_card.add_child(content)

	_build_header(content)
	_build_list(content)
	_build_new_slot(content)

	_apply_mode()
	_apply_new_slot_state()


func _build_header(parent: VBoxContainer) -> void:
	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", UiTheme.SPACE_MD)
	parent.add_child(header)

	_title_label = _label("SAVE GAME", TITLE_FONT_SIZE, UiTheme.TEXT)
	header.add_child(_title_label)
	header.add_child(_spacer())

	_mode_save_button = _make_mode_button("SAVE", MODE_SAVE)
	header.add_child(_mode_save_button)
	_mode_load_button = _make_mode_button("LOAD", MODE_LOAD)
	header.add_child(_mode_load_button)

	var close_button := Button.new()
	close_button.text = "CLOSE"
	close_button.tooltip_text = "Close the save menu"
	close_button.focus_mode = Control.FOCUS_ALL
	close_button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	close_button.custom_minimum_size = Vector2(ACTION_BUTTON_WIDTH, MIN_TOUCH_SIZE)
	close_button.pressed.connect(_on_close_pressed)
	header.add_child(close_button)

	_mode_hint = _label("", UiTheme.FONT_SIZE_SM, UiTheme.MUTED)
	_mode_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	parent.add_child(_mode_hint)
	parent.add_child(_rule())


func _build_list(parent: VBoxContainer) -> void:
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(0.0, LIST_MIN_HEIGHT)
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	parent.add_child(scroll)

	var body := VBoxContainer.new()
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", UiTheme.SPACE_SM)
	scroll.add_child(body)

	_list = VBoxContainer.new()
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list.add_theme_constant_override("separation", UiTheme.SPACE_SM)
	body.add_child(_list)

	_empty_label = _label("No saves yet", UiTheme.FONT_SIZE_SM, UiTheme.MUTED)
	_empty_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_empty_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.add_child(_empty_label)


func _build_new_slot(parent: VBoxContainer) -> void:
	_new_slot_block = VBoxContainer.new()
	_new_slot_block.add_theme_constant_override("separation", UiTheme.SPACE_XS)
	parent.add_child(_new_slot_block)

	_new_slot_block.add_child(_section_label("New slot"))

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", UiTheme.SPACE_SM)
	_new_slot_block.add_child(row)

	_new_slot_edit = LineEdit.new()
	_new_slot_edit.text = _new_slot_name
	_new_slot_edit.placeholder_text = "New slot"
	_new_slot_edit.max_length = SaveService.MAX_SLOT_LENGTH
	_new_slot_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_new_slot_edit.custom_minimum_size = Vector2(0.0, MIN_TOUCH_SIZE)
	_new_slot_edit.focus_mode = Control.FOCUS_ALL
	_new_slot_edit.text_changed.connect(_on_new_slot_text_changed)
	_new_slot_edit.text_submitted.connect(_on_new_slot_submitted)
	row.add_child(_new_slot_edit)

	_new_slot_save_button = Button.new()
	_new_slot_save_button.text = "SAVE"
	_new_slot_save_button.tooltip_text = "Save the current game into a new slot"
	_new_slot_save_button.focus_mode = Control.FOCUS_ALL
	_new_slot_save_button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_new_slot_save_button.custom_minimum_size = Vector2(ACTION_BUTTON_WIDTH, MIN_TOUCH_SIZE)
	_new_slot_save_button.pressed.connect(_on_new_slot_pressed)
	UiTheme.style_primary_button(_new_slot_save_button)
	row.add_child(_new_slot_save_button)

	_new_slot_hint = _label("", UiTheme.FONT_SIZE_XS, UiTheme.MUTED)
	_new_slot_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_new_slot_block.add_child(_new_slot_hint)


## Small segmented SAVE / LOAD control in the header.
func _make_mode_button(text: String, mode: String) -> Button:
	var button := Button.new()
	button.text = text
	button.toggle_mode = true
	button.focus_mode = Control.FOCUS_ALL
	button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	button.custom_minimum_size = Vector2(56.0, MIN_TOUCH_SIZE)
	button.add_theme_font_size_override("font_size", UiTheme.FONT_SIZE_XS)
	button.pressed.connect(set_mode.bind(mode))
	return button


## Switches between `"save"` and `"load"`; any other value is ignored.
func set_mode(mode: String) -> void:
	var normalised := mode.strip_edges().to_lower()
	if normalised != MODE_SAVE and normalised != MODE_LOAD:
		return
	_mode = normalised
	_apply_mode()


func mode() -> String:
	return _mode


## Replaces the slot list. Rows are `{slot, saved_at (unix int), summary}`.
func set_slots(rows: Array[Dictionary]) -> void:
	_slots.clear()
	for row in rows:
		_slots.append(row.duplicate(true))
	if not _selected_slot.is_empty() and not _has_slot(_selected_slot):
		_selected_slot = ""
	_rebuild()


func selected_slot() -> String:
	return _selected_slot


## Highlights a slot without emitting any signal. An empty string clears it.
func select_slot(slot: String) -> void:
	_selected_slot = slot
	_apply_selection()


## Fills the new-slot field (safe before the widget enters the tree).
func set_new_slot_name(text: String) -> void:
	_new_slot_name = text
	if _new_slot_edit != null and _new_slot_edit.text != text:
		_new_slot_edit.text = text
	_apply_new_slot_state()


## Rebuilds the slot rows from the data passed to `set_slots`.
func refresh() -> void:
	_rebuild()
	_apply_new_slot_state()


## Formats a Unix timestamp as `YYYY-MM-DD HH:MM` in the system timezone;
## non-positive values are shown as "Never" (an empty slot).
static func format_timestamp(unix: int) -> String:
	if unix <= 0:
		return "Never"
	var parts := Time.get_datetime_dict_from_unix_time(unix)
	return "%04d-%02d-%02d %02d:%02d" % [
		int(parts.get("year", 1970)),
		int(parts.get("month", 1)),
		int(parts.get("day", 1)),
		int(parts.get("hour", 0)),
		int(parts.get("minute", 0)),
	]


func _apply_mode() -> void:
	var save_mode := _mode == MODE_SAVE
	if _title_label != null:
		_title_label.text = "SAVE GAME" if save_mode else "LOAD GAME"
	if _mode_save_button != null:
		_mode_save_button.set_pressed_no_signal(save_mode)
	if _mode_load_button != null:
		_mode_load_button.set_pressed_no_signal(not save_mode)
	if _mode_hint != null:
		if save_mode:
			_mode_hint.text = "Choose a slot to overwrite, or create a new one below."
		else:
			_mode_hint.text = "Choose a slot to load."
	if _new_slot_block != null:
		_new_slot_block.visible = save_mode
	_apply_new_slot_state()
	_rebuild()


func _apply_new_slot_state() -> void:
	if _new_slot_save_button == null or _new_slot_hint == null:
		return
	var trimmed := _new_slot_name.strip_edges()
	var valid := SaveService.is_valid_slot(trimmed)
	_new_slot_save_button.disabled = not valid
	var hint := ""
	var color := UiTheme.MUTED
	if trimmed.is_empty():
		hint = ""
	elif not valid:
		color = UiTheme.WARNING
		if trimmed.length() > SaveService.MAX_SLOT_LENGTH:
			hint = "Slot names are at most %d characters long." % SaveService.MAX_SLOT_LENGTH
		else:
			hint = "Slot names allow letters, digits, dashes and underscores; reserved names are rejected."
	else:
		if _has_slot(trimmed):
			color = UiTheme.WARNING
			hint = "This will overwrite the existing save \"%s\"." % trimmed
		else:
			hint = "Ready to save as \"%s\"." % trimmed
	_new_slot_hint.text = hint
	_new_slot_hint.visible = _mode == MODE_SAVE and not hint.is_empty()
	_new_slot_hint.add_theme_color_override("font_color", color)


func _rebuild() -> void:
	if _list == null:
		return
	_clear_children(_list)
	_rows.clear()
	_row_action_buttons.clear()
	_row_delete_buttons.clear()
	for row in _slots:
		_list.add_child(_make_row(row))
	if _empty_label != null:
		_empty_label.visible = _slots.is_empty()
	_apply_selection()


func _make_row(row: Dictionary) -> PanelContainer:
	var slot := str(row.get("slot", ""))
	var saved_at := int(row.get("saved_at", 0))
	var summary := str(row.get("summary", "")).strip_edges()
	var reason := _row_disabled_reason(row)

	var panel := PanelContainer.new()
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	panel.custom_minimum_size = Vector2(0.0, _row_height())
	panel.add_theme_stylebox_override("panel", _row_style(false))
	panel.gui_input.connect(_on_row_gui_input.bind(slot))

	var margin := _margin(UiTheme.SPACE_MD, UiTheme.SPACE_SM)
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(margin)

	var line := HBoxContainer.new()
	line.add_theme_constant_override("separation", UiTheme.SPACE_SM)
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	margin.add_child(line)

	var info := VBoxContainer.new()
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info.add_theme_constant_override("separation", 0)
	info.mouse_filter = Control.MOUSE_FILTER_IGNORE
	line.add_child(info)

	var display_name := slot if not slot.is_empty() else "Unnamed slot"
	var name_label := _label(display_name, _title_size(), UiTheme.TEXT)
	name_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	name_label.clip_text = true
	info.add_child(name_label)

	var summary_text := summary if not summary.is_empty() else "No summary"
	var meta_parts: Array[String] = [SaveMenu.format_timestamp(saved_at), summary_text]
	var meta := _label(_join_text(meta_parts, "  ·  "), _meta_size(), UiTheme.MUTED)
	meta.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	meta.clip_text = true
	info.add_child(meta)

	if not reason.is_empty():
		var reason_label := _label(reason, _meta_size(), UiTheme.WARNING)
		reason_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		reason_label.clip_text = true
		info.add_child(reason_label)

	var action := Button.new()
	action.text = "Save" if _mode == MODE_SAVE else "Load"
	action.disabled = not reason.is_empty()
	if action.disabled:
		action.tooltip_text = reason
	elif _mode == MODE_SAVE:
		action.tooltip_text = "Overwrite this slot" if saved_at > 0 else "Save into this slot"
	else:
		action.tooltip_text = "Load this save"
	action.focus_mode = Control.FOCUS_ALL
	action.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	action.custom_minimum_size = Vector2(ACTION_BUTTON_WIDTH, MIN_TOUCH_SIZE)
	action.pressed.connect(_on_row_action_pressed.bind(slot))
	line.add_child(action)

	var delete_reason := _delete_disabled_reason(row)
	var delete_button := Button.new()
	delete_button.text = "Delete"
	delete_button.disabled = not delete_reason.is_empty()
	delete_button.tooltip_text = delete_reason if delete_button.disabled else "Delete this save"
	delete_button.focus_mode = Control.FOCUS_ALL
	delete_button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	delete_button.custom_minimum_size = Vector2(ACTION_BUTTON_WIDTH, MIN_TOUCH_SIZE)
	delete_button.add_theme_color_override("font_color", UiTheme.DANGER)
	delete_button.add_theme_color_override("font_hover_color", UiTheme.DANGER)
	delete_button.pressed.connect(_on_row_delete_pressed.bind(slot))
	line.add_child(delete_button)

	_rows[slot] = panel
	_row_action_buttons[slot] = action
	_row_delete_buttons[slot] = delete_button
	return panel


## Why the row's Save / Load button is disabled, or "" when it is enabled.
func _row_disabled_reason(row: Dictionary) -> String:
	var slot := str(row.get("slot", ""))
	if not SaveService.is_valid_slot(slot):
		return "Invalid slot name"
	if _mode == MODE_LOAD and int(row.get("saved_at", 0)) <= 0:
		return "Nothing saved in this slot yet"
	return ""


func _delete_disabled_reason(row: Dictionary) -> String:
	var slot := str(row.get("slot", ""))
	if not SaveService.is_valid_slot(slot):
		return "Invalid slot name"
	if int(row.get("saved_at", 0)) <= 0:
		return "Nothing saved in this slot yet"
	return ""


func _row_style(selected: bool) -> StyleBoxFlat:
	if selected:
		return UiTheme.box(UiTheme.with_alpha(UiTheme.POLICE, 0.14), UiTheme.POLICE, 1, 4)
	return UiTheme.box(UiTheme.PANEL_ALT, UiTheme.BORDER, 1, 4)


func _apply_selection() -> void:
	for key in _rows:
		var panel: PanelContainer = _rows[key] as PanelContainer
		if panel == null:
			continue
		panel.add_theme_stylebox_override("panel", _row_style(str(key) == _selected_slot))


func _has_slot(slot: String) -> bool:
	for row in _slots:
		if str(row.get("slot", "")) == slot:
			return true
	return false


func _on_row_gui_input(event: InputEvent, slot: String) -> void:
	if event is InputEventMouseButton:
		var mouse := event as InputEventMouseButton
		if mouse.button_index == MOUSE_BUTTON_LEFT and mouse.pressed:
			select_slot(slot)
			accept_event()


func _on_row_action_pressed(slot: String) -> void:
	if not SaveService.is_valid_slot(slot):
		return
	if _mode == MODE_SAVE:
		save_requested.emit(slot)
	else:
		load_requested.emit(slot)


func _on_row_delete_pressed(slot: String) -> void:
	if not SaveService.is_valid_slot(slot):
		return
	delete_requested.emit(slot)


func _on_new_slot_text_changed(text: String) -> void:
	_new_slot_name = text
	_apply_new_slot_state()


func _on_new_slot_submitted(text: String) -> void:
	set_new_slot_name(text)
	_on_new_slot_pressed()


func _on_new_slot_pressed() -> void:
	var slot := _new_slot_name.strip_edges()
	if not SaveService.is_valid_slot(slot):
		return
	save_requested.emit(slot)


func _on_close_pressed() -> void:
	close_requested.emit()
	visible = false


## Android back / Escape closes the save menu like the CLOSE button.
func _unhandled_key_input(event: InputEvent) -> void:
	if visible and event.is_action_pressed("ui_cancel"):
		_on_close_pressed()
		accept_event()


func _on_layout_mode_changed(mode: String) -> void:
	if _card == null:
		return
	var narrow := mode == "narrow"
	var card_width := CARD_WIDTH
	var padding_h := CARD_PADDING_H
	var padding_v := CARD_PADDING_V
	if mode == "medium":
		card_width = CARD_WIDTH_MEDIUM
		padding_h = 20
	elif narrow:
		var available := size.x - 24.0
		var target := available if available > 0.0 else CARD_WIDTH_NARROW_MAX
		card_width = clampf(target, CARD_WIDTH_NARROW_MIN, CARD_WIDTH_NARROW_MAX)
		padding_h = 12
		padding_v = 12
	_card.custom_minimum_size.x = card_width
	_card.add_theme_stylebox_override(
		"panel",
		UiTheme.padded(UiTheme.box(UiTheme.PANEL, UiTheme.BORDER, 1, 8), padding_h, padding_v)
	)
	if _title_label != null:
		_title_label.add_theme_font_size_override(
			"font_size", TITLE_FONT_SIZE_NARROW if narrow else TITLE_FONT_SIZE
		)
	_rebuild()


func _row_height() -> float:
	return 56.0 if is_narrow() else 60.0


func _title_size() -> int:
	return UiTheme.FONT_SIZE_SM if is_narrow() else UiTheme.FONT_SIZE_MD


func _meta_size() -> int:
	return 9 if is_narrow() else UiTheme.FONT_SIZE_XS


func _rule() -> ColorRect:
	var line := ColorRect.new()
	line.color = UiTheme.BORDER
	line.custom_minimum_size = Vector2(0.0, 1.0)
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return line
