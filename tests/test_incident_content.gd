extends RefCounted
## Content tests for data/incidents/incidents.json.
##
## Loads the raw JSON with FileAccess/JSON, independently of IncidentDefinition,
## and locks the catalog's quality: minimum size, unique ids, every kind present,
## valid services, positive numbers, reachable dialogue graphs, text on every
## node and choice, and no placeholder content.

const CATALOG_PATH := "res://data/incidents/incidents.json"
const MIN_ENTRIES := 100
const MIN_DEEP_DIALOGUES := 6
const REQUIRED_KINDS: Array[String] = [
	"crime", "medical", "collision", "fire", "disaster", "protest", "major",
]
const VALID_SERVICES: Array[String] = ["police", "fire", "ambulance"]
const REQUIRED_FIELDS: Array[String] = [
	"id", "kind", "title", "weight", "services", "required_units",
	"base_resolve_minutes", "deterioration_rate", "dialogue",
]
const BANNED_TEXT: Array[String] = ["placeholder", "todo"]

var _entries: Array = []
var _load_error := ""
var _loaded := false


func test_catalog_loads() -> String:
	var error := _load_entries()
	if not error.is_empty():
		return error
	if _entries.size() < MIN_ENTRIES:
		return "expected at least %d incidents, got %d" % [MIN_ENTRIES, _entries.size()]
	return ""


func test_ids_are_unique() -> String:
	var error := _load_entries()
	if not error.is_empty():
		return error
	var seen := {}
	for entry in _entries:
		var entry_data: Dictionary = entry
		var incident_id := str(entry_data.get("id", ""))
		if incident_id.is_empty():
			return "an entry has no id"
		if seen.has(incident_id):
			return "duplicate incident id %s" % incident_id
		seen[incident_id] = true
	return ""


func test_every_kind_present() -> String:
	var error := _load_entries()
	if not error.is_empty():
		return error
	var kinds := {}
	for entry in _entries:
		var entry_data: Dictionary = entry
		kinds[str(entry_data.get("kind", ""))] = true
	for kind in REQUIRED_KINDS:
		if not kinds.has(kind):
			return "catalog is missing kind %s" % kind
	return ""


func test_entries_have_required_fields() -> String:
	var error := _load_entries()
	if not error.is_empty():
		return error
	for entry in _entries:
		var entry_data: Dictionary = entry
		var incident_id := str(entry_data.get("id", "?"))
		for field in REQUIRED_FIELDS:
			if not entry_data.has(field):
				return "incident %s is missing %s" % [incident_id, field]
		if str(entry_data.get("title", "")).strip_edges().is_empty():
			return "incident %s has an empty title" % incident_id
	return ""


func test_services_are_valid() -> String:
	var error := _load_entries()
	if not error.is_empty():
		return error
	for entry in _entries:
		var entry_data: Dictionary = entry
		var incident_id := str(entry_data.get("id", "?"))
		var services: Variant = entry_data.get("services", null)
		if not (services is Array):
			return "incident %s has no services array" % incident_id
		var service_list: Array = services
		if service_list.is_empty():
			return "incident %s has no services" % incident_id
		for service in service_list:
			if not VALID_SERVICES.has(str(service)):
				return "incident %s lists invalid service %s" % [incident_id, str(service)]
	return ""


func test_numbers_are_sane() -> String:
	var error := _load_entries()
	if not error.is_empty():
		return error
	for entry in _entries:
		var entry_data: Dictionary = entry
		var incident_id := str(entry_data.get("id", "?"))
		var weight := float(entry_data.get("weight", 0.0))
		if weight <= 0.0:
			return "incident %s has weight %f (expected > 0)" % [incident_id, weight]
		var resolve := float(entry_data.get("base_resolve_minutes", 0.0))
		if resolve <= 0.0:
			return "incident %s has base_resolve_minutes %f (expected > 0)" % [incident_id, resolve]
		var units := int(entry_data.get("required_units", 0))
		if units < 1:
			return "incident %s requires %d units (expected >= 1)" % [incident_id, units]
		var deterioration := float(entry_data.get("deterioration_rate", -1.0))
		if deterioration < 0.0:
			return "incident %s has deterioration_rate %f (expected >= 0)" % [incident_id, deterioration]
	return ""


func test_dialogue_nodes_reachable() -> String:
	var error := _load_entries()
	if not error.is_empty():
		return error
	for entry in _entries:
		var entry_data: Dictionary = entry
		var incident_id := str(entry_data.get("id", "?"))
		var dialogue: Variant = entry_data.get("dialogue", null)
		if not (dialogue is Dictionary):
			return "incident %s has no dialogue object" % incident_id
		var nodes: Dictionary = dialogue
		if not nodes.has("start"):
			return "incident %s has no start node" % incident_id
		var reachable := {"start": true}
		var queue: Array = ["start"]
		while not queue.is_empty():
			var node_id := str(queue.pop_back())
			var node: Dictionary = nodes.get(node_id, {})
			var choices: Variant = node.get("choices", [])
			if not (choices is Array):
				return "incident %s node %s has a non-array choices field" % [incident_id, node_id]
			var choice_list: Array = choices
			for choice in choice_list:
				if not (choice is Dictionary):
					return "incident %s node %s has a non-object choice" % [incident_id, node_id]
				var choice_data: Dictionary = choice
				var next_id := str(choice_data.get("next", ""))
				if next_id.is_empty():
					continue
				if not nodes.has(next_id):
					return "incident %s: %s -> %s is a dangling next" % [incident_id, node_id, next_id]
				if not reachable.has(next_id):
					reachable[next_id] = true
					queue.append(next_id)
		for node_id in nodes.keys():
			if not reachable.has(str(node_id)):
				return "incident %s has unreachable dialogue node %s" % [incident_id, str(node_id)]
	return ""


func test_dialogue_text_is_complete() -> String:
	var error := _load_entries()
	if not error.is_empty():
		return error
	for entry in _entries:
		var entry_data: Dictionary = entry
		var incident_id := str(entry_data.get("id", "?"))
		var nodes := _dialogue_of(entry_data)
		if nodes.is_empty():
			return "incident %s has no dialogue" % incident_id
		for node_id in nodes.keys():
			var node: Dictionary = nodes[node_id]
			if str(node.get("text", "")).strip_edges().is_empty():
				return "incident %s node %s has empty text" % [incident_id, str(node_id)]
			var choices: Array = node.get("choices", [])
			for choice in choices:
				var choice_data: Dictionary = choice
				if str(choice_data.get("text", "")).strip_edges().is_empty():
					return "incident %s node %s has a choice without text" % [incident_id, str(node_id)]
	return ""


func test_start_nodes_offer_two_to_four_choices() -> String:
	var error := _load_entries()
	if not error.is_empty():
		return error
	for entry in _entries:
		var entry_data: Dictionary = entry
		var incident_id := str(entry_data.get("id", "?"))
		var dialogue := _dialogue_of(entry_data)
		var start: Dictionary = dialogue.get("start", {})
		var choices: Array = start.get("choices", [])
		if choices.size() < 2 or choices.size() > 4:
			return "incident %s start node has %d choices (expected 2-4)" % [incident_id, choices.size()]
	return ""


func test_several_deep_dialogues_with_flags() -> String:
	var error := _load_entries()
	if not error.is_empty():
		return error
	var deep := 0
	for entry in _entries:
		var entry_data: Dictionary = entry
		var nodes := _dialogue_of(entry_data)
		if nodes.size() < 5:
			continue
		if _has_flags(nodes):
			deep += 1
	if deep < MIN_DEEP_DIALOGUES:
		return "expected at least %d deep (5+ node) flagged dialogues, got %d" % [
			MIN_DEEP_DIALOGUES, deep
		]
	return ""


func test_no_placeholder_content() -> String:
	var error := _load_entries()
	if not error.is_empty():
		return error
	for entry in _entries:
		var entry_data: Dictionary = entry
		var incident_id := str(entry_data.get("id", "?"))
		var haystack := JSON.stringify(entry_data).to_lower()
		for banned in BANNED_TEXT:
			if haystack.contains(banned):
				return "incident %s contains banned text '%s'" % [incident_id, banned]
	return ""


func _load_entries() -> String:
	if _loaded:
		return _load_error
	_loaded = true
	if not FileAccess.file_exists(CATALOG_PATH):
		_load_error = "missing %s" % CATALOG_PATH
		return _load_error
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(CATALOG_PATH))
	if parsed == null:
		_load_error = "incidents.json is not valid JSON"
		return _load_error
	if parsed is Array:
		_entries = parsed
	elif parsed is Dictionary:
		var root: Dictionary = parsed
		var incidents: Variant = root.get("incidents", null)
		if incidents is Array:
			_entries = incidents
		else:
			_load_error = "JSON object has no incidents array"
			return _load_error
	else:
		_load_error = "incidents.json must be an array or an object with an incidents array"
		return _load_error
	return ""


func _dialogue_of(entry_data: Dictionary) -> Dictionary:
	var dialogue: Variant = entry_data.get("dialogue", {})
	if dialogue is Dictionary:
		return dialogue
	return {}


func _has_flags(nodes: Dictionary) -> bool:
	for node_id in nodes.keys():
		var node: Dictionary = nodes[node_id]
		var choices: Array = node.get("choices", [])
		for choice in choices:
			var choice_data: Dictionary = choice
			var flags: Variant = choice_data.get("set", {})
			if flags is Dictionary:
				var flag_data: Dictionary = flags
				if not flag_data.is_empty():
					return true
	return false
