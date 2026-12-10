class_name CrewMember
extends RefCounted
## One person staffing an emergency unit. Pure simulation state, no scene tree.
##
## A member has a service-specific role and starting kit, a skill that grows with
## experience levels and an effective skill reduced by fatigue. Fatigue is tracked
## per member: stamina decides how quickly duty tires a member and how fast rest
## recovers them, while resilience slows fatigue gain and softens the skill
## penalty. Rosters are built from an injected RandomNumberGenerator so seeded
## runs stay deterministic.

const SERVICES: Array[String] = ["police", "fire", "ambulance"]

const MAX_SKILL := 100.0
const MAX_FATIGUE := 100.0
## At 100 fatigue a member works at 60% of their skill (40% penalty).
const MAX_FATIGUE_SKILL_PENALTY := 0.4
## Resilience can soften at most this share of the fatigue skill penalty.
const MAX_RESILIENCE_PENALTY_RELIEF := 0.1
## Skill gained per level; each level costs `XP_PER_LEVEL * level` experience.
const SKILL_PER_LEVEL := 2.0
const XP_PER_LEVEL := 100.0
## Base fatigue per minute of full-intensity duty, before stamina/resilience.
const WORK_FATIGUE_PER_MINUTE := 0.5
## Base fatigue recovered per minute of rest, before stamina.
const REST_RECOVERY_PER_MINUTE := 1.5
## Members at or above this fatigue are unavailable for dispatch.
const AVAILABILITY_FATIGUE_LIMIT := 90.0
const MIN_START_SKILL := 35.0
const MAX_START_SKILL := 85.0

## Per-member trait ranges. Stamina scales fatigue gain down and recovery up;
## resilience scales fatigue gain down and softens the fatigue skill penalty.
const MIN_STAMINA := 0.7
const MAX_STAMINA := 1.3
const MIN_RESILIENCE := 0.8
const MAX_RESILIENCE := 1.2

## Duty intensities passed to `apply_duty`.
const DUTY_INTENSITY_PATROL := 0.5
const DUTY_INTENSITY_ON_SCENE := 1.0
const DUTY_INTENSITY_TRANSPORT := 1.2

## `fatigue_band` boundaries: fresh below 30, tired below 65, exhausted after.
const FRESH_BAND_LIMIT := 30.0
const TIRED_BAND_LIMIT := 65.0

const FIRST_NAMES: Array[String] = [
	"Alex", "Jordan", "Maya", "Sam", "Nora",
	"Diego", "Priya", "Tom", "Ines", "Kai",
]

const LAST_NAMES: Array[String] = [
	"Berger", "Costa", "Fischer", "Haddad", "Ivanov",
	"Klein", "Moreau", "Novak", "Rossi", "Weber",
]

const SERVICE_ROLES := {
	"police": ["Officer", "Sergeant", "Detective"],
	"fire": ["Firefighter", "Engineer", "Lieutenant"],
	"ambulance": ["EMT", "Paramedic", "Nurse"],
}

const SERVICE_EQUIPMENT := {
	"police": ["radio", "handcuffs", "first_aid"],
	"fire": ["radio", "hose", "breathing_apparatus"],
	"ambulance": ["radio", "stretcher", "defibrillator"],
}

var id: int = 0
var full_name: String = ""
var service: String = "police"
var role: String = ""
var skill: float = 50.0
var stamina: float = 1.0
var resilience: float = 1.0
var equipment: Array[String] = []
var fatigue: float = 0.0
var experience: float = 0.0
var level: int = 1


## Builds a fresh member for a service. The RNG is consumed in a fixed order
## (first name, last name, role, skill, stamina, resilience) so a seeded RNG
## always yields the same member.
static func create(id: int, service: String, rng: RandomNumberGenerator) -> CrewMember:
	var member := CrewMember.new()
	member.id = id
	member.service = _normalized_service(service)
	var generator := rng
	if generator == null:
		generator = RandomNumberGenerator.new()
		generator.randomize()
	member.full_name = "%s %s" % [
		FIRST_NAMES[generator.randi_range(0, FIRST_NAMES.size() - 1)],
		LAST_NAMES[generator.randi_range(0, LAST_NAMES.size() - 1)],
	]
	var roles: Array = SERVICE_ROLES[member.service]
	member.role = str(roles[generator.randi_range(0, roles.size() - 1)])
	member.skill = generator.randf_range(MIN_START_SKILL, MAX_START_SKILL)
	# New draws go after every pre-existing draw so seeded members keep their
	# original identity, role and skill.
	member.stamina = generator.randf_range(MIN_STAMINA, MAX_STAMINA)
	member.resilience = generator.randf_range(MIN_RESILIENCE, MAX_RESILIENCE)
	for item in SERVICE_EQUIPMENT[member.service]:
		member.equipment.append(str(item))
	member.fatigue = 0.0
	member.experience = 0.0
	member.level = 1
	return member


## Skill after the fatigue penalty, always in 0..100. Resilience softens the
## penalty by up to `MAX_RESILIENCE_PENALTY_RELIEF`: none at `MIN_RESILIENCE`,
## the full relief at `MAX_RESILIENCE`.
func effective_skill() -> float:
	var fatigue_ratio := clampf(fatigue, 0.0, MAX_FATIGUE) / MAX_FATIGUE
	var resilience_ratio := clampf(
		(resilience - MIN_RESILIENCE) / (MAX_RESILIENCE - MIN_RESILIENCE), 0.0, 1.0)
	var relief := MAX_RESILIENCE_PENALTY_RELIEF * resilience_ratio
	var penalty := MAX_FATIGUE_SKILL_PENALTY * fatigue_ratio * (1.0 - relief)
	return clampf(skill * (1.0 - penalty), 0.0, MAX_SKILL)


## Adds the fatigue of `minutes` of duty at `intensity` (see `DUTY_INTENSITY_*`).
## The gain is divided by stamina and scaled down by resilience, so sturdy
## members tire more slowly. Clamped to 0..100.
func apply_duty(minutes: float, intensity: float) -> void:
	if minutes <= 0.0 or intensity <= 0.0 or not is_finite(minutes) or not is_finite(intensity):
		return
	var stamina_factor := clampf(stamina, MIN_STAMINA, MAX_STAMINA)
	var resilience_factor := clampf(resilience, MIN_RESILIENCE, MAX_RESILIENCE)
	var gain := minutes * intensity * WORK_FATIGUE_PER_MINUTE / stamina_factor / resilience_factor
	fatigue = clampf(fatigue + gain, 0.0, MAX_FATIGUE)


## Removes the fatigue recovered by `minutes` of rest. Stamina scales recovery,
## so a high-stamina member bounces back faster. Clamped to 0..100.
func recover(minutes: float) -> void:
	if minutes <= 0.0 or not is_finite(minutes):
		return
	var stamina_factor := clampf(stamina, MIN_STAMINA, MAX_STAMINA)
	fatigue = clampf(fatigue - minutes * REST_RECOVERY_PER_MINUTE * stamina_factor, 0.0, MAX_FATIGUE)


## Coarse fatigue band: "fresh" below 30, "tired" below 65, else "exhausted".
func fatigue_band() -> String:
	if fatigue < FRESH_BAND_LIMIT:
		return "fresh"
	if fatigue < TIRED_BAND_LIMIT:
		return "tired"
	return "exhausted"


## Adds XP and applies every level reached: +2 skill per level, capped at 100.
func add_experience(amount: float) -> void:
	if amount <= 0.0 or not is_finite(amount):
		return
	experience += amount
	var threshold := XP_PER_LEVEL * maxi(1, level)
	while experience >= threshold:
		experience -= threshold
		level += 1
		skill = minf(MAX_SKILL, skill + SKILL_PER_LEVEL)
		threshold = XP_PER_LEVEL * maxi(1, level)


## Legacy helper: a full-intensity shift. Prefer `apply_duty` with an explicit intensity.
func work(minutes: float) -> void:
	apply_duty(minutes, DUTY_INTENSITY_ON_SCENE)


## Legacy helper: passive recovery. Prefer `recover`.
func rest(minutes: float) -> void:
	recover(minutes)


## Short human-readable summary, e.g. "Officer - 62%".
func status_label() -> String:
	return "%s - %d%%" % [role, roundi(effective_skill())]


## Detailed summary with the fatigue band, e.g. "Officer - tired - 62%".
func status_detail() -> String:
	return "%s - %s - %d%%" % [role, fatigue_band(), roundi(effective_skill())]


func is_available() -> bool:
	return fatigue < AVAILABILITY_FATIGUE_LIMIT


func to_dict() -> Dictionary:
	return {
		"id": id,
		"full_name": full_name,
		"service": service,
		"role": role,
		"skill": skill,
		"stamina": stamina,
		"resilience": resilience,
		"equipment": equipment.duplicate(),
		"fatigue": fatigue,
		"experience": experience,
		"level": level,
	}


static func from_dict(data: Dictionary) -> CrewMember:
	var member := CrewMember.new()
	member.id = int(data.get("id", 0))
	member.full_name = str(data.get("full_name", ""))
	member.service = _normalized_service(str(data.get("service", "police")))
	member.role = str(data.get("role", ""))
	if member.role.is_empty():
		var roles: Array = SERVICE_ROLES[member.service]
		member.role = str(roles[0])
	member.skill = clampf(float(data.get("skill", 50.0)), 0.0, MAX_SKILL)
	member.stamina = clampf(float(data.get("stamina", 1.0)), MIN_STAMINA, MAX_STAMINA)
	member.resilience = clampf(float(data.get("resilience", 1.0)), MIN_RESILIENCE, MAX_RESILIENCE)
	if data.has("equipment"):
		member.equipment.clear()
		for item in data["equipment"]:
			member.equipment.append(str(item))
	member.fatigue = clampf(float(data.get("fatigue", 0.0)), 0.0, MAX_FATIGUE)
	member.experience = maxf(0.0, float(data.get("experience", 0.0)))
	member.level = maxi(1, int(data.get("level", 1)))
	return member


## Builds `count` members for one service with unique sequential ids.
static func roster(count: int, service: String, rng: RandomNumberGenerator, first_id: int = 1) -> Array[CrewMember]:
	var members: Array[CrewMember] = []
	for index in maxi(0, count):
		members.append(create(first_id + index, service, rng))
	return members


static func _normalized_service(service: String) -> String:
	return service if SERVICES.has(service) else "police"
