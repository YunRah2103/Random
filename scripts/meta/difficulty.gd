class_name Difficulty
extends RefCounted
## Tunable difficulty presets shared by incident spawning, the economy and
## incident severity. Pure data, safe to construct outside the scene tree.

const EASY := "easy"
const NORMAL := "normal"
const HARD := "hard"
const NIGHTMARE := "nightmare"

const PRESETS: Dictionary = {
	"easy": {
		"display_name": "Easy",
		"spawn_multiplier": 0.7,
		"income_multiplier": 1.3,
		"severity_bonus": -1.0,
		"starting_money": 75000.0,
	},
	"normal": {
		"display_name": "Normal",
		"spawn_multiplier": 1.0,
		"income_multiplier": 1.0,
		"severity_bonus": 0.0,
		"starting_money": 50000.0,
	},
	"hard": {
		"display_name": "Hard",
		"spawn_multiplier": 1.4,
		"income_multiplier": 0.85,
		"severity_bonus": 1.0,
		"starting_money": 35000.0,
	},
	"nightmare": {
		"display_name": "Nightmare",
		"spawn_multiplier": 2.0,
		"income_multiplier": 0.6,
		"severity_bonus": 2.0,
		"starting_money": 20000.0,
	},
}

var id: String = NORMAL
var display_name: String = "Normal"
var spawn_multiplier: float = 1.0
var income_multiplier: float = 1.0
var severity_bonus: float = 0.0
var starting_money: float = 50000.0


## Builds the preset with the given id. Unknown ids fall back to `normal`.
static func preset(preset_id: String) -> Difficulty:
	var key := preset_id.to_lower()
	if not PRESETS.has(key):
		key = NORMAL
	var data: Dictionary = PRESETS[key]
	var difficulty := Difficulty.new()
	difficulty.id = key
	difficulty.display_name = str(data.get("display_name", key.capitalize()))
	difficulty.spawn_multiplier = float(data.get("spawn_multiplier", 1.0))
	difficulty.income_multiplier = float(data.get("income_multiplier", 1.0))
	difficulty.severity_bonus = float(data.get("severity_bonus", 0.0))
	difficulty.starting_money = float(data.get("starting_money", 50000.0))
	return difficulty


## Preset ids in ascending difficulty order.
static func preset_ids() -> Array[String]:
	var ids: Array[String] = []
	for key in PRESETS:
		ids.append(str(key))
	return ids


func to_dict() -> Dictionary:
	return {
		"id": id,
		"display_name": display_name,
		"spawn_multiplier": spawn_multiplier,
		"income_multiplier": income_multiplier,
		"severity_bonus": severity_bonus,
		"starting_money": starting_money,
	}
