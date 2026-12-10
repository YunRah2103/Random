class_name ToastFeed
extends Control
## Compact, self-expiring notification stack for gameplay events.
##
## Entries are pushed by the shell ("Incoming call", "Unit arrived",
## "Casualty transported") and fade out on their own. The widget is purely
## presentational: [method advance] is driven from the shell's _process.

const MAX_WIDTH := 320.0
const MIN_WIDTH := 180.0
const ENTRY_GAP := 4.0

var _entries: Array[Dictionary] = []
var _max_entries := 4
var _list: VBoxContainer


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_list = VBoxContainer.new()
	_list.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_list.add_theme_constant_override("separation", int(ENTRY_GAP))
	_list.set_anchors_preset(Control.PRESET_TOP_WIDE)
	_list.grow_horizontal = Control.GROW_DIRECTION_BOTH
	add_child(_list)


## Adds an entry. [param kind] is one of info/call/success/warning/danger.
func push(text: String, kind: String = "info", duration: float = 4.0) -> void:
	if text.strip_edges().is_empty():
		return
	_entries.insert(0, {
		"text": text,
		"kind": kind,
		"age": 0.0,
		"duration": maxf(duration, 0.5),
	})
	while _entries.size() > _max_entries:
		_entries.pop_back()
	_rebuild()


## Ages every entry and removes expired ones. Returns how many were removed.
func advance(delta_seconds: float) -> int:
	if _entries.is_empty():
		return 0
	var removed := 0
	var kept: Array[Dictionary] = []
	for entry in _entries:
		entry["age"] = float(entry["age"]) + maxf(delta_seconds, 0.0)
		if is_expired(entry):
			removed += 1
		else:
			kept.append(entry)
	if removed > 0:
		_entries = kept
		_rebuild()
	else:
		_apply_fade()
	return removed


func entries() -> Array[Dictionary]:
	var copy: Array[Dictionary] = []
	for entry in _entries:
		copy.append(entry.duplicate())
	return copy


func visible_entries() -> Array[Dictionary]:
	var visible: Array[Dictionary] = []
	for index in range(_entries.size() - 1, -1, -1):
		var entry: Dictionary = _entries[index]
		if not is_expired(entry):
			visible.append(entry.duplicate())
	return visible


func clear() -> void:
	_entries.clear()
	_rebuild()


func set_max_entries(count: int) -> void:
	_max_entries = maxi(count, 1)
	while _entries.size() > _max_entries:
		_entries.pop_back()
	_rebuild()


func entry_count() -> int:
	return _entries.size()


static func fade_alpha(age: float, duration: float) -> float:
	if duration <= 0.0:
		return 0.0
	var remaining := duration - age
	if remaining <= 0.0:
		return 0.0
	# Fully opaque until the final second, then fade out.
	return clampf(remaining / 1.0, 0.0, 1.0)


static func kind_color(kind: String) -> Color:
	match kind.strip_edges().to_lower():
		"call":
			return UiTheme.WARNING
		"success":
			return UiTheme.AMBULANCE
		"warning":
			return UiTheme.FIRE
		"danger":
			return UiTheme.DANGER
		_:
			return UiTheme.POLICE


static func is_expired(entry: Dictionary) -> bool:
	return float(entry.get("age", 0.0)) >= float(entry.get("duration", 0.0))


func _rebuild() -> void:
	if _list == null:
		return
	for child in _list.get_children():
		_list.remove_child(child)
		child.queue_free()
	for entry in _entries:
		_list.add_child(_make_entry(entry))
	_apply_fade()


func _make_entry(entry: Dictionary) -> Control:
	var color := kind_color(str(entry.get("kind", "info")))
	var frame := PanelContainer.new()
	frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	frame.custom_minimum_size = Vector2(MIN_WIDTH, 0.0)
	frame.add_theme_stylebox_override(
		"panel",
		UiTheme.padded(UiTheme.box(UiTheme.with_alpha(UiTheme.PANEL, 0.92), UiTheme.with_alpha(color, 0.6), 1, 4), 0, 0)
	)
	var line := HBoxContainer.new()
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	line.add_theme_constant_override("separation", 0)
	frame.add_child(line)
	var stripe := ColorRect.new()
	stripe.color = color
	stripe.custom_minimum_size = Vector2(4.0, 0.0)
	stripe.mouse_filter = Control.MOUSE_FILTER_IGNORE
	line.add_child(stripe)
	var label := Label.new()
	label.text = str(entry.get("text", ""))
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.custom_minimum_size = Vector2(MIN_WIDTH - 20.0, 0.0)
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.add_theme_font_size_override("font_size", 13)
	label.add_theme_color_override("font_color", UiTheme.TEXT)
	var margin := MarginContainer.new()
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	margin.add_theme_constant_override("margin_left", 8)
	margin.add_theme_constant_override("margin_right", 8)
	margin.add_theme_constant_override("margin_top", 5)
	margin.add_theme_constant_override("margin_bottom", 5)
	margin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	margin.add_child(label)
	line.add_child(margin)
	frame.set_meta("toast_kind", str(entry.get("kind", "info")))
	return frame


func _apply_fade() -> void:
	for index in range(mini(_entries.size(), _list.get_child_count())):
		var entry: Dictionary = _entries[index]
		var node := _list.get_child(index) as Control
		if node != null:
			node.modulate.a = fade_alpha(float(entry["age"]), float(entry["duration"]))
