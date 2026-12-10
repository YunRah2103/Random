extends RefCounted
## Tests for the toast feed: pure helpers plus the live widget.


func test_fade_alpha() -> String:
	if not is_equal_approx(ToastFeed.fade_alpha(0.0, 4.0), 1.0):
		return "a fresh entry should be fully opaque"
	if not is_equal_approx(ToastFeed.fade_alpha(3.5, 4.0), 0.5):
		return "the last second should fade linearly"
	if ToastFeed.fade_alpha(4.0, 4.0) != 0.0:
		return "an expired entry should be transparent"
	if ToastFeed.fade_alpha(9.0, 4.0) != 0.0:
		return "alpha should clamp at zero"
	if ToastFeed.fade_alpha(1.0, 0.0) != 0.0:
		return "a zero duration should be transparent"
	return ""


func test_kind_colors() -> String:
	if ToastFeed.kind_color("call") != UiTheme.WARNING:
		return "call entries should use the warning colour"
	if ToastFeed.kind_color("success") != UiTheme.AMBULANCE:
		return "success entries should use the ambulance colour"
	if ToastFeed.kind_color("danger") != UiTheme.DANGER:
		return "danger entries should use the danger colour"
	if ToastFeed.kind_color("unknown-kind") != UiTheme.POLICE:
		return "unknown kinds should fall back to the info colour"
	return ""


func test_expiry_helper() -> String:
	if ToastFeed.is_expired({"age": 1.0, "duration": 4.0}):
		return "an entry inside its duration should not expire"
	if not ToastFeed.is_expired({"age": 4.0, "duration": 4.0}):
		return "an entry at its duration should expire"
	return ""


func test_widget_lifecycle() -> String:
	var feed := ToastFeed.new()
	var root: Window = (Engine.get_main_loop() as SceneTree).root
	root.add_child(feed)
	var result := ""
	feed.push("Incoming call", "call", 4.0)
	feed.push("Unit arrived", "success", 4.0)
	if feed.entry_count() != 2:
		result = "two pushes should produce two entries"
	elif feed.visible_entries().size() != 2:
		result = "both entries should be visible"
	elif str(feed.visible_entries()[0].get("text", "")) != "Incoming call":
		result = "visible entries should be oldest first"
	if result.is_empty():
		feed.set_max_entries(1)
		if feed.entry_count() != 1:
			result = "max entries should evict the oldest"
		elif str(feed.entries()[0].get("text", "")) != "Unit arrived":
			result = "the newest entry should survive eviction"
	if result.is_empty():
		var removed := feed.advance(4.5)
		if removed != 1 or feed.entry_count() != 0:
			result = "advance should expire entries after their duration"
	if result.is_empty():
		feed.push("Warning", "warning", 2.0)
		feed.advance(1.5)
		if feed.entries()[0].get("age", 0.0) != 1.5:
			result = "advance should age entries"
		feed.clear()
		if feed.entry_count() != 0:
			result = "clear should empty the feed"
	if result.is_empty():
		feed.push("", "info")
		if feed.entry_count() != 0:
			result = "empty text should be ignored"
	_despawn(feed)
	return result


func _despawn(feed: ToastFeed) -> void:
	var root: Window = (Engine.get_main_loop() as SceneTree).root
	root.remove_child(feed)
	feed.queue_free()
