extends RefCounted

const MAX_MUTATORS := [3, 3, 3, 3, 4, 4]
const BUDGETS := [Vector2i(4, 6), Vector2i(7, 8), Vector2i(9, 10), Vector2i(11, 13), Vector2i(14, 17), Vector2i(18, 21)]
# Pressure ratings measure extra enemy output, objective exposure and defender workload.
# Temple exposure counts twice because losing the temple ends the match immediately.
const CATALOG := {
	"fleet_claws": {"name": "Fleet Claws", "detail": "Raiders move 30% faster.", "pressure": Vector3i(1, 0, 0)},
	"rapid_salvos": {"name": "Rapid Salvos", "detail": "Raider weapon cooldowns are 25% shorter.", "pressure": Vector3i(2, 0, 0)},
	"spiked_shells": {"name": "Spiked Shells", "detail": "Raiders gain 2 armor.", "pressure": Vector3i(2, 0, 0)},
	"fractured_deposits": {"name": "Fractured Deposits", "detail": "Returning workers bank 25% less crystal.", "pressure": Vector3i(0, 0, 3)},
	"deeper_nests": {"name": "Deeper Nests", "detail": "Main raid columns get 25% more bodies.", "pressure": Vector3i(3, 0, 0)},
	"shroud_carapace": {"name": "Shroud Carapace", "detail": "Raiders have 35% more health.", "pressure": Vector3i(3, 0, 1)},
	"seismic_rams": {"name": "Seismic Rams", "detail": "Raiders deal 60% more damage to the temple.", "pressure": Vector3i(0, 2, 0)},
	"twin_sieges": {"name": "Twin Sieges", "detail": "Siege waves bring a second attacking battery.", "pressure": Vector3i(1, 2, 0)},
	"underpass": {"name": "Underpass", "detail": "Starting at wave 3, raiders breach the rear approach.", "pressure": Vector3i(1, 1, 2)},
	"living_carapace": {"name": "Living Carapace", "detail": "Raider attacks restore health equal to half their damage.", "pressure": Vector3i(4, 0, 2)},
}

# Combined time-to-kill or objective pressure is stronger than the individual effects.
const SYNERGIES := {
	"deeper_nests": {"shroud_carapace": 1, "underpass": 1},
	"fleet_claws": {"underpass": 1},
	"living_carapace": {"rapid_salvos": 1, "shroud_carapace": 1},
	"seismic_rams": {"twin_sieges": 2, "underpass": 1},
	"shroud_carapace": {"spiked_shells": 1},
}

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
