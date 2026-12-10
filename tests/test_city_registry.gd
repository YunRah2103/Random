extends RefCounted
## City registry tests: catalog integrity, unlock rules, id handling and the
## bundled extracts each registered city points at.

const REQUIRED_KEYS := ["id", "display_name", "path", "center", "difficulty_hint"]


func test_registry_integrity() -> String:
	var entries := CityRegistry.all()
	if entries.is_empty():
		return "city registry is empty"
	for entry in entries:
		for key in REQUIRED_KEYS:
			if not entry.has(key):
				return "city '%s' is missing '%s'" % [str(entry.get("id", "?")), key]
		var id := str(entry["id"])
		if id.is_empty():
			return "a registered city has an empty id"
		if str(entry["display_name"]).is_empty():
			return "city '%s' has no display name" % id
		var path := str(entry["path"])
		if not path.begins_with("res://"):
			return "city '%s' path is not a res:// path: %s" % [id, path]
		var center: Array = entry["center"]
		if center.size() != 2:
			return "city '%s' center must be [lat, lon]" % id
		if absf(float(center[0])) > 90.0 or absf(float(center[1])) > 180.0:
			return "city '%s' center is out of range" % id
		if str(entry["difficulty_hint"]).is_empty():
			return "city '%s' has no difficulty hint" % id
	return ""


func test_ids_are_unique() -> String:
	var seen := {}
	for id in CityRegistry.ids():
		if seen.has(id):
			return "duplicate city id '%s'" % id
		seen[id] = true
	return ""


func test_default_city() -> String:
	var default_city := CityRegistry.default_id()
	if default_city != "berlin-mitte":
		return "expected berlin-mitte as the default city, got '%s'" % default_city
	if CityRegistry.get_city(default_city).is_empty():
		return "default city '%s' is not registered" % default_city
	var ids := CityRegistry.ids()
	if not ids.has("berlin-mitte") or not ids.has("london"):
		return "expected berlin-mitte and london in the registry, got %s" % str(ids)
	return ""


func test_get_city_is_defensive() -> String:
	if not CityRegistry.get_city("does-not-exist").is_empty():
		return "unknown ids should return an empty dictionary"
	var berlin := CityRegistry.get_city("berlin-mitte")
	if berlin.is_empty():
		return "berlin-mitte should be registered"
	berlin["display_name"] = "mutated"
	var cached := CityRegistry.get_city("berlin-mitte")
	if str(cached["display_name"]) == "mutated":
		return "get_city should not expose the cached catalog entry"
	return ""


func test_next_city_wraps() -> String:
	var ids := CityRegistry.ids()
	if ids.size() < 2:
		return "need at least two cities to test next_city"
	for index in ids.size():
		var expected := ids[(index + 1) % ids.size()]
		var actual := CityRegistry.next_city(ids[index])
		if actual != expected:
			return "next_city('%s') = '%s', expected '%s'" % [ids[index], actual, expected]
		if actual == ids[index]:
			return "next_city('%s') did not advance" % ids[index]
	if CityRegistry.next_city("does-not-exist") != CityRegistry.default_id():
		return "unknown ids should fall back to the default city"
	return ""


func test_unlock_rules() -> String:
	var ids := CityRegistry.ids()
	if ids.is_empty():
		return "city registry is empty"
	if not CityRegistry.is_unlocked(ids[0], 0):
		return "the first city should always be unlocked"
	if not CityRegistry.is_unlocked(ids[0], -5):
		return "the first city should be unlocked even at a negative rank"
	for index in range(1, ids.size()):
		if CityRegistry.is_unlocked(ids[index], index - 1):
			return "city '%s' should need rank %d" % [ids[index], index]
		if not CityRegistry.is_unlocked(ids[index], index):
			return "city '%s' should unlock at rank %d" % [ids[index], index]
	if CityRegistry.is_unlocked("does-not-exist", 99):
		return "unknown cities must stay locked"
	return ""


func test_registered_cities_load() -> String:
	for entry in CityRegistry.all():
		var path := str(entry["path"])
		if not FileAccess.file_exists(path):
			return "missing city extract %s" % path
		var city := CityMapData.load_from_file(path)
		if city == null:
			return "could not parse %s" % path
		if city.id != str(entry["id"]):
			return "city id mismatch for %s: '%s' != '%s'" % [path, city.id, str(entry["id"])]
		if city.roads.is_empty():
			return "%s has no roads" % path
		if city.buildings.is_empty():
			return "%s has no buildings" % path
		if city.bounds.size.x <= 0.0 or city.bounds.size.y <= 0.0:
			return "%s has empty bounds: %s" % [path, city.bounds]
	return ""
