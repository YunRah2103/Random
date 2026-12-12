extends SceneTree
## Captures real rendered map frames at several zoom levels and window sizes.
##
## Usage (needs a display, e.g. under xvfb-run):
##   godot --path . -s tools/capture_map_shots.gd -- \
##       --out /tmp/opencode/map [--sizes 480x900,900x480,1280x720] \
##       [--zooms 0.22,0.35,0.55,0.85] [--city berlin-mitte] [--with-ui]
##
## The tool boots the real main scene, starts a shift, forces a couple of calls
## and dispatches a unit so routes and markers are on screen, then drives the
## real MapCamera through the requested zoom levels. It writes
## <out>/map_<zoom>_<w>x<h>.png. This is an evidence tool: nothing is
## hand-edited, the PNGs are what the renderer drew.

var _out_dir := "/tmp/opencode/map-shots"
var _sizes: Array[Vector2i] = [Vector2i(480, 900), Vector2i(900, 480), Vector2i(1280, 720)]
var _zooms: Array[float] = [0.22, 0.35, 0.55, 0.85]
var _city := "berlin-mitte"
var _with_ui := false


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var index := 0
	while index < args.size():
		match str(args[index]):
			"--out":
				index += 1
				if index < args.size():
					_out_dir = str(args[index])
			"--sizes":
				index += 1
				if index < args.size():
					_sizes = _parse_sizes(str(args[index]))
			"--zooms":
				index += 1
				if index < args.size():
					_zooms = _parse_floats(str(args[index]))
			"--city":
				index += 1
				if index < args.size():
					_city = str(args[index])
			"--with-ui":
				_with_ui = true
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
		await _settle(16)
		var start_directly := false
		if shell._city == null or shell._city.id != _city:
			if not shell._city_view.load_city("res://data/city/%s.json" % _city):
				push_error("could not load city %s" % _city)
				shell.queue_free()
				await _settle(4)
				continue
			start_directly = true
			await _settle(8)
		if start_directly:
			if shell._menu != null:
				shell._menu.queue_free()
				shell._menu = null
			shell._start_shift("career", "normal")
		else:
			shell._on_start_requested("career", "normal")
		await _settle(14)
		if shell._tutorial != null and shell._tutorial.is_active():
			shell._tutorial.skip()
			await _settle(4)
		shell._simulation.clock.set_speed(4.0)
		# Two calls and a dispatched unit give the map markers and a route.
		shell._simulation._spawn_incident()
		shell._simulation._spawn_incident()
		await _settle(6)
		var dispatched_unit_id := -1
		if not shell._simulation.incidents.is_empty():
			var incident: Incident = shell._simulation.incidents.values()[0]
			shell._on_incident_selected(incident.id)
			await _settle(4)
			# Answer the intake so the address and nature are known before a
			# unit is dispatched; otherwise the capture can miss the route.
			shell._answer_selected_call()
			await _settle(2)
			var guard := 0
			while incident.dialogue != null and not incident.dialogue.is_finished() and guard < 8:
				shell._on_dialogue_choice(0)
				guard += 1
				await _settle(2)
			shell._on_incident_selected(incident.id)
			await _settle(4)
			var available: Array = shell._simulation.available_units_for(incident.id)
			if not available.is_empty():
				var unit_id := int(available[0])
				dispatched_unit_id = unit_id
				shell._on_unit_selected(unit_id)
				var ids: Array[int] = [unit_id]
				shell._on_dispatch_requested(ids)
				# A short run keeps the unit en route so the animated route line
				# is part of the captured frame.
				for step in 8:
					shell._simulation.tick(1.0)
		await _settle(4)
		if not _with_ui:
			shell._wide_layer.visible = false
			shell._hud.visible = false
			shell._touch_controls.visible = false
			if shell._narrow_tabs != null:
				shell._narrow_tabs.visible = false
			shell._toasts.visible = false
		var camera: MapCamera = shell._city_view.camera
		# Evidence shots show the full-detail path used on GPUs; software
		# rasterisers normally auto-select quality 1.
		shell._city_view.set_quality(2)
		for zoom in _zooms:
			camera.centre_on(shell._city.bounds.get_center())
			var factor := zoom / maxf(camera.zoom_level(), 0.0001)
			camera.zoom_at(Vector2(size) * 0.5, factor)
			await _settle(6)
			await _save("map_%.2f_%dx%d" % [zoom, size.x, size.y])
		# One close-up centred on the responding unit so the vehicle art and
		# route line are inspectable in the evidence set.
		if dispatched_unit_id >= 0 and shell._simulation.units.has(dispatched_unit_id):
			var unit: Unit = shell._simulation.units[dispatched_unit_id]
			camera.centre_on(unit.position)
			var close := 0.85 / maxf(camera.zoom_level(), 0.0001)
			camera.zoom_at(Vector2(size) * 0.5, close)
			await _settle(6)
			await _save("unit_close_%dx%d" % [size.x, size.y])
		if _with_ui:
			await _save("game_%dx%d" % [size.x, size.y])
		shell.queue_free()
		await _settle(6)
	quit(0)


func _parse_sizes(text: String) -> Array[Vector2i]:
	var sizes: Array[Vector2i] = []
	for part in text.split(",", false):
		var dims := part.split("x")
		if dims.size() == 2:
			sizes.append(Vector2i(int(dims[0]), int(dims[1])))
	return sizes


func _parse_floats(text: String) -> Array[float]:
	var values: Array[float] = []
	for part in text.split(",", false):
		values.append(float(part))
	return values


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
