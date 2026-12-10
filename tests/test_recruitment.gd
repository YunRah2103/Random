extends RefCounted
## Headless tests for the Recruitment hiring pool.


func _seeded_rng(seed_value: int) -> RandomNumberGenerator:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	return rng


## Comparable fingerprint of a candidate, including the RNG-driven fields.
func _signature(member: CrewMember) -> String:
	return "%d|%s|%s|%.4f|%d" % [member.id, member.full_name, member.role, member.skill, member.level]


## Member with controlled skill/level so fee tests do not depend on the RNG.
func _member(skill_value: float, level_value: int) -> CrewMember:
	var member := CrewMember.create(1, "police", _seeded_rng(1))
	member.skill = skill_value
	member.level = level_value
	member.fatigue = 0.0
	return member


func test_seeded_refresh_is_deterministic() -> String:
	var first := Recruitment.new(_seeded_rng(777))
	var second := Recruitment.new(_seeded_rng(777))
	first.refresh("police", 4)
	second.refresh("police", 4)
	if first.count() != 4 or second.count() != 4:
		return "refresh should fill the pool with 4 candidates"
	for index in first.count():
		if _signature(first.candidates[index]) != _signature(second.candidates[index]):
			return "same seed should produce the same candidate at index %d" % index
	var other := Recruitment.new(_seeded_rng(778))
	other.refresh("police", 4)
	if _signature(other.candidates[0]) == _signature(first.candidates[0]):
		return "a different seed should produce a different first candidate"
	return ""


func test_default_constructor_is_deterministic() -> String:
	var first := Recruitment.new()
	var second := Recruitment.new()
	first.refresh("fire", 2)
	second.refresh("fire", 2)
	for index in first.count():
		if _signature(first.candidates[index]) != _signature(second.candidates[index]):
			return "the default seeded RNG should be deterministic at index %d" % index
	return ""


func test_ids_are_unique_across_refreshes() -> String:
	var recruitment := Recruitment.new(_seeded_rng(1234))
	var seen: Dictionary = {}
	for round_index in 3:
		recruitment.refresh("ambulance", 3)
		for id in recruitment.candidate_ids():
			if seen.has(id):
				return "id %d was reused after refresh %d" % [id, round_index]
			seen[id] = true
	if seen.size() != 9:
		return "three refreshes of 3 should produce 9 unique ids, got %d" % seen.size()
	if recruitment.next_candidate_id != 10:
		return "next_candidate_id should advance past every generated id, got %d" % recruitment.next_candidate_id
	return ""


func test_candidates_match_requested_service() -> String:
	var rng := _seeded_rng(99)
	for service in CrewMember.SERVICES:
		var recruitment := Recruitment.new(rng)
		recruitment.refresh(service, 3)
		for candidate in recruitment.candidates:
			if candidate.service != service:
				return "expected a %s candidate, got %s" % [service, candidate.service]
			if candidate.equipment.is_empty():
				return "%s candidates should come with their service kit" % service
	var fallback := Recruitment.new(_seeded_rng(5))
	fallback.refresh("not-a-service", 1)
	if fallback.candidates[0].service != "police":
		return "unknown services should fall back to police"
	return ""


func test_hiring_fee_grows_with_skill_and_level() -> String:
	var recruitment := Recruitment.new(_seeded_rng(1))
	var base := recruitment.hiring_fee(_member(50.0, 1))
	if base != Recruitment.BASE_HIRING_FEE:
		return "skill 50 at level 1 should cost the base fee, got %d" % base
	if recruitment.hiring_fee(_member(0.0, 1)) != Recruitment.BASE_HIRING_FEE:
		return "skill below 50 should not discount the base fee"
	var skilled := recruitment.hiring_fee(_member(60.0, 1))
	if skilled != base + 10 * Recruitment.SKILL_PREMIUM_PER_POINT:
		return "10 skill above 50 should add %d, got %d" % [10 * Recruitment.SKILL_PREMIUM_PER_POINT, skilled]
	var veteran := recruitment.hiring_fee(_member(60.0, 3))
	if veteran != skilled + 2 * Recruitment.LEVEL_PREMIUM:
		return "two levels above 1 should add %d, got %d" % [2 * Recruitment.LEVEL_PREMIUM, veteran]
	if recruitment.hiring_fee(_member(100.0, 10)) <= veteran:
		return "max skill and level should be the most expensive"
	for fee in [base, skilled, veteran, recruitment.hiring_fee(_member(61.3, 1))]:
		if fee <= 0 or fee % Recruitment.FEE_ROUNDING != 0:
			return "fees should be positive multiples of %d, got %d" % [Recruitment.FEE_ROUNDING, fee]
	if recruitment.hiring_fee(null) != 0:
		return "a null member should not have a hiring fee"
	var tired := _member(80.0, 1)
	tired.fatigue = 100.0
	if recruitment.hiring_fee(tired) >= recruitment.hiring_fee(_member(80.0, 1)):
		return "fatigue should lower the fee via the effective skill"
	return ""


func test_find_and_take_candidate() -> String:
	var recruitment := Recruitment.new(_seeded_rng(31))
	recruitment.refresh("fire", 3)
	var ids := recruitment.candidate_ids()
	var target := recruitment.find_candidate(ids[1])
	if target == null or target.id != ids[1]:
		return "find_candidate should return the candidate with the id"
	if recruitment.find_candidate(99999) != null:
		return "find_candidate should return null for a missing id"
	var taken := recruitment.take_candidate(ids[1])
	if taken != target:
		return "take_candidate should return the same member find_candidate returned"
	if recruitment.count() != 2:
		return "take_candidate should remove the member from the pool"
	if recruitment.find_candidate(ids[1]) != null:
		return "the taken candidate should no longer be found"
	if recruitment.take_candidate(ids[1]) != null:
		return "taking the same id twice should return null"
	var remaining := recruitment.candidate_ids()
	if remaining.has(ids[1]) or remaining.size() != 2:
		return "candidate_ids should reflect the removal"
	return ""


func test_count_and_service_filtering() -> String:
	var recruitment := Recruitment.new(_seeded_rng(2025))
	recruitment.refresh("police", 2)
	recruitment.candidates.append(CrewMember.create(500, "fire", _seeded_rng(7)))
	if recruitment.count() != 3:
		return "count should include every candidate, got %d" % recruitment.count()
	var police := recruitment.candidates_for("police")
	if police.size() != 2:
		return "expected 2 police candidates, got %d" % police.size()
	var fire := recruitment.candidates_for("fire")
	if fire.size() != 1 or fire[0].id != 500:
		return "expected the single fire candidate"
	if not recruitment.candidates_for("ambulance").is_empty():
		return "expected no ambulance candidates"
	recruitment.refresh("ambulance", 0)
	if recruitment.count() != 0:
		return "refresh with count 0 should empty the pool"
	recruitment.refresh("ambulance", -2)
	if recruitment.count() != 0:
		return "a negative count should be treated as 0"
	return ""


func test_dict_round_trip_keeps_candidates() -> String:
	var recruitment := Recruitment.new(_seeded_rng(4242))
	recruitment.refresh("ambulance", 3)
	recruitment.candidates[0].add_experience(120.0)
	recruitment.candidates[0].fatigue = 22.5
	var saved := recruitment.to_dict()
	var restored := Recruitment.new(_seeded_rng(1))
	restored.from_dict(saved)
	if restored.count() != recruitment.count():
		return "round trip lost candidates"
	if restored.next_candidate_id != recruitment.next_candidate_id:
		return "round trip lost next_candidate_id"
	for index in recruitment.count():
		var before := recruitment.candidates[index]
		var after := restored.candidates[index]
		if after.id != before.id or after.full_name != before.full_name:
			return "round trip lost the identity of candidate %d" % index
		if after.service != before.service or after.role != before.role:
			return "round trip lost the service or role of candidate %d" % index
		if not is_equal_approx(after.skill, before.skill) or after.level != before.level:
			return "round trip lost skill or level of candidate %d" % index
		if not is_equal_approx(after.fatigue, before.fatigue):
			return "round trip lost fatigue of candidate %d" % index
	if restored.candidates[0].equipment != recruitment.candidates[0].equipment:
		return "round trip lost equipment"
	# JSON is how saves persist the pool; the RNG state must survive it too.
	var parsed: Variant = JSON.parse_string(JSON.stringify(saved))
	if not (parsed is Dictionary):
		return "the saved pool should serialise to JSON"
	var from_json := Recruitment.new(_seeded_rng(2))
	from_json.from_dict(parsed)
	recruitment.refresh("ambulance", 2)
	restored.refresh("ambulance", 2)
	from_json.refresh("ambulance", 2)
	for index in recruitment.count():
		if _signature(recruitment.candidates[index]) != _signature(restored.candidates[index]):
			return "the restored RNG should continue the same sequence at %d" % index
		if _signature(recruitment.candidates[index]) != _signature(from_json.candidates[index]):
			return "the JSON-restored RNG should continue the same sequence at %d" % index
	return ""


func test_from_dict_handles_junk() -> String:
	var recruitment := Recruitment.new(_seeded_rng(5))
	recruitment.refresh("police", 2)
	recruitment.from_dict({})
	if recruitment.count() != 0:
		return "an empty dict should clear the pool"
	if recruitment.next_candidate_id != 1:
		return "an empty dict should reset next_candidate_id to 1"
	recruitment.from_dict({
		"next_candidate_id": -5,
		"candidates": ["junk", {"id": 7, "service": "fire"}, {"id": 7, "service": "police"}],
	})
	if recruitment.count() != 1:
		return "duplicate and invalid candidates should be skipped, got %d" % recruitment.count()
	var loaded := recruitment.find_candidate(7)
	if loaded == null or loaded.service != "fire":
		return "the first candidate with an id should win"
	if recruitment.next_candidate_id < 8:
		return "next_candidate_id should stay above every loaded id"
	recruitment.refresh("fire", 1)
	if recruitment.candidates[0].id == 7:
		return "refresh must not reuse a loaded id"
	return ""
