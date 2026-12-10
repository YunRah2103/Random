extends RefCounted


func test_starts_alive_with_full_health() -> String:
	var state := GameState.new()
	if state.health != GameState.MAX_HEALTH:
		return "expected %d health, got %d" % [GameState.MAX_HEALTH, state.health]
	if not state.is_alive():
		return "expected a new game state to be alive"
	return ""


func test_damage_reduces_health_but_not_below_zero() -> String:
	var state := GameState.new()
	state.take_damage(30)
	if state.health != 70:
		return "expected 70 health, got %d" % state.health
	state.take_damage(1000)
	if state.health != 0:
		return "health should clamp at 0, got %d" % state.health
	if state.is_alive():
		return "expected the state to be dead at 0 health"
	return ""


func test_heal_clamps_at_max_health() -> String:
	var state := GameState.new()
	state.take_damage(40)
	state.heal(10)
	if state.health != 70:
		return "expected 70 health, got %d" % state.health
	state.heal(1000)
	if state.health != GameState.MAX_HEALTH:
		return "heal should clamp at max, got %d" % state.health
	return ""


func test_negative_amounts_are_ignored() -> String:
	var state := GameState.new()
	state.take_damage(-5)
	state.heal(-5)
	state.add_score(-5)
	if state.health != GameState.MAX_HEALTH:
		return "negative damage/heal should not change health"
	if state.score != 0:
		return "negative score should not be added"
	return ""


func test_level_up_increases_level_and_score() -> String:
	var state := GameState.new()
	state.level_up()
	if state.level != 2:
		return "expected level 2, got %d" % state.level
	if state.score != 100:
		return "expected 100 score, got %d" % state.score
	return ""
