class_name Career
extends RefCounted
## Shift goals, XP and rank progression that persist between shifts.

## Ranks in ascending XP order. `unlocks` lists the unit services gained when
## the rank is reached; lower ranks keep their unlocks.
const RANKS: Array[Dictionary] = [
	{"title": "Trainee Dispatcher", "xp": 0, "unlocks": ["police"]},
	{"title": "Dispatcher", "xp": 250, "unlocks": ["ambulance"]},
	{"title": "Shift Supervisor", "xp": 750, "unlocks": ["fire"]},
	{"title": "Dispatch Chief", "xp": 2000, "unlocks": []},
]

var xp: int = 0
## Shift goals: `{id, text, target, progress}`.
var goals: Array[Dictionary] = []


## Replaces the goal list. Progress of goals that keep the same id is kept.
func set_goals(definitions: Array) -> void:
	var previous: Dictionary = {}
	for goal in goals:
		previous[str(goal.get("id", ""))] = float(goal.get("progress", 0.0))
	goals.clear()
	for definition in definitions:
		if not (definition is Dictionary):
			continue
		var id := str(definition.get("id", ""))
		if id.is_empty() or _goal_index(id) >= 0:
			continue
		var target := maxf(0.0, float(definition.get("target", 1.0)))
		goals.append({
			"id": id,
			"text": str(definition.get("text", id)),
			"target": target,
			"progress": clampf(float(previous.get(id, 0.0)), 0.0, target),
		})


func add_goal(id: String, text: String, target: float) -> void:
	if id.is_empty() or _goal_index(id) >= 0:
		return
	goals.append({"id": id, "text": text, "target": maxf(0.0, target), "progress": 0.0})


## Adds to a goal's progress, clamped to `[0, target]`. Unknown ids are ignored.
func add_progress(goal_id: String, amount: float) -> void:
	var index := _goal_index(goal_id)
	if index < 0 or amount <= 0.0:
		return
	var goal := goals[index]
	goal["progress"] = clampf(float(goal["progress"]) + amount, 0.0, float(goal["target"]))
	goals[index] = goal


func goal_progress(goal_id: String) -> float:
	var index := _goal_index(goal_id)
	if index < 0:
		return 0.0
	return float(goals[index]["progress"])


func goal_target(goal_id: String) -> float:
	var index := _goal_index(goal_id)
	if index < 0:
		return 0.0
	return float(goals[index]["target"])


func is_goal_complete(goal_id: String) -> bool:
	var index := _goal_index(goal_id)
	if index < 0:
		return false
	return float(goals[index]["progress"]) >= float(goals[index]["target"])


func all_complete() -> bool:
	for goal in goals:
		if float(goal["progress"]) < float(goal["target"]):
			return false
	return true


func add_xp(amount: int) -> void:
	xp += maxi(0, amount)


## Index into `RANKS` for the current XP.
func rank() -> int:
	var result := 0
	for i in RANKS.size():
		if xp >= int(RANKS[i]["xp"]):
			result = i
		else:
			break
	return result


func rank_title() -> String:
	return str(RANKS[rank()]["title"])


## XP needed for the next rank, or 0 at the highest rank.
func next_rank_xp() -> int:
	var current := rank()
	if current + 1 >= RANKS.size():
		return 0
	return int(RANKS[current + 1]["xp"])


## Progress towards the next rank in `[0, 1]` (1 at the highest rank).
func rank_progress() -> float:
	var current := rank()
	if current + 1 >= RANKS.size():
		return 1.0
	var floor_xp := int(RANKS[current]["xp"])
	var next_xp := int(RANKS[current + 1]["xp"])
	if next_xp <= floor_xp:
		return 1.0
	return clampf(float(xp - floor_xp) / float(next_xp - floor_xp), 0.0, 1.0)


func unlocked_unit_services() -> Array[String]:
	var services: Array[String] = []
	for i in rank() + 1:
		for unlock in RANKS[i]["unlocks"]:
			var service_name := str(unlock)
			if not services.has(service_name):
				services.append(service_name)
	return services


func to_dict() -> Dictionary:
	var goal_list: Array = []
	for goal in goals:
		goal_list.append(goal.duplicate(true))
	return {"xp": xp, "goals": goal_list}


func from_dict(data: Dictionary) -> void:
	xp = maxi(0, int(data.get("xp", 0)))
	goals.clear()
	var raw_goals: Variant = data.get("goals", [])
	if not (raw_goals is Array):
		return
	for raw in raw_goals:
		if not (raw is Dictionary):
			continue
		var id := str(raw.get("id", ""))
		if id.is_empty() or _goal_index(id) >= 0:
			continue
		var target := maxf(0.0, float(raw.get("target", 1.0)))
		goals.append({
			"id": id,
			"text": str(raw.get("text", id)),
			"target": target,
			"progress": clampf(float(raw.get("progress", 0.0)), 0.0, target),
		})


func _goal_index(goal_id: String) -> int:
	for i in goals.size():
		if str(goals[i].get("id", "")) == goal_id:
			return i
	return -1
