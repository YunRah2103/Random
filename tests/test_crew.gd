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
	if not is_equal_approx(first.stamina, second.stamina):
		return "same seed should produce the same stamina"
	if not is_equal_approx(first.resilience, second.resilience):
		return "same seed should produce the same resilience"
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
	# Exact penalties below assume no resilience relief.
	member.resilience = CrewMember.MIN_RESILIENCE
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
	# Exact penalties below assume no resilience relief.
	member.resilience = CrewMember.MIN_RESILIENCE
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


func test_traits_are_in_range_and_deterministic() -> String:
	var first := CrewMember.create(3, "fire", _seeded_rng(808))
	var second := CrewMember.create(3, "fire", _seeded_rng(808))
	if first.stamina < CrewMember.MIN_STAMINA or first.stamina > CrewMember.MAX_STAMINA:
		return "stamina %f is outside 0.7-1.3" % first.stamina
	if first.resilience < CrewMember.MIN_RESILIENCE or first.resilience > CrewMember.MAX_RESILIENCE:
		return "resilience %f is outside 0.8-1.2" % first.resilience
	if not is_equal_approx(first.stamina, second.stamina):
		return "same seed should produce the same stamina"
	if not is_equal_approx(first.resilience, second.resilience):
		return "same seed should produce the same resilience"
	var other := CrewMember.create(3, "fire", _seeded_rng(809))
	if is_equal_approx(first.stamina, other.stamina) and is_equal_approx(first.resilience, other.resilience):
		return "a different seed should change the generated traits"
	return ""


func test_create_draws_traits_after_existing_draws() -> String:
	var member := CrewMember.create(1, "fire", _seeded_rng(4242))
	var replay := _seeded_rng(4242)
	var first_name := CrewMember.FIRST_NAMES[replay.randi_range(0, CrewMember.FIRST_NAMES.size() - 1)]
	var last_name := CrewMember.LAST_NAMES[replay.randi_range(0, CrewMember.LAST_NAMES.size() - 1)]
	var roles: Array = CrewMember.SERVICE_ROLES["fire"]
	var role := str(roles[replay.randi_range(0, roles.size() - 1)])
	var skill := replay.randf_range(CrewMember.MIN_START_SKILL, CrewMember.MAX_START_SKILL)
	var stamina := replay.randf_range(CrewMember.MIN_STAMINA, CrewMember.MAX_STAMINA)
	var resilience := replay.randf_range(CrewMember.MIN_RESILIENCE, CrewMember.MAX_RESILIENCE)
	if member.full_name != "%s %s" % [first_name, last_name]:
		return "create should keep drawing the name first"
	if member.role != role:
		return "create should keep drawing the role before the traits"
	if not is_equal_approx(member.skill, skill):
		return "create should keep drawing skill before the traits"
	if not is_equal_approx(member.stamina, stamina):
		return "stamina should be drawn right after skill"
	if not is_equal_approx(member.resilience, resilience):
		return "resilience should be drawn right after stamina"
	return ""


func test_apply_duty_raises_fatigue_faster_for_low_stamina() -> String:
	var weak := CrewMember.create(1, "police", _seeded_rng(11))
	var strong := CrewMember.create(2, "police", _seeded_rng(11))
	weak.stamina = CrewMember.MIN_STAMINA
	strong.stamina = CrewMember.MAX_STAMINA
	weak.resilience = CrewMember.MIN_RESILIENCE
	strong.resilience = CrewMember.MIN_RESILIENCE
	weak.apply_duty(30.0, CrewMember.DUTY_INTENSITY_ON_SCENE)
	strong.apply_duty(30.0, CrewMember.DUTY_INTENSITY_ON_SCENE)
	if weak.fatigue <= strong.fatigue:
		return "low stamina should tire faster (%f vs %f)" % [weak.fatigue, strong.fatigue]
	var before := weak.fatigue
	weak.apply_duty(10.0, CrewMember.DUTY_INTENSITY_TRANSPORT)
	var transport_gain := weak.fatigue - before
	before = weak.fatigue
	weak.apply_duty(10.0, CrewMember.DUTY_INTENSITY_PATROL)
	if weak.fatigue - before >= transport_gain:
		return "transporting should be more tiring than patrolling"
	var brittle := CrewMember.create(3, "police", _seeded_rng(11))
	var sturdy := CrewMember.create(4, "police", _seeded_rng(11))
	brittle.stamina = 1.0
	sturdy.stamina = 1.0
	brittle.resilience = CrewMember.MIN_RESILIENCE
	sturdy.resilience = CrewMember.MAX_RESILIENCE
	brittle.apply_duty(20.0, CrewMember.DUTY_INTENSITY_ON_SCENE)
	sturdy.apply_duty(20.0, CrewMember.DUTY_INTENSITY_ON_SCENE)
	if sturdy.fatigue >= brittle.fatigue:
		return "higher resilience should slow fatigue gain"
	return ""


func test_apply_duty_clamps_and_ignores_invalid_input() -> String:
	var member := CrewMember.create(1, "fire", _seeded_rng(14))
	member.apply_duty(10000.0, CrewMember.DUTY_INTENSITY_TRANSPORT)
	if not is_equal_approx(member.fatigue, CrewMember.MAX_FATIGUE):
		return "duty should clamp fatigue at 100, got %f" % member.fatigue
	member.fatigue = 20.0
	member.apply_duty(0.0, 1.0)
	member.apply_duty(-5.0, 1.0)
	member.apply_duty(5.0, 0.0)
	if not is_equal_approx(member.fatigue, 20.0):
		return "zero or negative duty should not change fatigue"
	return ""


func test_recover_lowers_fatigue() -> String:
	var member := CrewMember.create(1, "ambulance", _seeded_rng(12))
	member.apply_duty(60.0, CrewMember.DUTY_INTENSITY_ON_SCENE)
	if member.fatigue <= 0.0:
		return "duty should raise fatigue"
	var tired := member.fatigue
	member.recover(15.0)
	if member.fatigue >= tired:
		return "recovery should lower fatigue"
	var after := member.fatigue
	member.recover(-5.0)
	if not is_equal_approx(member.fatigue, after):
		return "negative recovery should be ignored"
	member.recover(10000.0)
	if not is_equal_approx(member.fatigue, 0.0):
		return "recovery should clamp fatigue at 0, got %f" % member.fatigue
	var fast := CrewMember.create(2, "ambulance", _seeded_rng(12))
	var slow := CrewMember.create(3, "ambulance", _seeded_rng(12))
	fast.stamina = CrewMember.MAX_STAMINA
	slow.stamina = CrewMember.MIN_STAMINA
	fast.fatigue = 80.0
	slow.fatigue = 80.0
	fast.recover(10.0)
	slow.recover(10.0)
	if fast.fatigue >= slow.fatigue:
		return "higher stamina should recover faster"
	return ""


func test_fatigue_bands_at_boundaries() -> String:
	var member := CrewMember.create(1, "police", _seeded_rng(13))
	var cases := {
		0.0: "fresh",
		29.9: "fresh",
		30.0: "tired",
		64.9: "tired",
		65.0: "exhausted",
		100.0: "exhausted",
	}
	for value in cases:
		member.fatigue = float(value)
		if member.fatigue_band() != str(cases[value]):
			return "fatigue %f should be '%s', got '%s'" % [float(value), cases[value], member.fatigue_band()]
	member.fatigue = 40.0
	var detail := member.status_detail()
	if not detail.contains(member.role) or not detail.contains("tired"):
		return "status detail should combine role and band, got '%s'" % detail
	if not detail.contains(str(roundi(member.effective_skill()))):
		return "status detail should include the effective skill, got '%s'" % detail
	return ""


func test_effective_skill_reflects_individual_fatigue() -> String:
	var rested := CrewMember.create(1, "fire", _seeded_rng(21))
	var tired := CrewMember.create(2, "fire", _seeded_rng(21))
	rested.skill = 80.0
	tired.skill = 80.0
	rested.resilience = CrewMember.MIN_RESILIENCE
	tired.resilience = CrewMember.MIN_RESILIENCE
	if not is_equal_approx(rested.effective_skill(), 80.0):
		return "no fatigue should mean no penalty, got %f" % rested.effective_skill()
	tired.fatigue = 70.0
	if tired.effective_skill() >= rested.effective_skill():
		return "the tired member should have a lower effective skill"
	var resilient := CrewMember.create(3, "fire", _seeded_rng(21))
	resilient.skill = 80.0
	resilient.fatigue = 70.0
	resilient.resilience = CrewMember.MAX_RESILIENCE
	if resilient.effective_skill() <= tired.effective_skill():
		return "higher resilience should soften the fatigue penalty"
	return ""


func test_dict_round_trip_keeps_traits() -> String:
	var member := CrewMember.create(4, "police", _seeded_rng(31))
	member.stamina = 0.85
	member.resilience = 1.15
	var restored := CrewMember.from_dict(member.to_dict())
	if not is_equal_approx(restored.stamina, member.stamina):
		return "round trip lost stamina"
	if not is_equal_approx(restored.resilience, member.resilience):
		return "round trip lost resilience"
	var clamped := CrewMember.from_dict({"stamina": 99.0, "resilience": -5.0})
	if not is_equal_approx(clamped.stamina, CrewMember.MAX_STAMINA):
		return "stamina should clamp to the maximum"
	if not is_equal_approx(clamped.resilience, CrewMember.MIN_RESILIENCE):
		return "resilience should clamp to the minimum"
	var defaulted := CrewMember.from_dict({})
	if not is_equal_approx(defaulted.stamina, 1.0) or not is_equal_approx(defaulted.resilience, 1.0):
		return "missing traits should default to neutral 1.0"
	return ""
