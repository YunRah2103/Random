class_name CityMapData
extends RefCounted
## Parsed city extract (bundled OSM-derived JSON).
## Roads are polylines, buildings are closed polygons, districts are labelled
## areas. Optional cartography layers (water/parks as filled areas, rivers as
## wide polylines) are parsed when the extract carries them and stay empty for
## older extracts, so the format is backward compatible.

var id: String = ""
var display_name: String = ""
var bounds: Rect2 = Rect2(0.0, 0.0, 1000.0, 1000.0)
var roads: Array[Dictionary] = []
var buildings: Array[PackedVector2Array] = []
var districts: Array[Dictionary] = []
## Filled map areas: {kind: String ("water", "park", "garden", "grass",
## "forest", "meadow"...), name: String, points: PackedVector2Array}.
var areas: Array[Dictionary] = []
## Waterway centrelines widened at draw time: {name: String, width: float,
## points: PackedVector2Array}.
var rivers: Array[Dictionary] = []


static func from_dict(data: Dictionary) -> CityMapData:
	var city := CityMapData.new()
	city.id = str(data.get("id", ""))
	city.display_name = str(data.get("display_name", city.id))
	var b: Dictionary = data.get("bounds", {})
	city.bounds = Rect2(
		float(b.get("x", 0.0)), float(b.get("y", 0.0)),
		maxf(1.0, float(b.get("w", 1000.0))), maxf(1.0, float(b.get("h", 1000.0)))
	)
	for road in data.get("roads", []):
		var points := _points_from(road.get("points", []))
		if points.size() >= 2:
			city.roads.append({
				"points": points,
				"class": str(road.get("class", "residential")),
				"name": str(road.get("name", "")),
			})
	for poly in data.get("buildings", []):
		var points := _points_from(poly)
		if points.size() >= 3:
			city.buildings.append(points)
	for d in data.get("districts", []):
		var center_raw: Array = d.get("center", [0.0, 0.0])
		city.districts.append({
			"name": str(d.get("name", "")),
			"center": Vector2(float(center_raw[0]), float(center_raw[1])),
			"radius": float(d.get("radius", 500.0)),
		})
	for a in data.get("areas", []):
		var area_points := _points_from(a.get("points", []))
		if area_points.size() >= 3:
			city.areas.append({
				"kind": str(a.get("kind", "park")),
				"name": str(a.get("name", "")),
				"points": area_points,
			})
	for r in data.get("rivers", []):
		var river_points := _points_from(r.get("points", []))
		if river_points.size() >= 2:
			city.rivers.append({
				"name": str(r.get("name", "")),
				"width": maxf(1.0, float(r.get("width", 30.0))),
				"points": river_points,
			})
	return city


static func load_from_file(path: String) -> CityMapData:
	if not FileAccess.file_exists(path):
		return null
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if parsed is Dictionary:
		return from_dict(parsed)
	return null


func to_dict() -> Dictionary:
	var road_list: Array = []
	for road in roads:
		road_list.append({
			"class": road["class"],
			"name": road["name"],
			"points": _points_to_array(road["points"]),
		})
	var building_list: Array = []
	for poly in buildings:
		building_list.append(_points_to_array(poly))
	var district_list: Array = []
	for d in districts:
		district_list.append({"name": d["name"], "center": [d["center"].x, d["center"].y], "radius": d["radius"]})
	var payload := {
		"id": id,
		"display_name": display_name,
		"bounds": {"x": bounds.position.x, "y": bounds.position.y, "w": bounds.size.x, "h": bounds.size.y},
		"roads": road_list,
		"buildings": building_list,
		"districts": district_list,
	}
	# Only write the optional cartography layers when the extract has them, so
	# older extracts round-trip byte-for-byte in shape.
	if not areas.is_empty():
		var area_list: Array = []
		for area in areas:
			area_list.append({
				"kind": area["kind"],
				"name": area["name"],
				"points": _points_to_array(area["points"]),
			})
		payload["areas"] = area_list
	if not rivers.is_empty():
		var river_list: Array = []
		for river in rivers:
			river_list.append({
				"name": river["name"],
				"width": river["width"],
				"points": _points_to_array(river["points"]),
			})
		payload["rivers"] = river_list
	return payload


func district_at(point: Vector2) -> String:
	for d in districts:
		if point.distance_to(d["center"]) <= float(d["radius"]):
			return str(d["name"])
	return "city centre" if districts.is_empty() else "outskirts"


func random_point_on_road(rng: RandomNumberGenerator) -> Vector2:
	if roads.is_empty():
		return bounds.get_center()
	var road: Dictionary = roads[rng.randi_range(0, roads.size() - 1)]
	var points: PackedVector2Array = road["points"]
	return points[rng.randi_range(0, points.size() - 1)]


static func generate_synthetic(seed_value: int = 1, size: Vector2 = Vector2(2400.0, 2400.0)) -> CityMapData:
	## Deterministic grid city used as a fallback and by tests when no OSM extract is bundled.
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var city := CityMapData.new()
	city.id = "synthetic"
	city.display_name = "Synthetic City"
	city.bounds = Rect2(Vector2.ZERO, size)
	var spacing := 200.0
	var cols := maxi(2, int(size.x / spacing))
	var rows := maxi(2, int(size.y / spacing))
	var cell := Vector2(size.x / cols, size.y / rows)
	for gx in range(cols + 1):
		for gy in range(rows):
			var a := Vector2(gx * cell.x, gy * cell.y)
			var b := Vector2(gx * cell.x, (gy + 1) * cell.y)
			var road_class := "primary" if gx % 3 == 0 else ("secondary" if gx % 2 == 0 else "residential")
			city.roads.append({"class": road_class, "name": "", "points": PackedVector2Array([a, b])})
	for gy in range(rows + 1):
		for gx in range(cols):
			var a := Vector2(gx * cell.x, gy * cell.y)
			var b := Vector2((gx + 1) * cell.x, gy * cell.y)
			var road_class := "primary" if gy % 3 == 0 else ("secondary" if gy % 2 == 0 else "residential")
			city.roads.append({"class": road_class, "name": "", "points": PackedVector2Array([a, b])})
	for gx in range(cols):
		for gy in range(rows):
			if rng.randf() < 0.15:
				continue
			var origin := Vector2(gx * cell.x, gy * cell.y)
			for i in rng.randi_range(1, 3):
				var w := rng.randf_range(cell.x * 0.2, cell.x * 0.45)
				var h := rng.randf_range(cell.y * 0.2, cell.y * 0.45)
				var pos := origin + Vector2(rng.randf_range(20.0, cell.x - w - 20.0), rng.randf_range(20.0, cell.y - h - 20.0))
				city.buildings.append(PackedVector2Array([
					pos, pos + Vector2(w, 0), pos + Vector2(w, h), pos + Vector2(0, h),
				]))
	var radius := minf(size.x, size.y) * 0.2
	# Optional cartography layers so the fallback city and the renderer tests
	# exercise water, a river and park fills even without a bundled OSM extract.
	var river_points := PackedVector2Array()
	for index in 9:
		var t := float(index) / 8.0
		river_points.append(Vector2(size.x * t, size.y * (0.60 + 0.05 * sin(t * TAU))))
	city.rivers.append({
		"name": "Synthetic River",
		"width": maxf(18.0, size.y * 0.035),
		"points": river_points,
	})
	city.areas.append({
		"kind": "water",
		"name": "Synthetic Pond",
		"points": PackedVector2Array([
			size * Vector2(0.16, 0.20), size * Vector2(0.26, 0.17),
			size * Vector2(0.28, 0.26), size * Vector2(0.18, 0.28),
		]),
	})
	city.areas.append({
		"kind": "park",
		"name": "Central Park",
		"points": PackedVector2Array([
			size * Vector2(0.60, 0.20), size * Vector2(0.82, 0.20),
			size * Vector2(0.84, 0.34), size * Vector2(0.58, 0.33),
		]),
	})
	city.areas.append({
		"kind": "grass",
		"name": "",
		"points": PackedVector2Array([
			size * Vector2(0.08, 0.72), size * Vector2(0.30, 0.74),
			size * Vector2(0.28, 0.86), size * Vector2(0.10, 0.84),
		]),
	})
	city.districts.append({"name": "Old Town", "center": size * 0.5, "radius": radius})
	var quarter_names := ["North Quarter", "East Quarter", "South Quarter", "West Quarter"]
	for i in 4:
		var angle := TAU * i / 4.0
		city.districts.append({
			"name": quarter_names[i],
			"center": size * 0.5 + Vector2(cos(angle), sin(angle)) * radius * 1.4,
			"radius": radius,
		})
	return city


static func _points_from(raw: Variant) -> PackedVector2Array:
	var points := PackedVector2Array()
	if raw is Array:
		for p in raw:
			if p is Array and p.size() >= 2:
				points.append(Vector2(float(p[0]), float(p[1])))
	return points


func _points_to_array(points: PackedVector2Array) -> Array:
	var out: Array = []
	for p in points:
		out.append([p.x, p.y])
	return out
