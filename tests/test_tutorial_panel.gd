extends RefCounted
## Headless tests for the onboarding tutorial overlay.
##
## TutorialPanel is a Control, so widget tests add it to the running SceneTree
## root (the runner itself is a SceneTree) so `_ready` builds the UI, then free
## it before returning. Persistence tests write to user://tutorial.cfg and
## always delete it again.

const SAVE_PATH := "user://tutorial.cfg"


func test_default_steps_content() -> String:
	if TutorialPanel.DEFAULT_STEPS.size() < 8:
		return "the tutorial should ship at least 8 default steps, got %d" % TutorialPanel.DEFAULT_STEPS.size()
	var titles: Array[String] = []
	var corpus := ""
	for index in TutorialPanel.DEFAULT_STEPS.size():
		var step: Dictionary = TutorialPanel.DEFAULT_STEPS[index]
		var title := str(step.get("title", "")).strip_edges()
		var text := str(step.get("text", "")).strip_edges()
		var hint := str(step.get("hint", "")).strip_edges()
		if title.is_empty():
			return "step %d has no title" % index
		if titles.has(title):
			return "duplicate step title '%s'" % title
		titles.append(title)
		if text.is_empty():
			return "step '%s' has no body text" % title
		if hint.is_empty():
			return "step '%s' has no hint" % title
		corpus += " " + title.to_lower() + " " + text.to_lower()
	var topics: Array[String] = [
		"welcome", "map", "call", "dispatch", "tactical", "headquarters", "patrol", "sav"
	]
	for topic in topics:
		if not corpus.contains(topic):
			return "the default steps never mention '%s'" % topic
	return ""


func test_start_before_ready() -> String:
	var panel := TutorialPanel.new()
	panel.start()
	var root: Window = (Engine.get_main_loop() as SceneTree).root
	root.add_child(panel)
	var result := ""
	if not panel.visible:
		result = "the tutorial should be visible after start()"
	elif not panel.is_active():
		result = "start() should activate the tutorial"
	elif panel._counter_label.text != "1 / %d" % TutorialPanel.DEFAULT_STEPS.size():
		result = "the counter reads '%s' after start" % panel._counter_label.text
	elif panel._title_label.text != str(TutorialPanel.DEFAULT_STEPS[0].get("title", "")):
		result = "the first step title was not rendered"
	elif panel._body_label.text != str(TutorialPanel.DEFAULT_STEPS[0].get("text", "")):
		result = "the first step body was not rendered"
	_despawn(panel)
	return result


func test_next_step_advances_and_emits() -> String:
	var panel := _spawn()
	var events: Array[Dictionary] = []
	panel.step_changed.connect(func(index: int, step: Dictionary) -> void:
		events.append({"index": index, "title": str(step.get("title", ""))})
	)
	panel.start()
	var result := ""
	if events.size() != 1 or int(events[0].get("index", -1)) != 0:
		result = "start() should emit step_changed for the first step"
	panel.next_step()
	var expected_title := str(TutorialPanel.DEFAULT_STEPS[1].get("title", ""))
	if result.is_empty() and panel.current_index() != 1:
		result = "next_step() should advance the index to 1"
	elif result.is_empty() and events.size() != 2:
		result = "next_step() should emit step_changed, got %d events" % events.size()
	elif result.is_empty() and int(events[1].get("index", -1)) != 1:
		result = "the emitted index should be 1"
	elif result.is_empty() and str(events[1].get("title", "")) != expected_title:
		result = "the emitted step should be the second default step"
	elif result.is_empty() and str(panel.current_step().get("title", "")) != expected_title:
		result = "current_step() should return the second default step"
	elif result.is_empty() and panel._counter_label.text != "2 / %d" % TutorialPanel.DEFAULT_STEPS.size():
		result = "the counter should update, got '%s'" % panel._counter_label.text
	_despawn(panel)
	return result


func test_finish_and_skip() -> String:
	_remove_save()
	var panel := _spawn()
	var finished := [0]
	panel.finished.connect(func() -> void: finished[0] += 1)
	var steps: Array[Dictionary] = [
		{"title": "One", "text": "First", "hint": "h1"},
		{"title": "Two", "text": "Second", "hint": "h2"}
	]
	panel.start(steps)
	panel.next_step()
	var result := ""
	if panel._next_button.text != "FINISH":
		result = "the last step's button should read FINISH, got '%s'" % panel._next_button.text
	panel.next_step()
	if result.is_empty() and finished[0] != 1:
		result = "finishing the last step should emit finished once"
	elif result.is_empty() and panel.is_active():
		result = "the tutorial should be inactive after finishing"
	elif result.is_empty() and panel.visible:
		result = "the tutorial should hide after finishing"
	elif result.is_empty() and not TutorialPanel.load_completed():
		result = "finishing should persist the completed flag"
	_remove_save()

	var skip_panel := _spawn()
	var skip_finished := [0]
	skip_panel.finished.connect(func() -> void: skip_finished[0] += 1)
	skip_panel.start()
	skip_panel.skip()
	if result.is_empty() and skip_finished[0] != 1:
		result = "skip() should emit finished once"
	elif result.is_empty() and skip_panel.is_active():
		result = "skip() should deactivate the tutorial"
	elif result.is_empty() and skip_panel.visible:
		result = "skip() should hide the tutorial"
	elif result.is_empty() and not TutorialPanel.load_completed():
		result = "skip() should persist the completed flag"
	skip_panel.skip()
	if result.is_empty() and skip_finished[0] != 1:
		result = "skipping twice must not emit finished again"
	_remove_save()
	_despawn(panel)
	_despawn(skip_panel)
	return result


func test_progress_reaches_one() -> String:
	_remove_save()
	var panel := _spawn()
	var result := ""
	if not is_zero_approx(panel.progress()):
		result = "progress should be 0.0 before start, got %f" % panel.progress()
	panel.start()
	for _i in TutorialPanel.DEFAULT_STEPS.size() - 1:
		panel.next_step()
	if result.is_empty() and not is_equal_approx(panel.progress(), 1.0):
		result = "progress should reach 1.0 on the last step, got %f" % panel.progress()
	if result.is_empty() and panel._progress_bar.value < 0.999:
		result = "the progress bar should follow progress()"
	panel.next_step()
	if result.is_empty() and panel.is_active():
		result = "advancing past the last step should finish the tutorial"
	if result.is_empty() and not is_equal_approx(panel.progress(), 1.0):
		result = "progress should stay at 1.0 after finishing"
	_remove_save()
	_despawn(panel)
	return result


## The tutorial must teach by doing: core-loop steps wait for a real action.
func test_core_loop_steps_are_action_gated() -> String:
	var gated := 0
	var actions: Array[String] = []
	for step in TutorialPanel.DEFAULT_STEPS:
		var action := str(step.get("action", "")).strip_edges()
		if not action.is_empty():
			gated += 1
			actions.append(action)
	if gated < 3:
		return "expected at least 3 action-gated default steps, got %d" % gated
	for required in ["start_shift", "select_call", "dispatch_unit", "tactical_action"]:
		if not actions.has(required):
			return "missing action-gated step for '%s'" % required
	return ""


func test_action_step_waits_for_action() -> String:
	_remove_save()
	var panel := _spawn()
	var steps: Array[Dictionary] = [
		{"title": "Do it", "text": "Dispatch", "hint": "dispatch a unit", "action": "dispatch_unit"},
		{"title": "Done", "text": "Next", "hint": "next"},
	]
	panel.start(steps)
	var result := ""
	if not panel._next_button.disabled:
		result = "NEXT should be disabled while an action is pending"
	if result.is_empty() and panel._next_button.text != "DO THE ACTION":
		result = "NEXT should explain the pending action, got '%s'" % panel._next_button.text
	panel.notify_action("select_call")
	if result.is_empty() and panel.current_index() != 0:
		result = "an unrelated action must not advance the tutorial"
	panel.notify_action("dispatch_unit")
	if result.is_empty() and panel.current_index() != 1:
		result = "the matching action should advance the tutorial"
	if result.is_empty() and panel._next_button.disabled:
		result = "NEXT should re-enable on a non-action step"
	_despawn(panel)
	_remove_save()
	return result


func test_persistence_round_trip() -> String:
	_remove_save()
	var result := ""
	if TutorialPanel.load_completed():
		result = "a missing tutorial.cfg should not count as completed"
	TutorialPanel.save_completed()
	if result.is_empty() and not TutorialPanel.load_completed():
		result = "save_completed() should be readable back by load_completed()"
	TutorialPanel.reset_completed()
	if result.is_empty() and TutorialPanel.load_completed():
		result = "reset_completed() should clear the flag"
	if result.is_empty() and FileAccess.file_exists(SAVE_PATH):
		result = "reset_completed() should remove the file"
	_remove_save()
	return result


func test_corrupt_file_handling() -> String:
	_remove_save()
	var result := ""
	var file := FileAccess.open(SAVE_PATH, FileAccess.WRITE)
	if file == null:
		return "could not write to %s" % SAVE_PATH
	file.store_string("this is not a config file [[[")
	file.close()
	if TutorialPanel.load_completed():
		result = "a corrupt tutorial.cfg should not count as completed"
	var config := ConfigFile.new()
	config.set_value("tutorial", "completed", "yes")
	config.save(SAVE_PATH)
	if result.is_empty() and TutorialPanel.load_completed():
		result = "a non-boolean completed value should not count as completed"
	config = ConfigFile.new()
	config.set_value("other", "completed", true)
	config.save(SAVE_PATH)
	if result.is_empty() and TutorialPanel.load_completed():
		result = "a completed flag in the wrong section should not count"
	_remove_save()
	return result


func test_money_and_context() -> String:
	var panel := _spawn()
	panel.start()
	var result := ""
	if panel._meta_label.visible:
		result = "the meta line should be hidden until money or context is set"
	panel.set_money(1234)
	if result.is_empty() and not panel._meta_label.text.contains("$1,234"):
		result = "set_money should render '$1,234', got '%s'" % panel._meta_label.text
	panel.set_context("Mitte")
	if result.is_empty() and not panel._meta_label.text.contains("Mitte"):
		result = "set_context should appear in the meta line"
	if result.is_empty() and not panel._meta_label.text.contains("$1,234"):
		result = "the meta line should keep the money after setting context"
	_despawn(panel)
	return result


func test_custom_steps() -> String:
	_remove_save()
	var panel := _spawn()
	var steps: Array[Dictionary] = [
		{"title": "", "text": "", "hint": ""}
	]
	panel.start(steps)
	var result := ""
	if str(panel.current_step().get("title", "")) != "Step 1":
		result = "an untitled step should get a fallback title"
	elif panel._next_button.text != "FINISH":
		result = "a single-step tutorial should offer FINISH"
	elif not is_equal_approx(panel.progress(), 1.0):
		result = "a single-step tutorial is at full progress"
	panel.skip()
	_remove_save()
	_despawn(panel)
	return result


func test_layout_modes() -> String:
	var panel := _spawn()
	var result := ""
	if panel.layout_mode_for_width(1280.0) != "wide":
		result = "1280 px should be wide"
	elif panel.layout_mode_for_width(900.0) != "medium":
		result = "900 px should be medium"
	elif panel.layout_mode_for_width(480.0) != "narrow":
		result = "480 px should be narrow"
	panel.start()
	panel.size = Vector2(480.0, 720.0)
	panel._on_resized()
	if result.is_empty() and panel.current_layout_mode() != "narrow":
		result = "resizing to 480 px should switch the tutorial to narrow"
	if result.is_empty() and panel._skip_button.custom_minimum_size.y < UiPanel.MIN_TOUCH_SIZE:
		result = "the narrow Skip button should keep a 44 px touch target"
	if result.is_empty() and panel._next_button.custom_minimum_size.y < UiPanel.MIN_TOUCH_SIZE:
		result = "the narrow Next button should keep a 44 px touch target"
	if result.is_empty() and panel._card.custom_minimum_size.x > TutorialPanel.CARD_WIDTH_NARROW_MAX:
		result = "the narrow card should shrink to fit the viewport"
	if result.is_empty() and panel._counter_label.text != "1 / %d" % TutorialPanel.DEFAULT_STEPS.size():
		result = "resizing should keep the current step rendered"
	_remove_save()
	_despawn(panel)
	return result


## The shell follows this mapping to bring the right tray tab forward while a
## guided step waits for an action.
func test_action_focus_contract() -> String:
	if TutorialPanel.focus_for_action("select_call") != "calls":
		return "select_call should focus the Calls tab"
	if TutorialPanel.focus_for_action("dispatch_unit") != "dispatch":
		return "dispatch_unit should focus the Dispatch tab"
	if TutorialPanel.focus_for_action("tactical_action") != "tactical":
		return "tactical_action should focus the Tactical tab"
	if not TutorialPanel.focus_for_action("").is_empty():
		return "an informational step should not force a tab"
	_remove_save()
	var panel := _spawn()
	var steps: Array[Dictionary] = [
		{"title": "Do it", "text": "Dispatch", "hint": "tick a unit", "action": "dispatch_unit"},
		{"title": "Done", "text": "Next", "hint": "next"},
	]
	panel.start(steps)
	var result := ""
	if panel.current_focus() != "dispatch":
		result = "current_focus() should report the pending action's tab"
	panel.notify_action("dispatch_unit")
	if result.is_empty() and not panel.current_focus().is_empty():
		result = "current_focus() should clear on a non-action step"
	_despawn(panel)
	_remove_save()
	return result


## A call can close before the player finishes its gated step. The tutorial must
## not stay stuck on an action that no longer exists, but selecting another call
## is still possible, so a select_call step must not be skipped.
func test_call_closed_advances_call_bound_steps() -> String:
	_remove_save()
	var panel := _spawn()
	var steps: Array[Dictionary] = [
		{"title": "Dispatch", "text": "Send a team", "hint": "dispatch", "action": "dispatch_unit"},
		{"title": "Act", "text": "Work the scene", "hint": "tactical", "action": "tactical_action"},
		{"title": "Select", "text": "Pick a call", "hint": "calls", "action": "select_call"},
		{"title": "Done", "text": "Next", "hint": "next"},
	]
	panel.start(steps)
	var result := ""
	panel.notify_call_closed()
	if panel.current_index() != 1:
		result = "a closed call should advance the dispatch step, index %d" % panel.current_index()
	panel.notify_call_closed()
	if result.is_empty() and panel.current_index() != 2:
		result = "a closed call should advance the tactical step, index %d" % panel.current_index()
	panel.notify_call_closed()
	if result.is_empty() and panel.current_index() != 2:
		result = "a closed call must not skip the select-call step"
	# An informational step is not advanced by a closing call either.
	panel.notify_action("select_call")
	panel.notify_call_closed()
	if result.is_empty() and panel.current_index() != 3:
		result = "a closed call should not advance a non-call step"
	_despawn(panel)
	_remove_save()
	return result


# --- Helpers ----------------------------------------------------------------


func _spawn() -> TutorialPanel:
	var panel := TutorialPanel.new()
	var root: Window = (Engine.get_main_loop() as SceneTree).root
	root.add_child(panel)
	return panel


func _despawn(panel: TutorialPanel) -> void:
	if panel.get_parent() != null:
		panel.get_parent().remove_child(panel)
	panel.free()


func _remove_save() -> void:
	if FileAccess.file_exists(SAVE_PATH):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(SAVE_PATH))
