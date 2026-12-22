extends RefCounted

const ConfigGraph = preload("res://scripts/engine/RTSConfigGraph.gd")
static var _catalog := ConfigGraph.load_tables(preload("res://config/coop-mutators.json"))
static var MAX_MUTATORS: Array = _catalog["MAX_MUTATORS"]
static var BUDGETS: Array = _catalog["BUDGETS"]
static var CATALOG: Dictionary = ConfigGraph.load_records(
	preload("res://config/coop-mutator-definitions.json"), "RTSCoopMutator", false)
static var SYNERGIES: Dictionary = _catalog["SYNERGIES"]

# Pressure ratings measure extra enemy output, objective exposure and defender workload.
# Temple exposure counts twice because losing the temple ends the match immediately.

# Combined time-to-kill or objective pressure is stronger than the individual effects.

static func rating(id: String) -> int:
	var pressure: Vector3i = CATALOG[id].pressure
	return pressure.x + 2 * pressure.y + pressure.z

static func score(ids: Array) -> int:
	var points := 0
	for id in ids:
		points += rating(id)
		for partner in SYNERGIES.get(id, {}):
			if partner in ids:
				points += SYNERGIES[id][partner]
	return points

static func roll(intensity: int, seed_value: int) -> Dictionary:
	var bracket: Vector2i = BUDGETS[intensity - 1]
	var max_count: int = MAX_MUTATORS[intensity - 1]
	var ids := CATALOG.keys()
	ids.sort()
	var by_count: Dictionary = {}
	for mask in range(1, 1 << ids.size()):
		var combination: Array = []
		for index in ids.size():
			if mask & (1 << index):
				combination.append(ids[index])
		var count := combination.size()
		if count < 2 or count > max_count:
			continue
		var points := score(combination)
		if points < bracket.x or points > bracket.y:
			continue
		if not by_count.has(count):
			by_count[count] = []
		by_count[count].append({"ids": combination, "score": points})
	if by_count.is_empty():
		return {}
	# Choose the number of mutators first so three- and four-effect sets do not
	# dominate simply because there are more combinations of that size.
	var weighted_counts: Array[int] = []
	var weights := {2: 6, 3: 3, 4: 1}
	for count in range(2, max_count + 1):
		if by_count.has(count):
			for _slot in weights[count]:
				weighted_counts.append(count)
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value ^ 0x6B19C7
	var bucket: Array = by_count[weighted_counts[rng.randi_range(0, weighted_counts.size() - 1)]]
	var picked: Dictionary = bucket[rng.randi_range(0, bucket.size() - 1)]
	var details: Array = []
	for id in picked.ids:
		var entry: Dictionary = CATALOG[id]
		details.append({"id": id, "name": entry.name, "detail": entry.detail, "rating": rating(id)})
	return {"mutators": details, "score": picked.score}
