class_name GameState
extends RefCounted
## Pure game logic, kept independent from the scene tree so it can be unit tested headlessly.

const MAX_HEALTH: int = 100

var health: int = MAX_HEALTH
var score: int = 0
var level: int = 1


func take_damage(amount: int) -> void:
	health = maxi(0, health - maxi(0, amount))


func heal(amount: int) -> void:
	health = mini(MAX_HEALTH, health + maxi(0, amount))


func is_alive() -> bool:
	return health > 0


func add_score(points: int) -> void:
	score += maxi(0, points)


func level_up() -> void:
	level += 1
	add_score(100)
