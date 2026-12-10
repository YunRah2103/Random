class_name UiTheme
extends RefCounted
## SIGNAL 112 visual identity: palette, spacing tokens and the shared Theme.
##
## Every widget builds its own controls in code and pulls colours, font sizes
## and reusable style boxes from here so the whole UI stays consistent.

# Palette. Values are written as exact fractions of the documented hex codes.
const BACKGROUND := Color(11.0 / 255.0, 14.0 / 255.0, 20.0 / 255.0) # #0b0e14
const PANEL := Color(19.0 / 255.0, 24.0 / 255.0, 36.0 / 255.0) # #131824
const PANEL_ALT := Color(15.0 / 255.0, 20.0 / 255.0, 32.0 / 255.0) # #0f1420
const PANEL_HOVER := Color(26.0 / 255.0, 34.0 / 255.0, 51.0 / 255.0) # #1a2233
const BORDER := Color(38.0 / 255.0, 48.0 / 255.0, 66.0 / 255.0) # #263042
const BORDER_STRONG := Color(58.0 / 255.0, 74.0 / 255.0, 102.0 / 255.0) # #3a4a66
const TEXT := Color(230.0 / 255.0, 237.0 / 255.0, 247.0 / 255.0) # #e6edf7
const MUTED := Color(138.0 / 255.0, 151.0 / 255.0, 171.0 / 255.0) # #8a97ab
const POLICE := Color(77.0 / 255.0, 163.0 / 255.0, 255.0 / 255.0) # #4da3ff
const FIRE := Color(255.0 / 255.0, 107.0 / 255.0, 74.0 / 255.0) # #ff6b4a
const AMBULANCE := Color(61.0 / 255.0, 220.0 / 255.0, 151.0 / 255.0) # #3ddc97
const WARNING := Color(255.0 / 255.0, 200.0 / 255.0, 87.0 / 255.0) # #ffc857
const DANGER := Color(255.0 / 255.0, 77.0 / 255.0, 94.0 / 255.0) # #ff4d5e

const FONT_SIZE_XS := 11
const FONT_SIZE_SM := 13
const FONT_SIZE_MD := 15
const FONT_SIZE_LG := 20
const FONT_SIZE_XL := 24

const SPACE_XS := 2
const SPACE_SM := 4
const SPACE_MD := 8
const SPACE_LG := 12
const SPACE_XL := 16

const RADIUS := 4


## Builds the shared theme. Call once from the main scene and assign it to the
## root Control (`theme = UiTheme.create()`); every widget inherits it.
static func create() -> Theme:
	var theme := Theme.new()
	theme.default_font_size = FONT_SIZE_MD
	_configure_button(theme)
	_configure_panels(theme)
	_configure_label(theme)
	_configure_line_edit(theme)
	_configure_check_box(theme)
	_configure_tab_container(theme)
	_configure_progress_bar(theme)
	_configure_scroll_container(theme)
	_configure_extras(theme)
	return theme


## Creates a flat style box, optionally with a border and rounded corners.
static func box(background: Color, border: Color = Color.TRANSPARENT, border_width: int = 0, radius: int = RADIUS) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = background
	style.border_color = border
	style.set_border_width_all(border_width)
	style.set_corner_radius_all(radius)
	style.anti_aliasing = true
	return style


## Adds uniform content margins to a style box and returns it.
static func padded(style: StyleBoxFlat, horizontal: int, vertical: int) -> StyleBoxFlat:
	style.content_margin_left = float(horizontal)
	style.content_margin_right = float(horizontal)
	style.content_margin_top = float(vertical)
	style.content_margin_bottom = float(vertical)
	return style


static func with_alpha(color: Color, alpha: float) -> Color:
	return Color(color.r, color.g, color.b, clampf(alpha, 0.0, 1.0))


static func service_color(service: String) -> Color:
	match service.strip_edges().to_lower():
		"police":
			return POLICE
		"fire":
			return FIRE
		"ambulance", "medical", "medic", "ems":
			return AMBULANCE
		_:
			return MUTED


static func service_short_name(service: String) -> String:
	var cleaned := service.strip_edges()
	match cleaned.to_lower():
		"police":
			return "POL"
		"fire":
			return "FIRE"
		"ambulance", "medical", "medic", "ems":
			return "MED"
		_:
			if cleaned.is_empty():
				return "UNIT"
			return cleaned.substr(0, 3).to_upper()


## Normalises service lists coming from incident definitions (Array, PackedStringArray or "fire, police").
static func service_list(value: Variant) -> Array[String]:
	var services: Array[String] = []
	var type := typeof(value)
	if type == TYPE_ARRAY:
		var items: Array = value
		for item in items:
			var array_text := str(item).strip_edges()
			if not array_text.is_empty():
				services.append(array_text)
	elif type == TYPE_PACKED_STRING_ARRAY:
		var packed: PackedStringArray = value
		for item in packed:
			var packed_text := item.strip_edges()
			if not packed_text.is_empty():
				services.append(packed_text)
	elif type == TYPE_STRING:
		for part in str(value).split(",", false):
			var part_text := part.strip_edges()
			if not part_text.is_empty():
				services.append(part_text)
	return services


## Maps 1-5 numeric severities and textual severities onto the same scale.
static func severity_value(severity: Variant) -> int:
	var type := typeof(severity)
	if type == TYPE_INT:
		return clampi(int(severity), 1, 5)
	if type == TYPE_FLOAT:
		return clampi(roundi(float(severity)), 1, 5)
	var text := str(severity).strip_edges().to_lower()
	match text:
		"low", "minor":
			return 1
		"moderate", "medium":
			return 2
		"high", "serious":
			return 3
		"critical", "severe":
			return 4
		"catastrophic", "major", "emergency":
			return 5
	var numeric := text.to_int()
	if numeric <= 0:
		return 3
	return clampi(numeric, 1, 5)


static func severity_color(severity: Variant) -> Color:
	match severity_value(severity):
		1:
			return AMBULANCE
		2:
			return WARNING
		3:
			return FIRE
		_:
			return DANGER


static func state_color(state: String) -> Color:
	match state.strip_edges().to_lower():
		"idle":
			return AMBULANCE
		"en_route", "enroute":
			return POLICE
		"on_scene", "onscene":
			return WARNING
		"transporting":
			return FIRE
		"returning", "resting":
			return MUTED
		_:
			return MUTED


## Tag style for a service chip (police / fire / ambulance).
static func service_tag_style(service: String) -> StyleBoxFlat:
	var color := service_color(service)
	var tag := box(with_alpha(color, 0.16), with_alpha(color, 0.55), 1, 2)
	tag.content_margin_left = 5.0
	tag.content_margin_right = 5.0
	tag.content_margin_top = 1.0
	tag.content_margin_bottom = 1.0
	return tag


## Flat, dense list row used by the incident and unit panels.
static func style_list_row(button: Button) -> void:
	button.add_theme_stylebox_override("normal", padded(box(PANEL_ALT, BORDER, 1, 3), SPACE_SM, SPACE_SM))
	button.add_theme_stylebox_override("hover", padded(box(PANEL_HOVER, BORDER_STRONG, 1, 3), SPACE_SM, SPACE_SM))
	button.add_theme_stylebox_override("pressed", padded(box(with_alpha(POLICE, 0.14), POLICE, 1, 3), SPACE_SM, SPACE_SM))
	button.add_theme_stylebox_override("focus", padded(box(Color.TRANSPARENT, POLICE, 1, 3), SPACE_SM, SPACE_SM))
	button.add_theme_color_override("font_color", TEXT)
	button.add_theme_color_override("font_hover_color", TEXT)
	button.add_theme_color_override("font_pressed_color", TEXT)
	button.add_theme_color_override("font_focus_color", TEXT)


## Accent style for the primary action of a panel (for example Dispatch).
static func style_primary_button(button: Button) -> void:
	button.add_theme_stylebox_override("normal", padded(box(with_alpha(POLICE, 0.22), POLICE, 1), SPACE_LG, SPACE_SM))
	button.add_theme_stylebox_override("hover", padded(box(with_alpha(POLICE, 0.32), POLICE, 1), SPACE_LG, SPACE_SM))
	button.add_theme_stylebox_override("pressed", padded(box(with_alpha(POLICE, 0.42), TEXT, 1), SPACE_LG, SPACE_SM))
	button.add_theme_stylebox_override("disabled", padded(box(PANEL_ALT, BORDER, 1), SPACE_LG, SPACE_SM))
	button.add_theme_color_override("font_color", POLICE)
	button.add_theme_color_override("font_hover_color", TEXT)
	button.add_theme_color_override("font_pressed_color", TEXT)
	button.add_theme_color_override("font_disabled_color", MUTED)


static func _configure_button(theme: Theme) -> void:
	theme.set_stylebox("normal", "Button", padded(box(PANEL_HOVER, BORDER, 1), SPACE_MD, SPACE_SM))
	theme.set_stylebox("hover", "Button", padded(box(Color(30.0 / 255.0, 41.0 / 255.0, 61.0 / 255.0), BORDER_STRONG, 1), SPACE_MD, SPACE_SM))
	theme.set_stylebox("pressed", "Button", padded(box(with_alpha(POLICE, 0.22), POLICE, 1), SPACE_MD, SPACE_SM))
	theme.set_stylebox("disabled", "Button", padded(box(PANEL, BORDER, 1), SPACE_MD, SPACE_SM))
	theme.set_stylebox("focus", "Button", padded(box(Color.TRANSPARENT, POLICE, 2), SPACE_MD, SPACE_SM))
	theme.set_color("font_color", "Button", TEXT)
	theme.set_color("font_hover_color", "Button", TEXT)
	theme.set_color("font_pressed_color", "Button", TEXT)
	theme.set_color("font_disabled_color", "Button", MUTED)
	theme.set_color("font_focus_color", "Button", TEXT)
	theme.set_font_size("font_size", "Button", FONT_SIZE_MD)


static func _configure_panels(theme: Theme) -> void:
	theme.set_stylebox("panel", "Panel", box(PANEL, BORDER, 1))
	theme.set_stylebox("panel", "PanelContainer", padded(box(PANEL, BORDER, 1), SPACE_LG, SPACE_MD))


static func _configure_label(theme: Theme) -> void:
	theme.set_color("font_color", "Label", TEXT)
	theme.set_font_size("font_size", "Label", FONT_SIZE_MD)


static func _configure_line_edit(theme: Theme) -> void:
	theme.set_stylebox("normal", "LineEdit", padded(box(BACKGROUND, BORDER, 1), SPACE_MD, SPACE_SM))
	theme.set_stylebox("focus", "LineEdit", padded(box(BACKGROUND, POLICE, 1), SPACE_MD, SPACE_SM))
	theme.set_stylebox("read_only", "LineEdit", padded(box(PANEL_ALT, BORDER, 1), SPACE_MD, SPACE_SM))
	theme.set_color("font_color", "LineEdit", TEXT)
	theme.set_color("font_placeholder_color", "LineEdit", MUTED)
	theme.set_color("caret_color", "LineEdit", POLICE)
	theme.set_color("selection_color", "LineEdit", with_alpha(POLICE, 0.35))
	theme.set_font_size("font_size", "LineEdit", FONT_SIZE_MD)


static func _configure_check_box(theme: Theme) -> void:
	theme.set_stylebox("normal", "CheckBox", padded(box(Color.TRANSPARENT), SPACE_SM, SPACE_XS))
	theme.set_stylebox("hover", "CheckBox", padded(box(with_alpha(POLICE, 0.08)), SPACE_SM, SPACE_XS))
	theme.set_stylebox("pressed", "CheckBox", padded(box(with_alpha(POLICE, 0.14)), SPACE_SM, SPACE_XS))
	theme.set_stylebox("disabled", "CheckBox", padded(box(Color.TRANSPARENT), SPACE_SM, SPACE_XS))
	theme.set_stylebox("focus", "CheckBox", padded(box(Color.TRANSPARENT, POLICE, 1), SPACE_SM, SPACE_XS))
	theme.set_color("font_color", "CheckBox", TEXT)
	theme.set_color("font_hover_color", "CheckBox", TEXT)
	theme.set_color("font_pressed_color", "CheckBox", POLICE)
	theme.set_color("font_disabled_color", "CheckBox", MUTED)
	theme.set_color("font_focus_color", "CheckBox", TEXT)
	theme.set_font_size("font_size", "CheckBox", FONT_SIZE_SM)
	theme.set_constant("h_separation", "CheckBox", SPACE_SM)


static func _configure_tab_container(theme: Theme) -> void:
	theme.set_stylebox("panel", "TabContainer", box(PANEL, BORDER, 1))
	theme.set_stylebox("tabbar_background", "TabContainer", box(BACKGROUND))
	var selected := box(PANEL_ALT, POLICE, 0)
	selected.border_width_bottom = 2
	theme.set_stylebox("tab_selected", "TabContainer", padded(selected, SPACE_LG, SPACE_SM))
	theme.set_stylebox("tab_unselected", "TabContainer", padded(box(BACKGROUND, BORDER, 0), SPACE_LG, SPACE_SM))
	theme.set_stylebox("tab_hovered", "TabContainer", padded(box(PANEL_HOVER, BORDER, 0), SPACE_LG, SPACE_SM))
	theme.set_stylebox("tab_disabled", "TabContainer", padded(box(PANEL, BORDER, 0), SPACE_LG, SPACE_SM))
	theme.set_color("font_selected_color", "TabContainer", TEXT)
	theme.set_color("font_unselected_color", "TabContainer", MUTED)
	theme.set_color("font_hovered_color", "TabContainer", TEXT)
	theme.set_color("font_disabled_color", "TabContainer", MUTED)
	theme.set_font_size("font_size", "TabContainer", FONT_SIZE_SM)
	theme.set_constant("side_margin", "TabContainer", 0)


static func _configure_progress_bar(theme: Theme) -> void:
	theme.set_stylebox("background", "ProgressBar", box(BACKGROUND, BORDER, 1, 2))
	theme.set_stylebox("fill", "ProgressBar", box(POLICE, Color.TRANSPARENT, 0, 2))
	theme.set_color("font_color", "ProgressBar", TEXT)
	theme.set_font_size("font_size", "ProgressBar", FONT_SIZE_XS)


static func _configure_scroll_container(theme: Theme) -> void:
	theme.set_stylebox("panel", "ScrollContainer", box(Color.TRANSPARENT))
	_configure_scroll_bar(theme, "VScrollBar")
	_configure_scroll_bar(theme, "HScrollBar")


static func _configure_scroll_bar(theme: Theme, type: String) -> void:
	theme.set_stylebox("scroll", type, box(with_alpha(BORDER, 0.35), Color.TRANSPARENT, 0, 3))
	theme.set_stylebox("scroll_focus", type, box(with_alpha(BORDER, 0.55), Color.TRANSPARENT, 0, 3))
	theme.set_stylebox("grabber", type, box(BORDER_STRONG, Color.TRANSPARENT, 0, 3))
	theme.set_stylebox("grabber_highlight", type, box(MUTED, Color.TRANSPARENT, 0, 3))
	theme.set_stylebox("grabber_pressed", type, box(POLICE, Color.TRANSPARENT, 0, 3))


static func _configure_extras(theme: Theme) -> void:
	theme.set_stylebox("panel", "TooltipPanel", padded(box(PANEL_ALT, BORDER, 1), SPACE_MD, SPACE_SM))
	theme.set_color("font_color", "TooltipLabel", TEXT)
	theme.set_font_size("font_size", "TooltipLabel", FONT_SIZE_SM)
