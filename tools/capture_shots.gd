extends SceneTree
## Captures real rendered frames of the game shell at several window sizes.
##
## Usage (needs a display, e.g. under xvfb-run):
##   godot --path . -s tools/capture_shots.gd -- --out /tmp/shots [--autostart] [--states menu,start,call,dispatch,unit,tactical]
##
## Writes <out>/<state>_<w>x<h>.png. This is an evidence tool: it drives the
## real scene with real UI calls and saves what the GPU drew.

var _out_dir := "/tmp/opencode/shots"
var _autostart := false
var _states: PackedStringArray = PackedStringArray(["menu", "tutorial", "start", "call", "dispatch", "unit", "tactical"])
var _sizes: Array[Vector2i] = [Vector2i(480, 900), Vector2i(900, 480), Vector2i(1280, 720)]


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var index := 0
	while index < args.size():
		match str(args[index]):
			"--out":
				index += 1
				if index < args.size():
					_out_dir = str(args[index])
			"--autostart":
				_autostart = true
			"--states":
				index += 1
				if index < args.size():
					_states = PackedStringArray(str(args[index]).split(",", false))
			"--sizes":
				index += 1
				if index < args.size():
					_sizes = []
					for part in str(args[index]).split(",", false):
						var dims := part.split("x")
						if dims.size() == 2:
							_sizes.append(Vector2i(int(dims[0]), int(dims[1])))
		index += 1
	DirAccess.make_dir_recursive_absolute(_out_dir)
	_run.call_deferred()


func _run() -> void:
	var scene: PackedScene = load("res://scenes/main.tscn")
	for size in _sizes:
		DisplayServer.window_set_size(size)
		root.size = size
		var shell: Control = scene.instantiate()
		root.add_child(shell)
		await _settle(20)
		print("shell size ", shell.size, " layout ", shell._layout_mode, " scale ", get_root().content_scale_factor)
		await _capture_if("menu", "menu_%dx%d" % [size.x, size.y])
		if _states.has("tutorial"):
			# The tutorial is only auto-shown once; reset so evidence runs can
			# capture it again.
			TutorialPanel.reset_completed()
		if not _autostart:
			shell._on_start_requested("career", "normal")
			await _settle(20)
		else:
			shell._on_start_requested("career", "normal")
			await _settle(20)
		await _capture_if("tutorial", "tutorial_%dx%d" % [size.x, size.y])
		if shell._tutorial != null and shell._tutorial.is_active():
			shell._tutorial.skip()
			await _settle(4)
		# Speed up so the simulation progresses while we inspect panels.
		shell._simulation.clock.set_speed(4.0)
		await _capture_if("start", "start_%dx%d" % [size.x, size.y])
		# Force one call so every state has a live incident to inspect.
		shell._simulation._spawn_incident()
		await _settle(6)
		if shell._simulation.incidents.is_empty():
			shell.queue_free()
			await _settle(4)
			continue
		var incident: Incident = shell._simulation.incidents.values()[0]
		shell._on_incident_selected(incident.id)
		await _settle(10)
		await _capture_if("call", "call_%dx%d" % [size.x, size.y])
		# Answer the call dialogue so the dispatch view is reachable.
		var guard := 0
		while incident.dialogue != null and not incident.dialogue.is_finished() and guard < 8:
			shell._on_dialogue_choice(0)
			guard += 1
			await _settle(2)
		shell._on_incident_selected(incident.id)
		await _settle(6)
		await _capture_if("dispatch", "dispatch_%dx%d" % [size.x, size.y])
		var available: Array = shell._simulation.available_units_for(incident.id)
		if not available.is_empty():
			var unit_id := int(available[0])
			shell._on_unit_selected(unit_id)
			await _settle(8)
			await _capture_if("unit", "unit_%dx%d" % [size.x, size.y])
			var ids: Array[int] = [unit_id]
			shell._on_dispatch_requested(ids)
			# Fast-forward until the unit is on scene (or a bound is hit).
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
				await _capture_if("tactical", "tactical_%dx%d" % [size.x, size.y])
		if _states.has("shift"):
			shell._on_shift_completed({
				"day": 1, "resolved": 5, "failed": 1, "earnings": 8400.0,
				"reputation": 91.0, "xp": 420, "rank": "Dispatcher", "goals": [],
			})
			await _settle(10)
			await _save("shift_%dx%d" % [size.x, size.y])
		shell.queue_free()
		await _settle(6)
	quit(0)


func _capture_if(state: String, label: String) -> void:
	if _states.has(state):
		await _save(label)


func _settle(frames: int) -> void:
	for i in frames:
		await process_frame


func _save(label: String) -> void:
	await RenderingServer.frame_post_draw
	var image := root.get_texture().get_image()
	if image == null:
		push_error("No image for %s" % label)
		return
	var path := "%s/%s.png" % [_out_dir, label]
	image.save_png(path)
	print("saved ", path, " ", image.get_width(), "x", image.get_height())
