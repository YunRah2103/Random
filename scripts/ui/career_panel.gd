class_name CareerPanel
extends UiPanel
## Career progression screen: rank ladder, XP progress, station / vehicle
## purchases and region unlocks.
##
## Full-screen modal built entirely in code. The lead fills it from `Career`
## and `Economy` through the `set_*` methods (rows are plain dictionaries),
## listens to `purchase_requested` to spend money and `close_requested` to
## hide the panel.

signal purchase_requested(kind: String, id: String)
signal close_requested
## The fleet screen also owns the personnel side: it asks the shell to open
## Headquarters instead of keeping a second top-level menu for it.
signal personnel_requested

const KIND_STATION := "station"
const KIND_VEHICLE := "vehicle"
const KIND_REGION := "region"

const ACTION_BUY := "BUY"
const ACTION_UNLOCK := "UNLOCK"

const ROW_ACTION_HEIGHT := 32.0
const ROW_ACTION_WIDTH := 84.0
const XP_BAR_HEIGHT := 6.0

var _summary: Dictionary = {}
var _rows: Dictionary = {}

var _outer_margin: MarginContainer
var _title_label: Label
var _rank_label: Label
var _xp_bar: ProgressBar
var _xp_label: Label
var _money_label: Label
var _personnel_button: Button
var _close_button: Button
var _rank_rows_box: VBoxContainer
var _rows_boxes: Dictionary = {}
var _empty_labels: Dictionary = {}


func _ready() -> void:
	set_process_unhandled_input(true)
	super()


func _build_ui() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var overlay := ColorRect.new()
	overlay.color = UiTheme.with_alpha(UiTheme.BACKGROUND, 0.92)
	overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(overlay)

	_outer_margin = _margin(UiTheme.SPACE_LG, UiTheme.SPACE_LG)
	_outer_margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_outer_margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_outer_margin)

	var frame := PanelContainer.new()
	frame.mouse_filter = Control.MOUSE_FILTER_STOP
	frame.add_theme_stylebox_override(
		"panel",
		UiTheme.padded(
			UiTheme.box(UiTheme.PANEL, UiTheme.BORDER_STRONG, 1, 8), UiTheme.SPACE_LG, UiTheme.SPACE_MD
		)
	)
	_outer_margin.add_child(frame)

	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", UiTheme.SPACE_MD)
	frame.add_child(root)

	_build_header(root)
	root.add_child(_rule())

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	root.add_child(scroll)

	var margin := _margin(UiTheme.SPACE_SM, UiTheme.SPACE_SM)
	margin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(margin)

	var sections := VBoxContainer.new()
	sections.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sections.add_theme_constant_override("separation", UiTheme.SPACE_LG)
	margin.add_child(sections)

	_build_promotions_section(sections)
	_build_shop_section(sections)
	_build_regions_section(sections)

	refresh()


func _build_header(parent: VBoxContainer) -> void:
	var header := VBoxContainer.new()
	header.add_theme_constant_override("separation", UiTheme.SPACE_SM)
	parent.add_child(header)

	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", UiTheme.SPACE_MD)
	header.add_child(top)

	_title_label = _label("FLEET", UiTheme.FONT_SIZE_XL, UiTheme.TEXT)
	top.add_child(_title_label)
	top.add_child(_spacer())

	var money_block := VBoxContainer.new()
	money_block.add_theme_constant_override("separation", 0)
	money_block.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	top.add_child(money_block)

	money_block.add_child(_section_label("Budget"))
	_money_label = _label(Hud.format_money(0), UiTheme.FONT_SIZE_LG, UiTheme.AMBULANCE)
	_money_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	money_block.add_child(_money_label)

	_personnel_button = Button.new()
	_personnel_button.text = "PERSONNEL"
	_personnel_button.tooltip_text = "Recruit, equip and train staff at Headquarters"
	_personnel_button.focus_mode = Control.FOCUS_ALL
	_personnel_button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_personnel_button.custom_minimum_size = Vector2(96.0, 32.0)
	_personnel_button.add_theme_font_size_override("font_size", UiTheme.FONT_SIZE_SM)
	_personnel_button.pressed.connect(_on_personnel_pressed)
	top.add_child(_personnel_button)

	_close_button = Button.new()
	_close_button.text = "CLOSE"
	_close_button.tooltip_text = "Close the fleet screen"
	_close_button.focus_mode = Control.FOCUS_ALL
	_close_button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_close_button.custom_minimum_size = Vector2(72.0, 32.0)
	_close_button.add_theme_font_size_override("font_size", UiTheme.FONT_SIZE_SM)
	_close_button.pressed.connect(_on_close_pressed)
	top.add_child(_close_button)

	var rank_row := HBoxContainer.new()
	rank_row.add_theme_constant_override("separation", UiTheme.SPACE_MD)
	header.add_child(rank_row)

	var first_title := "Dispatcher"
	if not Career.RANKS.is_empty():
		first_title = str(Career.RANKS[0].get("title", first_title))
	_rank_label = _label(first_title, UiTheme.FONT_SIZE_MD, UiTheme.POLICE)
	rank_row.add_child(_rank_label)

	_xp_bar = ProgressBar.new()
	_xp_bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_xp_bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_xp_bar.custom_minimum_size = Vector2(120.0, XP_BAR_HEIGHT)
	_xp_bar.max_value = 100.0
	_xp_bar.show_percentage = false
	_xp_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rank_row.add_child(_xp_bar)

	_xp_label = _label("0 XP", UiTheme.FONT_SIZE_XS, UiTheme.MUTED)
	_xp_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	rank_row.add_child(_xp_label)


func _build_promotions_section(parent: VBoxContainer) -> void:
	parent.add_child(_section_header("Promotions"))
	_rank_rows_box = VBoxContainer.new()
	_rank_rows_box.add_theme_constant_override("separation", UiTheme.SPACE_SM)
	parent.add_child(_rank_rows_box)


func _build_shop_section(parent: VBoxContainer) -> void:
	parent.add_child(_section_header("Stations & vehicles"))
	parent.add_child(_section_label("Stations"))
	_rows_boxes[KIND_STATION] = _build_row_group(parent, KIND_STATION, "No stations available")
	parent.add_child(_section_label("Vehicles"))
	_rows_boxes[KIND_VEHICLE] = _build_row_group(parent, KIND_VEHICLE, "No vehicles available")


func _build_regions_section(parent: VBoxContainer) -> void:
	parent.add_child(_section_header("Regions"))
	_rows_boxes[KIND_REGION] = _build_row_group(parent, KIND_REGION, "No regions available")


func _build_row_group(parent: VBoxContainer, kind: String, empty_text: String) -> VBoxContainer:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", UiTheme.SPACE_SM)
	parent.add_child(box)

	var empty := _label(empty_text, UiTheme.FONT_SIZE_SM, UiTheme.MUTED)
	empty.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	parent.add_child(empty)
	_empty_labels[kind] = empty
	return box


# --- Public API -------------------------------------------------------------


## Header values: `{rank_title, xp, next_rank_xp, money}`. Missing keys fall
## back to the current career rank derived from `xp`.
func set_career_summary(summary: Dictionary) -> void:
	_summary = summary.duplicate(true)
	refresh()


func set_stations(rows: Array[Dictionary]) -> void:
	_set_rows(KIND_STATION, rows)


func set_vehicles(rows: Array[Dictionary]) -> void:
	_set_rows(KIND_VEHICLE, rows)


func set_regions(rows: Array[Dictionary]) -> void:
	_set_rows(KIND_REGION, rows)


## Re-renders the header, the promotion ladder and every purchase section
## from the cached state.
func refresh() -> void:
	if _title_label == null:
		return
	_update_header()
	_rebuild_promotions()
	for kind in _rows_boxes:
		_rebuild_rows(str(kind))


# --- Internals --------------------------------------------------------------


func _set_rows(kind: String, rows: Array[Dictionary]) -> void:
	var stored: Array[Dictionary] = []
	for row in rows:
		stored.append(row.duplicate(true))
	_rows[kind] = stored
	if _rows_boxes.has(kind):
		_rebuild_rows(kind)


func _rebuild_rows(kind: String) -> void:
	var box: VBoxContainer = _rows_boxes.get(kind)
	if box == null:
		return
	_clear_children(box)
	var rows: Array = []
	var stored: Variant = _rows.get(kind)
	if stored is Array:
		rows = stored
	for row in rows:
		if row is Dictionary:
			var row_data: Dictionary = row
			box.add_child(_make_row(kind, row_data))
	var empty: Label = _empty_labels.get(kind)
	if empty != null:
		empty.visible = rows.is_empty()


func _rebuild_promotions() -> void:
	if _rank_rows_box == null:
		return
	_clear_children(_rank_rows_box)
	var current := _current_rank_index()
	for index in Career.RANKS.size():
		var rank_data: Dictionary = Career.RANKS[index]
		_rank_rows_box.add_child(_make_rank_row(index, rank_data, current))


func _make_rank_row(index: int, rank_data: Dictionary, current: int) -> PanelContainer:
	var is_current := index == current
	var reached := index <= current

	var panel := PanelContainer.new()
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_theme_stylebox_override("panel", _rank_style(is_current, reached))

	var line := HBoxContainer.new()
	line.add_theme_constant_override("separation", UiTheme.SPACE_SM)
	panel.add_child(line)

	var badge := _label(
		"%02d" % (index + 1),
		UiTheme.FONT_SIZE_SM,
		UiTheme.POLICE if is_current else UiTheme.MUTED
	)
	badge.custom_minimum_size = Vector2(28.0, 0.0)
	badge.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	line.add_child(badge)

	var info := VBoxContainer.new()
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info.add_theme_constant_override("separation", 0)
	line.add_child(info)

	var title := _label(
		str(rank_data.get("title", "")),
		_row_title_size(),
		UiTheme.TEXT if reached else UiTheme.MUTED
	)
	title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	title.clip_text = true
	info.add_child(title)

	var meta_parts: Array[String] = ["%d XP" % int(rank_data.get("xp", 0))]
	var unlock_names: Array[String] = []
	var raw_unlocks: Variant = rank_data.get("unlocks", [])
	if raw_unlocks is Array:
		var unlocks: Array = raw_unlocks
		for unlock in unlocks:
			var service_name := str(unlock).strip_edges()
			if not service_name.is_empty():
				unlock_names.append(service_name.capitalize())
	if unlock_names.is_empty():
		meta_parts.append("No new unit types")
	else:
		meta_parts.append("Unlocks " + _join_text(unlock_names, ", "))
	var meta := _label(_join_text(meta_parts, "  ·  "), _row_meta_size(), UiTheme.MUTED)
	meta.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	info.add_child(meta)

	var status_text := "LOCKED"
	var status_color := UiTheme.MUTED
	if is_current:
		status_text = "CURRENT"
		status_color = UiTheme.POLICE
	elif reached:
		status_text = "REACHED"
		status_color = UiTheme.AMBULANCE
	var status := _label(status_text, UiTheme.FONT_SIZE_XS, status_color)
	status.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	line.add_child(status)

	return panel


func _make_row(kind: String, row: Dictionary) -> PanelContainer:
	var id := str(row.get("id", ""))
	var label := str(row.get("label", "")).strip_edges()
	var detail := str(row.get("detail", "")).strip_edges()
	var cost := int(row.get("cost", 0))
	var enabled := bool(row.get("enabled", true))
	var reason := str(row.get("reason", "")).strip_edges()

	var panel := PanelContainer.new()
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_theme_stylebox_override("panel", _row_style(enabled))

	var line := HBoxContainer.new()
	line.add_theme_constant_override("separation", UiTheme.SPACE_SM)
	panel.add_child(line)

	var accent := ColorRect.new()
	accent.color = _row_accent(kind, row)
	accent.custom_minimum_size = Vector2(3.0, 0.0)
	accent.mouse_filter = Control.MOUSE_FILTER_IGNORE
	line.add_child(accent)

	var info := VBoxContainer.new()
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info.add_theme_constant_override("separation", 0)
	line.add_child(info)

	var title := _label(
		label if not label.is_empty() else id,
		_row_title_size(),
		UiTheme.TEXT if enabled else UiTheme.MUTED
	)
	title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	title.clip_text = true
	info.add_child(title)

	if not detail.is_empty():
		var meta := _label(detail, _row_meta_size(), UiTheme.MUTED)
		meta.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		info.add_child(meta)

	if not enabled:
		var reason_text := reason if not reason.is_empty() else "Unavailable"
		var reason_label := _label(reason_text, _row_meta_size(), UiTheme.WARNING)
		reason_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		info.add_child(reason_label)

	var right := VBoxContainer.new()
	right.alignment = BoxContainer.ALIGNMENT_CENTER
	right.add_theme_constant_override("separation", 0)
	line.add_child(right)

	var money := int(_summary.get("money", 0))
	var cost_color := UiTheme.AMBULANCE if cost <= money else UiTheme.DANGER
	var cost_label := _label(Hud.format_money(cost), _row_meta_size(), cost_color)
	cost_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	right.add_child(cost_label)

	var action := Button.new()
	action.text = ACTION_UNLOCK if kind == KIND_REGION else ACTION_BUY
	action.disabled = not enabled
	action.focus_mode = Control.FOCUS_ALL
	action.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	action.custom_minimum_size = Vector2(_action_width(), _action_height())
	action.add_theme_font_size_override("font_size", UiTheme.FONT_SIZE_XS)
	if enabled:
		action.tooltip_text = "%s for %s" % [action.text.capitalize(), Hud.format_money(cost)]
	else:
		action.tooltip_text = reason if not reason.is_empty() else "Unavailable"
	UiTheme.style_primary_button(action)
	action.pressed.connect(_on_purchase_pressed.bind(kind, id))
	right.add_child(action)

	return panel


func _row_accent(kind: String, row: Dictionary) -> Color:
	var service := str(row.get("service", "")).strip_edges()
	if not service.is_empty():
		return UiTheme.service_color(service)
	match kind:
		KIND_STATION:
			return UiTheme.POLICE
		KIND_VEHICLE:
			return UiTheme.AMBULANCE
		KIND_REGION:
			return UiTheme.WARNING
		_:
			return UiTheme.MUTED


func _row_style(enabled: bool) -> StyleBoxFlat:
	var border := UiTheme.BORDER if enabled else UiTheme.with_alpha(UiTheme.BORDER, 0.6)
	return UiTheme.padded(
		UiTheme.box(UiTheme.PANEL_ALT, border, 1, 3), UiTheme.SPACE_MD, UiTheme.SPACE_SM
	)


func _rank_style(is_current: bool, reached: bool) -> StyleBoxFlat:
	if is_current:
		return UiTheme.padded(
			UiTheme.box(UiTheme.with_alpha(UiTheme.POLICE, 0.16), UiTheme.POLICE, 1, 4),
			UiTheme.SPACE_MD,
			UiTheme.SPACE_SM
		)
	var border := UiTheme.BORDER if reached else UiTheme.with_alpha(UiTheme.BORDER, 0.6)
	return UiTheme.padded(
		UiTheme.box(UiTheme.PANEL_ALT, border, 1, 4), UiTheme.SPACE_MD, UiTheme.SPACE_SM
	)


func _update_header() -> void:
	if _title_label == null:
		return
	_rank_label.text = _summary_rank_title()
	var money := int(_summary.get("money", 0))
	_money_label.text = Hud.format_money(money)
	_money_label.add_theme_color_override(
		"font_color", UiTheme.DANGER if money < 0 else UiTheme.AMBULANCE
	)
	var xp := _summary_xp()
	var next_xp := _summary_next_xp()
	_xp_bar.value = _xp_ratio() * 100.0
	if next_xp <= 0:
		_xp_label.text = "%d XP · MAX" % xp
	else:
		_xp_label.text = "%d / %d XP" % [xp, next_xp]


# --- Summary helpers --------------------------------------------------------


func _summary_xp() -> int:
	return maxi(0, int(_summary.get("xp", 0)))


func _summary_next_xp() -> int:
	var raw: Variant = _summary.get("next_rank_xp")
	if raw != null:
		return maxi(0, int(raw))
	var index := _current_rank_index()
	if index + 1 < Career.RANKS.size():
		return int(Career.RANKS[index + 1].get("xp", 0))
	return 0


func _summary_rank_title() -> String:
	var title := str(_summary.get("rank_title", "")).strip_edges()
	if not title.is_empty():
		return title
	if Career.RANKS.is_empty():
		return "Dispatcher"
	return str(Career.RANKS[_current_rank_index()].get("title", "Dispatcher"))


## Index into `Career.RANKS`: the summary title wins, otherwise the XP total.
func _current_rank_index() -> int:
	var title := str(_summary.get("rank_title", "")).strip_edges()
	if not title.is_empty():
		for index in Career.RANKS.size():
			if str(Career.RANKS[index].get("title", "")) == title:
				return index
	var xp := maxi(0, int(_summary.get("xp", 0)))
	var result := 0
	for index in Career.RANKS.size():
		if xp >= int(Career.RANKS[index].get("xp", 0)):
			result = index
		else:
			break
	return result


## Progress towards the next rank in `[0, 1]`, measured from the current
## rank's XP floor - matches `Career.rank_progress()` for the same values.
func _xp_ratio() -> float:
	var xp := float(_summary_xp())
	var next_xp := float(_summary_next_xp())
	if next_xp <= 0.0:
		return 1.0
	var index := _current_rank_index()
	var floor_xp := 0.0
	if index >= 0 and index < Career.RANKS.size():
		floor_xp = float(Career.RANKS[index].get("xp", 0))
	var span := next_xp - floor_xp
	if span <= 0.0:
		return clampf(xp / next_xp, 0.0, 1.0)
	return clampf((xp - floor_xp) / span, 0.0, 1.0)


# --- Signal handlers --------------------------------------------------------


## Only emits for a row that exists and is currently enabled.
func _on_purchase_pressed(kind: String, id: String) -> void:
	if id.is_empty():
		return
	var rows: Array = []
	var stored: Variant = _rows.get(kind)
	if stored is Array:
		rows = stored
	for row in rows:
		if not (row is Dictionary):
			continue
		var row_data: Dictionary = row
		if str(row_data.get("id", "")) != id:
			continue
		if bool(row_data.get("enabled", true)):
			purchase_requested.emit(kind, id)
		return


func _on_personnel_pressed() -> void:
	personnel_requested.emit()


func _on_close_pressed() -> void:
	close_requested.emit()


func _unhandled_input(event: InputEvent) -> void:
	if not is_visible_in_tree():
		return
	if event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		close_requested.emit()


# --- Layout -----------------------------------------------------------------


func _on_layout_mode_changed(mode: String) -> void:
	if _title_label == null:
		return
	var narrow := mode == "narrow"
	var margin := UiTheme.SPACE_MD if narrow else UiTheme.SPACE_LG
	if _outer_margin != null:
		_outer_margin.add_theme_constant_override("margin_left", margin)
		_outer_margin.add_theme_constant_override("margin_right", margin)
		_outer_margin.add_theme_constant_override("margin_top", margin)
		_outer_margin.add_theme_constant_override("margin_bottom", margin)
	_title_label.add_theme_font_size_override(
		"font_size", UiTheme.FONT_SIZE_LG if narrow else UiTheme.FONT_SIZE_XL
	)
	_rank_label.add_theme_font_size_override(
		"font_size", UiTheme.FONT_SIZE_SM if narrow else UiTheme.FONT_SIZE_MD
	)
	_xp_label.add_theme_font_size_override(
		"font_size", 9 if narrow else UiTheme.FONT_SIZE_XS
	)
	_money_label.add_theme_font_size_override(
		"font_size", UiTheme.FONT_SIZE_MD if narrow else UiTheme.FONT_SIZE_LG
	)
	_close_button.custom_minimum_size = Vector2(
		64.0 if narrow else 72.0, MIN_TOUCH_SIZE if narrow else 32.0
	)
	_close_button.add_theme_font_size_override(
		"font_size", UiTheme.FONT_SIZE_XS if narrow else UiTheme.FONT_SIZE_SM
	)
	_xp_bar.custom_minimum_size = Vector2(64.0 if narrow else 120.0, XP_BAR_HEIGHT)
	_rebuild_promotions()
	for kind in _rows_boxes:
		_rebuild_rows(str(kind))


func _action_height() -> float:
	return MIN_TOUCH_SIZE if is_narrow() else ROW_ACTION_HEIGHT


func _action_width() -> float:
	return 72.0 if is_narrow() else ROW_ACTION_WIDTH


func _row_title_size() -> int:
	return UiTheme.FONT_SIZE_SM if is_narrow() else UiTheme.FONT_SIZE_MD


func _row_meta_size() -> int:
	return 9 if is_narrow() else UiTheme.FONT_SIZE_XS


# --- Small builders ---------------------------------------------------------


func _section_header(text: String) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", UiTheme.SPACE_SM)
	row.add_child(_section_label(text))
	var line := ColorRect.new()
	line.color = UiTheme.BORDER
	line.custom_minimum_size = Vector2(0.0, 1.0)
	line.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	line.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(line)
	return row


func _rule() -> ColorRect:
	var line := ColorRect.new()
	line.color = UiTheme.BORDER
	line.custom_minimum_size = Vector2(0.0, 1.0)
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return line
