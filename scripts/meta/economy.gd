class_name Economy
extends RefCounted
## City budget, reputation and hourly upkeep. Pure logic, no scene tree.

const STARTING_MONEY := 50000.0
const STARTING_REPUTATION := 50.0
const MIN_REPUTATION := 0.0
const MAX_REPUTATION := 100.0
## Ledger entries kept in memory; older entries are dropped first.
const MAX_HISTORY := 200

var money: float = STARTING_MONEY:
	set(value):
		money = maxf(0.0, value)
var income_per_hour: float = 0.0:
	set(value):
		income_per_hour = maxf(0.0, value)
var reputation: float = STARTING_REPUTATION:
	set(value):
		reputation = clampf(value, MIN_REPUTATION, MAX_REPUTATION)
## Combined hourly upkeep of every unit in the fleet. Keep it in sync with the
## active unit count (see `set_unit_upkeep`) - `unit_upkeep_total()` is what
## `tick()` charges.
var unit_upkeep_per_hour: float = 0.0:
	set(value):
		unit_upkeep_per_hour = maxf(0.0, value)

## Simulated minutes since the shift started; timestamps history entries.
var minutes_elapsed: float = 0.0

var _history: Array[Dictionary] = []


## Advances the economy by `delta_minutes` of simulated time: income is added
## first, then upkeep is paid (never pushing the balance below zero).
func tick(delta_minutes: float) -> void:
	if delta_minutes <= 0.0:
		return
	var hours := delta_minutes / 60.0
	minutes_elapsed += delta_minutes
	var income := income_per_hour * hours
	if income > 0.0:
		money += income
		_record(income, "income")
	var upkeep := unit_upkeep_total() * hours
	if upkeep > 0.0:
		var paid := minf(upkeep, money)
		money -= paid
		_record(-paid, "upkeep")


func credit(amount: float, reason: String) -> void:
	if amount <= 0.0:
		return
	money += amount
	_record(amount, reason)


## Pays `amount` if the balance covers it. Returns false (and changes nothing)
## when the city cannot afford the expense.
func debit(amount: float, reason: String) -> bool:
	if amount <= 0.0:
		return true
	if not can_afford(amount):
		return false
	money -= amount
	_record(-amount, reason)
	return true


func can_afford(amount: float) -> bool:
	return amount <= money


func add_reputation(delta: float) -> void:
	reputation += delta


## Sets the hourly upkeep for a fleet of `unit_count` units at
## `per_unit_per_hour` each.
func set_unit_upkeep(per_unit_per_hour: float, unit_count: int) -> void:
	unit_upkeep_per_hour = maxf(0.0, per_unit_per_hour) * float(maxi(0, unit_count))


func unit_upkeep_total() -> float:
	return maxf(0.0, unit_upkeep_per_hour)


## Recent ledger entries, oldest first: `{minutes, amount, reason}`.
func history() -> Array[Dictionary]:
	var entries: Array[Dictionary] = []
	for entry in _history:
		entries.append(entry.duplicate(true))
	return entries


func to_dict() -> Dictionary:
	return {
		"money": money,
		"income_per_hour": income_per_hour,
		"reputation": reputation,
		"unit_upkeep_per_hour": unit_upkeep_per_hour,
		"minutes_elapsed": minutes_elapsed,
	}


func from_dict(data: Dictionary) -> void:
	money = float(data.get("money", STARTING_MONEY))
	income_per_hour = float(data.get("income_per_hour", 0.0))
	reputation = float(data.get("reputation", STARTING_REPUTATION))
	unit_upkeep_per_hour = float(data.get("unit_upkeep_per_hour", 0.0))
	minutes_elapsed = maxf(0.0, float(data.get("minutes_elapsed", 0.0)))
	_history.clear()


func _record(amount: float, reason: String) -> void:
	_history.append({"minutes": minutes_elapsed, "amount": amount, "reason": reason})
	if _history.size() > MAX_HISTORY:
		_history.pop_front()
