extends SceneTree
## Temporary diagnostic: More tab click mapping in landscape.

func _initialize() -> void:
	_run.call_deferred()


func _settle(frames: int) -> void:
	for i in frames:
		await process_frame


func _click_at(pos: Vector2) -> void:
	var press := InputEventMouseButton.new()
	press.button_index = MOUSE_BUTTON_LEFT
	press.pressed = true
	press.position = pos
	press.global_position = pos
	Input.parse_input_event(press)
	await process_frame
	var release := InputEventMouseButton.new()
	release.button_index = MOUSE_BUTTON_LEFT
	release.pressed = false
	release.position = pos
	release.global_position = pos
	Input.parse_input_event(release)
	await _settle(3)


func _run() -> void:
	DisplayServer.window_set_size(Vector2i(900, 480))
	root.size = Vector2i(900, 480)
	var scene: PackedScene = load("res://scenes/main.tscn")
	var shell: Control = scene.instantiate()
	root.add_child(shell)
	await _settle(20)
	TutorialPanel.reset_completed()
	shell._on_start_requested("career", "normal")
	await _settle(10)
	if shell._tutorial != null and shell._tutorial.is_active():
		shell._tutorial.skip()
		await _settle(4)
	shell._drawer_open = true
	shell._apply_layout()
	await _settle(6)
	shell._narrow_tabs.current_tab = shell._more_panel().get_index()
	await _settle(6)
	var replay: Button = null
	for child in shell._more_tab.get_children():
		if child is Button and (child as Button).text == "TUTORIAL":
			replay = child
	replay.pressed.connect(func() -> void: print("  replay pressed signal fired"))
	print("=== shell size ", shell.size, " root visible ", root.get_visible_rect(), " window ", DisplayServer.window_get_size())
	print("=== screen transform ", replay.get_screen_transform(), " global transform with canvas ", replay.get_global_transform_with_canvas())
	print("=== replay rect ", replay.get_global_rect(), " screen pos ", replay.get_screen_position())
	var by_ratio := replay.get_global_rect().get_center() * (Vector2(DisplayServer.window_get_size()) / shell.size)
	var by_transform: Vector2 = replay.get_screen_transform() * (replay.size * 0.5)
	print("=== click positions ratio ", by_ratio, " transform ", by_transform)
	print("--- click audio three times first")
	var audio: Button = shell._audio_button
	for i in 3:
		await _click_at(audio.get_global_rect().get_center() * (Vector2(DisplayServer.window_get_size()) / shell.size))
	print("audio level after ", shell._audio_level_index, " tutorial active ", shell._tutorial.is_active())
	print("--- now replay with ratio mapping")
	await _click_at(by_ratio)
	print("=== after ratio active ", shell._tutorial.is_active())
	quit(0)
