extends SceneTree
## Temporary menu layout diagnostic.

func _initialize() -> void:
	_run.call_deferred()


func _settle(frames: int) -> void:
	for i in frames:
		await process_frame


func _dump(node: Node, depth: int) -> void:
	if depth > 4:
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
	for size in [Vector2i(1280, 720)]:
		DisplayServer.window_set_size(size)
		root.size = size
		var scene: PackedScene = load("res://scenes/main.tscn")
		var shell: Control = scene.instantiate()
		root.add_child(shell)
		await _settle(20)
		await RenderingServer.frame_post_draw
		var image := root.get_texture().get_image()
		if image != null:
			image.save_png("/tmp/opencode/diag_menu_%dx%d.png" % [size.x, size.y])
		if shell._city_view != null:
			shell._city_view.visible = false
		await _settle(4)
		await RenderingServer.frame_post_draw
		var image2 := root.get_texture().get_image()
		if image2 != null:
			image2.save_png("/tmp/opencode/diag_menu_nocity_%dx%d.png" % [size.x, size.y])
		print("=== window ", size, " shell ", shell.size, " layout ", shell._layout_mode)
		if shell._menu == null:
			print("NO MENU")
		else:
			print("menu rect ", shell._menu.get_global_rect(), " min ", shell._menu.get_combined_minimum_size())
			_dump(shell._menu, 0)
		shell.queue_free()
		await _settle(4)
	quit(0)
