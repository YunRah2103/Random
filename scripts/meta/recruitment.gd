class_name Recruitment
extends RefCounted
## Hiring pool for new personnel.
##
## Holds a small set of generated CrewMember candidates, prices a hire and
## serialises the pool. Everything random is driven by an injected
## RandomNumberGenerator, so a seeded run always offers the same candidates.
## The pool is pure data (no scene tree) and belongs to the meta layer; the
## Simulation can own one instance and hand candidates to units.

## Seed used when no generator is injected, so `Recruitment.new()` is
## deterministic across runs. Pass a seeded RNG for a different pool.
const DEFAULT_SEED := 1120
const DEFAULT_POOL_SIZE := 3
## Fee of a level 1 candidate with 50 effective skill.
const BASE_HIRING_FEE := 400
## Fee premium per effective skill point above SKILL_PREMIUM_THRESHOLD.
const SKILL_PREMIUM_PER_POINT := 25
const SKILL_PREMIUM_THRESHOLD := 50.0
## Fee premium per experience level above 1.
const LEVEL_PREMIUM := 150
## Fees are rounded to this many currency units.
const FEE_ROUNDING := 10

## Candidates currently on offer.
var candidates: Array[CrewMember] = []
var rng: RandomNumberGenerator
## Id handed to the next generated candidate; it only ever grows, so ids stay
## unique across refreshes.
var next_candidate_id: int = 1


func _init(p_rng: RandomNumberGenerator = null) -> void:
	if p_rng == null:
		rng = RandomNumberGenerator.new()
		rng.seed = DEFAULT_SEED
	else:
		rng = p_rng


## Replaces the pool with `count` fresh candidates for `service`.
## Ids keep counting up from `next_candidate_id`, so they never repeat after a
## refresh. Unknown services fall back to police (see CrewMember.create).
func refresh(service: String, count: int = DEFAULT_POOL_SIZE) -> void:
	candidates.clear()
	var amount := maxi(0, count)
	for index in amount:
		candidates.append(CrewMember.create(next_candidate_id + index, service, rng))
	next_candidate_id += amount


## Price of hiring `member`: base fee plus a premium for effective skill above
## 50 and for levels above 1, rounded to 10. Returns 0 for a null member.
func hiring_fee(member: CrewMember) -> int:
	if member == null:
		return 0
	var skill_premium := maxf(0.0, member.effective_skill() - SKILL_PREMIUM_THRESHOLD) * float(SKILL_PREMIUM_PER_POINT)
	var level_premium := float(maxi(0, member.level - 1) * LEVEL_PREMIUM)
	var raw_fee := float(BASE_HIRING_FEE) + skill_premium + level_premium
	return maxi(FEE_ROUNDING, roundi(raw_fee / float(FEE_ROUNDING)) * FEE_ROUNDING)


## Candidate with `id`, or null when the pool has no such member.
func find_candidate(id: int) -> CrewMember:
	for candidate in candidates:
		if candidate.id == id:
			return candidate
	return null


## Removes and returns the candidate with `id`, or null when missing.
func take_candidate(id: int) -> CrewMember:
	for index in candidates.size():
		if candidates[index].id == id:
			var removed: CrewMember = candidates.pop_at(index)
			return removed
	return null


func candidate_ids() -> Array[int]:
	var ids: Array[int] = []
	for candidate in candidates:
		ids.append(candidate.id)
	return ids


func count() -> int:
	return candidates.size()


## Candidates offering `service`, in pool order.
func candidates_for(service: String) -> Array[CrewMember]:
	var filtered: Array[CrewMember] = []
	for candidate in candidates:
		if candidate.service == service:
			filtered.append(candidate)
	return filtered


## Serialises the pool. The RNG state is stored as a decimal string because a
## 64-bit state does not fit JSON's safe integer range; `from_dict` converts it
## back exactly, so the next refresh continues the same sequence even after a
## save/load through JSON.
func to_dict() -> Dictionary:
	var candidate_data: Array = []
	for candidate in candidates:
		candidate_data.append(candidate.to_dict())
	return {
		"next_candidate_id": next_candidate_id,
		"rng_state": str(rng.state),
		"candidates": candidate_data,
	}


## Restores a pool saved by `to_dict`. Invalid entries and duplicate ids are
## skipped, and `next_candidate_id` is kept above every loaded candidate id so
## refreshed candidates can never collide with loaded ones. Without a saved RNG
## state the generator is reseeded with DEFAULT_SEED.
func from_dict(data: Dictionary) -> void:
	candidates.clear()
	var raw_candidates: Variant = data.get("candidates", [])
	if raw_candidates is Array:
		for raw in raw_candidates:
			if not (raw is Dictionary):
				continue
			var member := CrewMember.from_dict(raw)
			if find_candidate(member.id) != null:
				continue
			candidates.append(member)
	next_candidate_id = maxi(1, int(data.get("next_candidate_id", 1)))
	for candidate in candidates:
		next_candidate_id = maxi(next_candidate_id, candidate.id + 1)
	if data.has("rng_state"):
		rng.state = int(data["rng_state"])
	else:
		rng.seed = DEFAULT_SEED
