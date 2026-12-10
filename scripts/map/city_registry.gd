class_name CityRegistry
extends RefCounted
## Catalog of the bundled city extracts (data/city/cities.json).
##
## The first entry is the default city and is always unlocked; every later
## city needs a career rank of at least its index in the catalog.

const REGISTRY_PATH := "res://data/city/cities.json"
const DEFAULT_CITY_ID := "berlin-mitte"

static var _entries: Array[Dictionary] = []
static var _loaded := false


static func all() -> Array[Dictionary]:
	## Every registered city, as a copy so callers cannot mutate the catalog.
	_ensure_loaded()
	var entries: Array[Dictionary] = []
	for entry in _entries:
		entries.append(entry.duplicate(true))
	return entries


static func ids() -> Array[String]:
	var result: Array[String] = []
	for entry in all():
		result.append(str(entry.get("id", "")))
	return result


static func get_city(id: String) -> Dictionary:
	for entry in all():
		if str(entry.get("id", "")) == id:
			return entry
	return {}


static func default_id() -> String:
	var entries := all()
	if entries.is_empty():
		return DEFAULT_CITY_ID
	var id := str(entries[0].get("id", ""))
	return id if not id.is_empty() else DEFAULT_CITY_ID


static func next_city(id: String) -> String:
	## City after `id`, wrapping around; unknown ids fall back to the default.
	var entries := all()
	if entries.is_empty():
		return DEFAULT_CITY_ID
	var index := _index_of(id, entries)
	if index < 0:
		return default_id()
	return str(entries[(index + 1) % entries.size()].get("id", ""))


static func is_unlocked(id: String, rank: int) -> bool:
	## The first city is always unlocked, later ones need `rank >= index`.
	var entries := all()
	if entries.is_empty():
		return id == DEFAULT_CITY_ID
	var index := _index_of(id, entries)
	if index < 0:
		return false
	return index == 0 or rank >= index


static func _index_of(id: String, entries: Array[Dictionary]) -> int:
	for index in entries.size():
		if str(entries[index].get("id", "")) == id:
			return index
	return -1


static func _ensure_loaded() -> void:
	if _loaded:
		return
	_loaded = true
	_entries = []
	if not FileAccess.file_exists(REGISTRY_PATH):
		return
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(REGISTRY_PATH))
	var raw: Variant = parsed
	if parsed is Dictionary:
		raw = parsed.get("cities", [])
	if not (raw is Array):
		return
	for item in raw:
		if item is Dictionary:
			_entries.append(item)
