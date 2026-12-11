class_name MobileLayout
extends RefCounted
## Pure responsive-layout policy for the SIGNAL 112 shell.
##
## The shell asks this class how the current viewport should be arranged
## instead of duplicating ad-hoc width checks. Everything here is static and
## side-effect free so it can be unit tested without a scene tree.

const DESKTOP_MIN_WIDTH := 1100.0
const TABLET_MIN_WIDTH := 720.0
## Phones are laid out around this logical width by the shell's content scale
## so 14-16 px text and 44-56 px touch targets stay physically readable.
const PHONE_LOGICAL_WIDTH := 480.0
## Landscape phones/tablets are laid out around this logical width instead.
const LANDSCAPE_LOGICAL_WIDTH := 720.0
## Design size from project.godot; used to derive the stretch scale.
const BASE_VIEWPORT := Vector2(1280.0, 720.0)
const TAB_MIN_HEIGHT := 56.0
const TOP_BAR_HEIGHT := 48.0
const DESKTOP_TOP_BAR_HEIGHT := 60.0
const TOUCH_TARGET := 44.0
const PHONE_TOUCH_TARGET := 56.0


## Classifies a viewport (in logical pixels) into one of four layout modes.
static func mode_for(viewport: Vector2, safe_insets: Rect2i = Rect2i()) -> String:
	var width := maxf(viewport.x - safe_insets.position.x - safe_insets.size.x, 0.0)
	var height := maxf(viewport.y - safe_insets.position.y - safe_insets.size.y, 0.0)
	if width <= 0.0 or height <= 0.0:
		return "desktop"
	var portrait := height > width
	if width < PHONE_LOGICAL_WIDTH + 80.0 or (not portrait and height < 500.0):
		return "phone_portrait" if portrait else "phone_landscape"
	if width < TABLET_MIN_WIDTH:
		return "tablet"
	if width < DESKTOP_MIN_WIDTH:
		return "tablet"
	return "desktop"


## Docking rules per mode: which shell regions exist and how large they are.
static func panel_dock(mode: String) -> Dictionary:
	var resolved := _valid_mode(mode)
	var phone := resolved.begins_with("phone")
	var portrait := resolved == "phone_portrait"
	return {
		"left": not phone,
		"right": not phone,
		"bottom_tabs": phone or resolved == "tablet",
		"top_bar_height": (TOP_BAR_HEIGHT if phone else DESKTOP_TOP_BAR_HEIGHT),
		"side_width": 320.0 if resolved == "desktop" else 280.0,
		"tray_height_ratio": 0.40 if portrait else (0.34 if phone else 0.36),
		"sheet": phone,
	}


## Minimum interactive size for the mode. Phones get a larger target.
static func touch_target(base: float, mode: String) -> float:
	var resolved := _valid_mode(mode)
	if resolved.begins_with("phone"):
		return maxf(base, PHONE_TOUCH_TARGET)
	if resolved == "tablet":
		return maxf(base, TOUCH_TARGET)
	return base


## Font scale applied on top of the theme's sizes.
static func font_scale(mode: String) -> float:
	match _valid_mode(mode):
		"phone_portrait", "phone_landscape":
			return 1.15
		"tablet":
			return 1.05
		_:
			return 1.0


## Usable rectangle after subtracting unsafe insets (notches, gesture bars).
static func safe_rect(viewport: Vector2, insets: Rect2i) -> Rect2:
	var width := maxf(viewport.x - insets.position.x - insets.size.x, 0.0)
	var height := maxf(viewport.y - insets.position.y - insets.size.y, 0.0)
	return Rect2(Vector2(insets.position), Vector2(width, height))


## Converts the platform's physical safe area into logical-pixel insets:
## `position` is the left/top inset and `size` is the right/bottom inset, the
## shape [method safe_rect] and [method mode_for] expect.
static func insets_from_safe_area(window_size: Vector2i, safe_area: Rect2i, logical_size: Vector2) -> Rect2i:
	if window_size.x <= 0 or window_size.y <= 0:
		return Rect2i()
	if safe_area.size.x <= 0 or safe_area.size.y <= 0:
		return Rect2i()
	var scale := Vector2(logical_size) / Vector2(window_size)
	var left := roundi(float(safe_area.position.x) * scale.x)
	var top := roundi(float(safe_area.position.y) * scale.y)
	var right := roundi(float(window_size.x - safe_area.position.x - safe_area.size.x) * scale.x)
	var bottom := roundi(float(window_size.y - safe_area.position.y - safe_area.size.y) * scale.y)
	return Rect2i(maxi(left, 0), maxi(top, 0), maxi(right, 0), maxi(bottom, 0))


## Phones and tablets stack panels in the tray instead of side columns.
static func should_stack_panels(mode: String) -> bool:
	var resolved := _valid_mode(mode)
	return resolved.begins_with("phone") or resolved == "tablet"


## Tabs available in the bottom tray, in thumb-priority order.
static func tray_tabs(mode: String) -> Array[String]:
	var resolved := _valid_mode(mode)
	if resolved.begins_with("phone"):
		return ["Calls", "Units", "Dispatch", "Tactical", "More"]
	if resolved == "tablet":
		return ["Calls", "Units", "Dispatch", "Tactical"]
	return []


## Whether the floating map controls should use the two-column phone grid.
static func touch_cluster_compact(mode: String) -> bool:
	return _valid_mode(mode).begins_with("phone")


## Screen-edge margins for the floating map controls so they never cover the
## tab tray: above it in portrait, left of it in landscape/tablet.
static func touch_cluster_margins(mode: String, tray_height: float, tray_width: float) -> Vector2:
	var resolved := _valid_mode(mode)
	if resolved == "phone_portrait":
		return Vector2(16.0, maxf(tray_height, 0.0) + 8.0)
	if resolved == "phone_landscape" or resolved == "tablet":
		return Vector2(maxf(tray_width, 0.0) + 8.0, 16.0)
	return Vector2(16.0, 16.0)


## Rectangle of the draggable bottom sheet inside the viewport.
static func sheet_rect(viewport: Vector2, ratio: float, mode: String = "phone_portrait") -> Rect2:
	var dock := panel_dock(mode)
	var clamped := clampf(ratio, 0.2, 0.7)
	var height := viewport.y * clamped
	var top := viewport.y - height
	var bar := float(dock["top_bar_height"])
	return Rect2(0.0, maxf(top, bar), viewport.x, maxf(height, 0.0))


## Content scale factor that keeps phone layouts at their logical width.
##
## The project stretches a 1280x720 design into the window, which shrinks text
## on small screens; this factor cancels that shrink so portrait phones get
## ~480 and landscape phones/tablets ~720 logical pixels. Desktop-sized
## windows keep 1.0.
static func content_scale_factor(window_size: Vector2) -> float:
	if window_size.x <= 0.0 or window_size.y <= 0.0:
		return 1.0
	if window_size.x >= DESKTOP_MIN_WIDTH and window_size.y >= 600.0:
		return 1.0
	var stretch := minf(window_size.x / BASE_VIEWPORT.x, window_size.y / BASE_VIEWPORT.y)
	if stretch <= 0.0:
		return 1.0
	var portrait := window_size.y > window_size.x
	var target_width := PHONE_LOGICAL_WIDTH if portrait else LANDSCAPE_LOGICAL_WIDTH
	var factor := window_size.x / (target_width * stretch)
	return clampf(factor, 1.0, 4.0)


static func _valid_mode(mode: String) -> String:
	match mode.strip_edges().to_lower():
		"phone_portrait", "phone_landscape", "tablet", "desktop":
			return mode.strip_edges().to_lower()
	return "desktop"
