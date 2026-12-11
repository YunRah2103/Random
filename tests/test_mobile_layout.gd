extends RefCounted
## Tests for the pure mobile layout policy.


func test_mode_classification() -> String:
	if MobileLayout.mode_for(Vector2(1920, 1080)) != "desktop":
		return "1920x1080 should be desktop"
	if MobileLayout.mode_for(Vector2(1024, 768)) != "tablet":
		return "1024x768 should be tablet"
	if MobileLayout.mode_for(Vector2(844, 390)) != "phone_landscape":
		return "844x390 should be phone_landscape"
	if MobileLayout.mode_for(Vector2(390, 844)) != "phone_portrait":
		return "390x844 should be phone_portrait"
	if MobileLayout.mode_for(Vector2(480, 900)) != "phone_portrait":
		return "480x900 should be phone_portrait"
	return ""


func test_mode_with_safe_insets() -> String:
	var insets := Rect2i(0, 40, 0, 24)
	var mode := MobileLayout.mode_for(Vector2(480, 900), insets)
	if mode != "phone_portrait":
		return "480x900 with insets should stay phone_portrait, got " + mode
	var mode_wide := MobileLayout.mode_for(Vector2(1200, 800), insets)
	if mode_wide != "desktop":
		return "1200x800 with insets should stay desktop, got " + mode_wide
	return ""


func test_invalid_mode_defaults_to_desktop() -> String:
	if MobileLayout.mode_for(Vector2.ZERO) != "desktop":
		return "zero viewport should default to desktop"
	var dock := MobileLayout.panel_dock("nonsense")
	if not bool(dock["left"]) or bool(dock["sheet"]):
		return "unknown mode should use desktop docking"
	return ""


func test_dock_rules_per_mode() -> String:
	var desktop := MobileLayout.panel_dock("desktop")
	if not bool(desktop["left"]) or not bool(desktop["right"]) or bool(desktop["bottom_tabs"]):
		return "desktop should use both side columns and no bottom tabs"
	var phone := MobileLayout.panel_dock("phone_portrait")
	if bool(phone["left"]) or bool(phone["right"]) or not bool(phone["bottom_tabs"]):
		return "phone should use a bottom tray and no side columns"
	if not bool(phone["sheet"]):
		return "phone should use the draggable sheet"
	if float(phone["tray_height_ratio"]) <= 0.0 or float(phone["tray_height_ratio"]) >= 1.0:
		return "tray ratio out of range"
	if float(phone["top_bar_height"]) != MobileLayout.TOP_BAR_HEIGHT:
		return "phone top bar height mismatch"
	return ""


func test_touch_targets() -> String:
	if MobileLayout.touch_target(32.0, "phone_portrait") < 56.0:
		return "phone touch targets should be >= 56"
	if MobileLayout.touch_target(32.0, "tablet") < 44.0:
		return "tablet touch targets should be >= 44"
	if MobileLayout.touch_target(32.0, "desktop") != 32.0:
		return "desktop should keep the base size"
	if MobileLayout.touch_target(64.0, "phone_portrait") != 64.0:
		return "larger base sizes should be preserved"
	return ""


func test_font_scale_monotonic() -> String:
	var desktop := MobileLayout.font_scale("desktop")
	var tablet := MobileLayout.font_scale("tablet")
	var phone := MobileLayout.font_scale("phone_portrait")
	if desktop != 1.0:
		return "desktop font scale should be 1.0"
	if not (tablet >= desktop and phone >= tablet):
		return "font scale should grow as the screen shrinks"
	return ""


func test_safe_rect_math() -> String:
	var insets := Rect2i(10, 20, 30, 40)
	var rect := MobileLayout.safe_rect(Vector2(480, 900), insets)
	if rect.position != Vector2(10, 20):
		return "safe rect position wrong: %s" % rect.position
	if rect.size != Vector2(440, 840):
		return "safe rect size wrong: %s" % rect.size
	var empty := MobileLayout.safe_rect(Vector2(10, 10), Rect2i(0, 0, 50, 50))
	if empty.size != Vector2.ZERO:
		return "oversized insets should clamp to zero"
	return ""


func test_stack_and_tabs() -> String:
	if not MobileLayout.should_stack_panels("phone_portrait"):
		return "phone should stack panels"
	if MobileLayout.should_stack_panels("desktop"):
		return "desktop should not stack panels"
	var tabs := MobileLayout.tray_tabs("phone_portrait")
	if tabs.size() < 5:
		return "phone tray should expose every essential tab, got %d" % tabs.size()
	for required in ["Calls", "Units", "Dispatch", "Tactical", "More"]:
		if not tabs.has(required):
			return "phone tray missing tab " + required
	if not MobileLayout.tray_tabs("desktop").is_empty():
		return "desktop should have no tray tabs"
	return ""


func test_sheet_rect() -> String:
	var viewport := Vector2(480, 900)
	var rect := MobileLayout.sheet_rect(viewport, 0.4)
	if not is_equal_approx(rect.size.x, 480.0):
		return "sheet should span the viewport width"
	if not is_equal_approx(rect.size.y, 360.0):
		return "sheet height should be 40% of the viewport"
	if not is_equal_approx(rect.position.y, 540.0):
		return "sheet should be anchored to the bottom"
	var clamped := MobileLayout.sheet_rect(viewport, 5.0)
	if not is_equal_approx(clamped.size.y, 900.0 * 0.7):
		return "sheet ratio should clamp to 0.7"
	var tiny := MobileLayout.sheet_rect(viewport, -1.0)
	if not is_equal_approx(tiny.size.y, 900.0 * 0.2):
		return "sheet ratio should clamp to 0.2"
	return ""


func test_touch_cluster_policy() -> String:
	if not MobileLayout.touch_cluster_compact("phone_portrait"):
		return "phone portrait should use the compact touch grid"
	if not MobileLayout.touch_cluster_compact("phone_landscape"):
		return "phone landscape should use the compact touch grid"
	if MobileLayout.touch_cluster_compact("desktop"):
		return "desktop should not use the compact touch grid"
	var portrait := MobileLayout.touch_cluster_margins("phone_portrait", 360.0, 300.0)
	if not is_equal_approx(portrait.y, 368.0):
		return "portrait cluster should sit above the tray, got %f" % portrait.y
	if not is_equal_approx(portrait.x, 16.0):
		return "portrait cluster should keep a 16 px right margin"
	var landscape := MobileLayout.touch_cluster_margins("phone_landscape", 360.0, 320.0)
	if not is_equal_approx(landscape.x, 328.0):
		return "landscape cluster should sit left of the tray, got %f" % landscape.x
	if not is_equal_approx(landscape.y, 16.0):
		return "landscape cluster should keep a 16 px bottom margin"
	var desktop := MobileLayout.touch_cluster_margins("desktop", 360.0, 320.0)
	if desktop != Vector2(16.0, 16.0):
		return "desktop cluster should use plain margins"
	return ""


func test_content_scale_factor() -> String:
	if MobileLayout.content_scale_factor(Vector2(1280, 720)) != 1.0:
		return "desktop should keep scale 1"
	if MobileLayout.content_scale_factor(Vector2(480, 900)) <= 1.0:
		return "portrait phone should get a scale factor above 1"
	var phone := MobileLayout.content_scale_factor(Vector2(480, 900))
	if not is_equal_approx(phone, 1280.0 / 480.0):
		return "portrait phone factor should target 480 logical px, got %f" % phone
	if MobileLayout.content_scale_factor(Vector2.ZERO) != 1.0:
		return "zero window should default to scale 1"
	return ""
