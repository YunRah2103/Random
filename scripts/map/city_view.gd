class_name CityView
extends Control
## Interactive city map widget.
##
## Owns a [MapCamera] (the view transform) and a [MapRenderer] (the world-space
## drawing) and keeps the renderer's culling rectangle in sync with the camera.
## Drop it into any Control scene, size it, then call [method load_city].

signal city_loaded(city: CityMapData)

const DEFAULT_CITY_PATH := "res://data/city/berlin-mitte.json"

var city: CityMapData = null
var renderer: MapRenderer = null
var camera: MapCamera = null


func _ready() -> void:
	_ensure_layers()
	_on_resized()


## Loads and displays a CityMapData JSON file. Returns false when the file is
## missing or malformed (the previous city stays visible in that case).
func load_city(path: String) -> bool:
	_ensure_layers()
	var loaded := CityMapData.load_from_file(path)
	if loaded == null:
		return false
	show_city(loaded)
	return true


## Displays an already parsed extract.
func show_city(city_data: CityMapData) -> void:
	_ensure_layers()
	if city_data == null:
		return
	city = city_data
	renderer.set_city(city)
	camera.setup(city.bounds, _map_size())
	# The fitted overview is an unreadable speck on a phone; start at a
	# working zoom so roads, labels and units are legible immediately.
	camera.focus_readable()
	_on_camera_changed()
	city_loaded.emit(city)


## Convenience pass-through for the renderer quality (0 low, 1 normal, 2 high).
func set_quality(level: int) -> void:
	_ensure_layers()
	renderer.set_quality(level)


func _ensure_layers() -> void:
	if camera != null:
		return
	clip_contents = true
	mouse_filter = Control.MOUSE_FILTER_STOP
	camera = MapCamera.new()
	camera.name = "MapCamera"
	renderer = MapRenderer.new()
	renderer.name = "MapRenderer"
	add_child(camera)
	camera.add_child(renderer)
	resized.connect(_on_resized)
	camera.view_changed.connect(_on_camera_changed)


func _on_resized() -> void:
	if camera != null:
		camera.set_viewport_size(_map_size())


func _on_camera_changed() -> void:
	if camera != null and renderer != null:
		renderer.set_view_rect(camera.visible_world_rect())


func _gui_input(event: InputEvent) -> void:
	if camera != null and camera.handle_input(event):
		accept_event()


func _map_size() -> Vector2:
	return size.max(Vector2(1.0, 1.0))
