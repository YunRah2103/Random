extends RefCounted


func _seeded_rng(seed_value: int) -> RandomNumberGenerator:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	return rng


func test_seeded_creation_is_deterministic() -> String:
	var first := CrewMember.create(7, "police", _seeded_rng(12345))
	var second := CrewMember.create(7, "police", _seeded_rng(12345))
	if first.id != second.id or first.full_name != second.full_name:
		return "same seed should produce the same identity"
	if first.service != second.service or first.role != second.role:
		return "same seed should produce the same service and role"
	if not is_equal_approx(first.skill, second.skill):
		return "same seed should produce the same skill"
	if first.equipment != second.equipment:
		return "same seed should produce the same equipment"
	if first.fatigue != 0.0 or first.experience != 0.0 or first.level != 1:
		return "a fresh member should start rested at level 1"
	return ""


func test_creation_uses_service_defaults() -> String:
	for service in CrewMember.SERVICES:
		var member := CrewMember.create(1, service, _seeded_rng(99))
		if member.service != service:
			return "member service should be %s, got %s" % [service, member.service]
		var roles: Array = CrewMember.SERVICE_ROLES[service]
		if not roles.has(member.role):
			return "role %s is not valid for %s" % [member.role, service]
		if member.equipment.is_empty():
			return "%s member should start with equipment" % service
		if member.skill < CrewMember.MIN_START_SKILL or member.skill > CrewMember.MAX_START_SKILL:
			return "starting skill %f is outside 35-85" % member.skill
		if member.full_name.is_empty():
			return "member should have a full name"
		if not member.is_available():
			return "a fresh member should be available"
	return ""


func test_effective_skill_drops_with_fatigue() -> String:
	var member := CrewMember.create(1, "ambulance", _seeded_rng(42))
	var fresh := member.effective_skill()
	if not is_equal_approx(fresh, member.skill):
		return "no fatigue should mean no penalty, got %f for skill %f" % [fresh, member.skill]
	member.fatigue = 50.0
	var half := member.effective_skill()
	if half >= fresh:
		return "fatigue should lower the effective skill"
	if not is_equal_approx(half, member.skill * 0.8):
		return "half fatigue should apply a 20%% penalty, got %f" % half
	member.fatigue = 100.0
	var drained := member.effective_skill()
	if not is_equal_approx(drained, member.skill * 0.6):
		return "max fatigue should apply a 40%% penalty, got %f" % drained
	if drained < 0.0 or drained > 100.0:
		return "effective skill should stay in 0..100, got %f" % drained
	member.fatigue = 0.0
	member.skill = 100.0
	if member.effective_skill() > 100.0:
		return "effective skill should cap at 100"
	member.skill = 0.0
	member.fatigue = 100.0
	if member.effective_skill() < 0.0:
		return "effective skill should never be negative"
	return ""


func test_experience_levels_up_and_caps_skill() -> String:
	var member := CrewMember.create(1, "fire", _seeded_rng(7))
	var start_skill := member.skill
	member.add_experience(100.0)
	if member.level != 2:
		return "100 XP should reach level 2, got level %d" % member.level
	if not is_equal_approx(member.skill, minf(100.0, start_skill + 2.0)):
		return "each level should add 2 skill, got %f" % member.skill
	if not is_equal_approx(member.experience, 0.0):
		return "spent XP should be consumed, got %f left" % member.experience
	member.add_experience(150.0)
	if member.level != 2:
		return "150 XP should not reach level 3 (needs 200), got level %d" % member.level
	member.add_experience(50.0)
	if member.level != 3:
		return "reaching the level threshold should level up, got level %d" % member.level
	member.add_experience(100000.0)
	if not is_equal_approx(member.skill, 100.0):
		return "skill should cap at 100 after many levels, got %f" % member.skill
	if member.level <= 3:
		return "a large XP grant should raise the level, got %d" % member.level
	if member.experience >= CrewMember.XP_PER_LEVEL * member.level:
		return "leftover XP should stay below the next threshold"
	var level_before := member.level
	member.add_experience(-50.0)
	if member.level != level_before:
		return "negative XP should be ignored"
	return ""


func test_work_and_rest_clamp_fatigue() -> String:
	var member := CrewMember.create(1, "police", _seeded_rng(3))
	member.work(10.0)
	if member.fatigue <= 0.0:
		return "working should raise fatigue"
	var raised := member.fatigue
	member.rest(5.0)
	if member.fatigue >= raised:
		return "resting should lower fatigue"
	member.work(1000.0)
	if not is_equal_approx(member.fatigue, 100.0):
		return "work should clamp fatigue at 100, got %f" % member.fatigue
	if member.is_available():
		return "a member at max fatigue should be unavailable"
	member.rest(1000.0)
	if not is_equal_approx(member.fatigue, 0.0):
		return "rest should clamp fatigue at 0, got %f" % member.fatigue
	if not member.is_available():
		return "a rested member should be available"
	member.fatigue = 42.0
	member.work(-5.0)
	member.rest(0.0)
	if not is_equal_approx(member.fatigue, 42.0):
		return "zero or negative minutes should not change fatigue"
	member.fatigue = 89.5
	if not member.is_available():
		return "fatigue below 90 should be available"
	member.fatigue = 90.0
	if member.is_available():
		return "fatigue at 90 should be unavailable"
	return ""


func test_status_label() -> String:
	var member := CrewMember.create(1, "police", _seeded_rng(5))
	var expected := "%s - %d%%" % [member.role, roundi(member.skill)]
	if member.status_label() != expected:
		return "expected '%s', got '%s'" % [expected, member.status_label()]
	member.fatigue = 100.0
	var drained := "%s - %d%%" % [member.role, roundi(member.skill * 0.6)]
	if member.status_label() != drained:
		return "max fatigue label should use the effective skill, got '%s'" % member.status_label()
	return ""


func test_roster_unique_ids_and_service() -> String:
	var members := CrewMember.roster(6, "fire", _seeded_rng(2024), 100)
	if members.size() != 6:
		return "roster of 6 should have 6 members, got %d" % members.size()
	var seen: Dictionary = {}
	var roles: Array = CrewMember.SERVICE_ROLES["fire"]
	for member in members:
		if member.service != "fire":
			return "roster member has service %s" % member.service
		if seen.has(member.id):
			return "duplicate roster id %d" % member.id
		seen[member.id] = true
		if not roles.has(member.role):
			return "roster role %s is not a fire role" % member.role
	if not seen.has(100) or not seen.has(105):
		return "roster ids should run from first_id to first_id + count - 1"
	if not CrewMember.roster(0, "police", _seeded_rng(1)).is_empty():
		return "an empty roster request should return an empty array"
	var repeated := CrewMember.roster(3, "ambulance", _seeded_rng(77), 5)
	var repeated_again := CrewMember.roster(3, "ambulance", _seeded_rng(77), 5)
	if repeated.size() != repeated_again.size():
		return "seeded rosters should have equal sizes"
	for index in repeated.size():
		if repeated[index].full_name != repeated_again[index].full_name:
			return "seeded rosters should be deterministic"
		if repeated[index].id != repeated_again[index].id:
			return "seeded roster ids should match"
	return ""


func test_dict_round_trip() -> String:
	var member := CrewMember.create(9, "ambulance", _seeded_rng(77))
	member.fatigue = 37.5
	member.add_experience(140.0)
	member.equipment.append("splint")
	var restored := CrewMember.from_dict(member.to_dict())
	if restored.id != member.id or restored.full_name != member.full_name:
		return "round trip lost the identity"
	if restored.service != member.service or restored.role != member.role:
		return "round trip lost the service or role"
	if not is_equal_approx(restored.skill, member.skill):
		return "round trip lost the skill"
	if restored.equipment != member.equipment:
		return "round trip lost the equipment"
	if not is_equal_approx(restored.fatigue, member.fatigue):
		return "round trip lost the fatigue"
	if not is_equal_approx(restored.experience, member.experience):
		return "round trip lost the experience"
	if restored.level != member.level:
		return "round trip lost the level"
	restored.equipment.append("bandage")
	if member.equipment.has("bandage"):
		return "round trip should not share the equipment array"
	return ""
