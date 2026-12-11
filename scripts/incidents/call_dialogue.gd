class_name CallDialogue
extends RefCounted
## Branching dispatcher call for one incident.
##
## Node graph: { "start": { "text": String, "choices": [
##     { "text": String, "next": String, "set": Dictionary } ] } }
## Choices may set flags that later nodes (or the simulation) can read.

const START_NODE := "start"

var _nodes: Dictionary = {}
var _current: String = ""
var _flags: Dictionary = {}


func _init(nodes: Dictionary = {}) -> void:
	_nodes = _sanitize(nodes)


## Begins the call at "start" and returns its view.
func start() -> Dictionary:
	_flags.clear()
	_current = START_NODE if _nodes.has(START_NODE) else ""
	return _node_view(_current)


## Follows choice `index` of the current node, applies its "set" flags and
## returns the next node view. Invalid indices leave the dialogue unchanged.
func choose(index: int) -> Dictionary:
	if _current.is_empty():
		return _empty_view()
	var node: Dictionary = _nodes.get(_current, {})
	var node_choices: Array = node.get("choices", [])
	if index < 0 or index >= node_choices.size():
		return _node_view(_current)
	var choice: Dictionary = node_choices[index]
	var values: Variant = choice.get("set", {})
	if values is Dictionary:
		var set_flags: Dictionary = values
		for key in set_flags.keys():
			_flags[key] = set_flags[key]
	var next_id := str(choice.get("next", ""))
	if next_id.is_empty() or not _nodes.has(next_id):
		_current = ""
		return _empty_view()
	_current = next_id
	return _node_view(_current)


func is_finished() -> bool:
	if _current.is_empty():
		return true
	var node: Dictionary = _nodes.get(_current, {})
	var node_choices: Array = node.get("choices", [])
	return node_choices.is_empty()


func current_text() -> String:
	if _current.is_empty():
		return ""
	var node: Dictionary = _nodes.get(_current, {})
	return str(node.get("text", ""))


func choices() -> Array[Dictionary]:
	return _choice_views(_current)


func flags() -> Dictionary:
	return _flags.duplicate(true)


func current_node() -> String:
	return _current


func node_count() -> int:
	return _nodes.size()


func has_node(node_id: String) -> bool:
	return _nodes.has(node_id)


func reset() -> void:
	_current = ""
	_flags.clear()


## Serializable dialogue state for saves: the current node and the flags set so far.
func state_dict() -> Dictionary:
	return {"node": _current, "flags": _flags.duplicate(true)}


## Restores a state produced by [method state_dict]. An unknown node ends the call.
func restore_state(state: Dictionary) -> void:
	var node := str(state.get("node", ""))
	_current = node if _nodes.has(node) else ""
	_flags.clear()
	var saved_flags: Variant = state.get("flags", {})
	if saved_flags is Dictionary:
		for key in saved_flags.keys():
			_flags[key] = saved_flags[key]


func _node_view(node_id: String) -> Dictionary:
	if node_id.is_empty():
		return _empty_view()
	var node: Dictionary = _nodes.get(node_id, {})
	return {"text": str(node.get("text", "")), "choices": _choice_views(node_id)}


func _choice_views(node_id: String) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if node_id.is_empty():
		return out
	var node: Dictionary = _nodes.get(node_id, {})
	var node_choices: Array = node.get("choices", [])
	for i in node_choices.size():
		var choice: Dictionary = node_choices[i]
		out.append({"text": str(choice.get("text", "")), "id": i})
	return out


func _empty_view() -> Dictionary:
	var empty: Array[Dictionary] = []
	return {"text": "", "choices": empty}


func _sanitize(nodes: Dictionary) -> Dictionary:
	var clean := {}
	for node_id in nodes.keys():
		var raw: Variant = nodes[node_id]
		if not (raw is Dictionary):
			continue
		var node: Dictionary = raw
		var clean_choices: Array[Dictionary] = []
		var raw_choices: Variant = node.get("choices", [])
		if raw_choices is Array:
			for raw_choice in raw_choices:
				if not (raw_choice is Dictionary):
					continue
				var choice: Dictionary = raw_choice
				var set_flags := {}
				var raw_set: Variant = choice.get("set", {})
				if raw_set is Dictionary:
					var set_dictionary: Dictionary = raw_set
					set_flags = set_dictionary.duplicate(true)
				clean_choices.append({
					"text": str(choice.get("text", "")),
					"next": str(choice.get("next", "")),
					"set": set_flags,
				})
		clean[str(node_id)] = {"text": str(node.get("text", "")), "choices": clean_choices}
	if not clean.has(START_NODE):
		clean[START_NODE] = {"text": "", "choices": []}
	return clean
