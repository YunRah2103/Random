class_name CrewMember
extends RefCounted
## One person staffing an emergency unit. Pure simulation state, no scene tree.
##
## A member has a service-specific role and starting kit, a skill that grows with
## experience levels and an effective skill reduced by fatigue. Rosters are built
## from an injected RandomNumberGenerator so seeded runs stay deterministic.

const SERVICES: Array[String] = ["police", "fire", "ambulance"]

const MAX_SKILL := 100.0
const MAX_FATIGUE := 100.0
## At 100 fatigue a member works at 60% of their skill (40% penalty).
const MAX_FATIGUE_SKILL_PENALTY := 0.4
## Skill gained per level; each level costs `XP_PER_LEVEL * level` experience.
const SKILL_PER_LEVEL := 2.0
const XP_PER_LEVEL := 100.0
const WORK_FATIGUE_PER_MINUTE := 0.5
const REST_RECOVERY_PER_MINUTE := 1.5
## Members at or above this fatigue are unavailable for dispatch.
const AVAILABILITY_FATIGUE_LIMIT := 90.0
const MIN_START_SKILL := 35.0
const MAX_START_SKILL := 85.0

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
var equipment: Array[String] = []
var fatigue: float = 0.0
var experience: float = 0.0
var level: int = 1


## Builds a fresh member for a service. The RNG is consumed in a fixed order
## (first name, last name, role, skill) so a seeded RNG always yields the same member.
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
	for item in SERVICE_EQUIPMENT[member.service]:
		member.equipment.append(str(item))
	member.fatigue = 0.0
	member.experience = 0.0
	member.level = 1
	return member


## Skill after the fatigue penalty, always in 0..100.
func effective_skill() -> float:
	var fatigue_ratio := clampf(fatigue, 0.0, MAX_FATIGUE) / MAX_FATIGUE
	var penalty := MAX_FATIGUE_SKILL_PENALTY * fatigue_ratio
	return clampf(skill * (1.0 - penalty), 0.0, MAX_SKILL)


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


## Working builds fatigue, clamped to 0..100.
func work(minutes: float) -> void:
	if minutes <= 0.0:
		return
	fatigue = clampf(fatigue + WORK_FATIGUE_PER_MINUTE * minutes, 0.0, MAX_FATIGUE)


## Resting recovers fatigue, clamped to 0..100.
func rest(minutes: float) -> void:
	if minutes <= 0.0:
		return
	fatigue = clampf(fatigue - REST_RECOVERY_PER_MINUTE * minutes, 0.0, MAX_FATIGUE)


## Short human-readable summary, e.g. "Officer - 62%".
func status_label() -> String:
	return "%s - %d%%" % [role, roundi(effective_skill())]


func is_available() -> bool:
	return fatigue < AVAILABILITY_FATIGUE_LIMIT


func to_dict() -> Dictionary:
	return {
		"id": id,
		"full_name": full_name,
		"service": service,
		"role": role,
		"skill": skill,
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
