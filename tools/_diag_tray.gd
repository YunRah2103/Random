extends SceneTree
## Temporary layout diagnostic: reproduces the portrait tactical state and
## prints the real control rects so overflow can be measured instead of guessed.

func _initialize() -> void:
	_run.call_deferred()


func _settle(frames: int) -> void:
	for i in frames:
		await process_frame


func _dump(node: Node, depth: int) -> void:
	if depth > 3:
		return
	for child in node.get_children():
		if child is Control:
			var c: Control = child
			print("%s%s visible=%s rect=%s min=%s" % [
				"  ".repeat(depth), c.get_class() + ":" + c.name,
				c.is_visible_in_tree(), c.get_global_rect(), c.get_combined_minimum_size()
			])
		_dump(child, depth + 1)


func _run() -> void:
	DisplayServer.window_set_size(Vector2i(480, 900))
	root.size = Vector2i(480, 900)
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
	shell._simulation.clock.set_speed(4.0)
	shell._simulation._spawn_incident()
	await _settle(6)
	if shell._simulation.incidents.is_empty():
		print("no incident")
		quit(1)
		return
	var incident: Incident = shell._simulation.incidents.values()[0]
	shell._on_incident_selected(incident.id)
	await _settle(10)
	var guard := 0
	while incident.dialogue != null and not incident.dialogue.is_finished() and guard < 8:
		shell._on_dialogue_choice(0)
		guard += 1
		await _settle(2)
	shell._on_incident_selected(incident.id)
	await _settle(6)
	var available: Array = shell._simulation.available_units_for(incident.id)
	if not available.is_empty():
		var unit_id := int(available[0])
		shell._on_unit_selected(unit_id)
		await _settle(8)
		var ids: Array[int] = [unit_id]
		shell._on_dispatch_requested(ids)
		for i in 400:
			shell._simulation.tick(2.0)
			if not shell._simulation.incidents.has(incident.id):
				break
			if shell._simulation.units.has(unit_id) and shell._simulation.units[unit_id].state == "on_scene":
				break
		await _settle(4)
		if shell._simulation.incidents.has(incident.id):
			shell._on_incident_selected(incident.id)
			await _settle(8)
	shell._narrow_tabs.current_tab = shell._tactical_panel.get_index()
	await _settle(6)
	await RenderingServer.frame_post_draw
	var image := root.get_texture().get_image()
	if image != null:
		image.save_png("/tmp/opencode/diag_tactical.png")
	print("=== shell size ", shell.size, " layout ", shell._layout_mode)
	print("=== tabs rect ", shell._narrow_tabs.get_global_rect())
	print("=== tabs size ", shell._narrow_tabs.size, " min ", shell._narrow_tabs.get_combined_minimum_size(), " current ", shell._narrow_tabs.current_tab)
	var bar: TabBar = shell._narrow_tabs.get_tab_bar()
	print("=== tabbar rect ", bar.get_global_rect(), " tabs ", bar.tab_count)
	for i in bar.tab_count:
		print("    tab ", i, " '", bar.get_tab_title(i), "' rect ", bar.get_tab_rect(i))
	print("=== tactical rect ", shell._tactical_panel.get_global_rect(), " min ", shell._tactical_panel.get_combined_minimum_size())
	_dump(shell._tactical_panel, 0)
	print("=== hud rect ", shell._hud.get_global_rect())
	quit(0)
