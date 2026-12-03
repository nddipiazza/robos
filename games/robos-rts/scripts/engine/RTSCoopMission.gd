extends RefCounted

const Mutators = preload("res://scripts/engine/RTSCoopMutators.gd")
const TEMPLE_TYPE := "lantern_temple"
const RAIDERS := 3
const DIFFICULTIES := {
	"easy": {"count": 0.55, "health": 0.80, "damage": 0.65, "temple_hp": 2800, "interval": 45},
	"medium": {"count": 0.85, "health": 1.0, "damage": 0.9, "temple_hp": 1900, "interval": 42},
	"hard": {"count": 1.0, "health": 1.08, "damage": 1.0, "temple_hp": 1650, "interval": 39},
	"brutal": {"count": 1.16, "health": 1.18, "damage": 1.10, "temple_hp": 1450, "interval": 36},
}
const LANES := {
	"West": {"entry": Vector2(11, 48), "battery": Vector2(41, 43), "formation": Vector2(0, 1)},
	"East": {"entry": Vector2(149, 48), "battery": Vector2(119, 43), "formation": Vector2(0, -1)},
	"North": {"entry": Vector2(80, 10), "battery": Vector2(92, 24), "formation": Vector2(1, 0)},
	"Rear": {"entry": Vector2(80, 91), "formation": Vector2(1, 0)},
}
const WAVES := [
	{"lanes": ["West"], "skitterling": 8},
	{"lanes": ["East"], "skitterling": 8, "bile_crawler": 2},
	{"lanes": ["North"], "skitterling": 10, "bile_crawler": 4},
	{"lanes": ["West", "East"], "skitterling": 14, "bile_crawler": 6, "siege": "West"},
	{"lanes": ["East", "North"], "skitterling": 14, "bile_crawler": 8, "blight_hurler": 2},
	{"lanes": ["West", "North"], "skitterling": 16, "bile_crawler": 8, "blight_hurler": 4, "siege": "North"},
	{"lanes": ["West", "East"], "skitterling": 18, "bile_crawler": 12, "blight_hurler": 4},
	{"lanes": ["West", "East", "North"], "skitterling": 21, "bile_crawler": 12, "blight_hurler": 6, "siege": "East"},
	{"lanes": ["West", "East", "North"], "skitterling": 24, "bile_crawler": 15, "blight_hurler": 9, "siege": "West"},
]

var active: Dictionary = {}
var lanes: Dictionary = {}
var tuning: Dictionary
var warned := false

static func valid_settings(difficulty: String, intensity: int) -> bool:
	return (difficulty in DIFFICULTIES and intensity == 0) or (difficulty == "brutal_plus" and intensity >= 1 and intensity <= 6)

func begin(sim, difficulty: String, intensity: int, seed_value: int, scenario: Dictionary = {}) -> void:
	lanes = LANES.duplicate(true)
	var configured: Dictionary = scenario.get("raid_lanes", {})
	for id in lanes:
		var lane: Dictionary = configured.get(id, {})
		for key in ["entry", "battery", "formation"]:
			var point = lane.get(key, [])
			if point is Array and point.size() == 2:
				lanes[id][key] = Vector2(float(point[0]), float(point[1]))
		lanes[id]["name"] = str(lane.get("name", id))
	tuning = DIFFICULTIES["brutal" if intensity > 0 else difficulty]
	var roll := Mutators.roll(intensity, seed_value) if intensity > 0 else {"mutators": [], "score": 0}
	active.clear()
	warned = false
	for entry in roll.mutators:
		active[entry.id] = true
	sim.players[1].name = "Commander 1"
	sim.players[2].name = "Commander 2"
	sim.players[RAIDERS].name = "Gnarl Raiders"
	var temple: Dictionary = {}
	for unit in sim.units.values():
		if unit.unit_type == TEMPLE_TYPE and unit.owner == 0:
			temple = unit
			break
	temple.max_hp = float(tuning.temple_hp)
	temple.hp = temple.max_hp
	sim.match_state = {
		"mode": "coop", "status": "playing", "winner": 0, "reason": "",
		"difficulty": difficulty, "intensity": intensity, "seed": seed_value,
		"mutators": roll.mutators, "mutation_score": roll.score, "ai_seats": [],
		"temple_tag": temple.tag, "temple_hp": temple.hp, "temple_max_hp": temple.max_hp,
		"wave": 0, "wave_count": WAVES.size(), "next_wave_at": 30,
		"next_wave_lanes": _warning_text(WAVES[0], 0),
		"hold_until": 30 + (WAVES.size() - 1) * int(tuning.interval) + 38,
	}
	if difficulty == "easy":
		var reinforcements: Array = scenario.get("easy_reinforcements", [[60, 64], [100, 64]])
		for index in reinforcements.size():
			var point: Array = reinforcements[index]
			sim.spawn_unit("howitzer", index + 1, Vector2(float(point[0]), float(point[1])))

func before_tick(sim) -> void:
	var state: Dictionary = sim.match_state
	var index: int = state.wave
	if index >= WAVES.size() or state.status != "playing":
		return
	if sim.sim_time < state.next_wave_at:
		if not warned and sim.sim_time >= state.next_wave_at - 8:
			warned = true
			_alert(sim, "Raid incoming · %s" % state.next_wave_lanes)
		return
	var wave: Dictionary = WAVES[index]
	var temple: Dictionary = sim.units[state.temple_tag]
	for lane in wave.lanes:
		_spawn_column(sim, lane, wave, temple)
	for lane in _siege_lanes(wave):
		_spawn_battery(sim, lane, temple)
	if active.has("underpass") and index >= 2:
		_spawn_column(sim, "Rear", {"lanes": ["Rear"], "skitterling": 3 + int(index / 3.0), "bile_crawler": 1}, temple, false)
	_alert(sim, "Wave %d · %s" % [index + 1, state.next_wave_lanes])
	state.wave += 1
	state.next_wave_at = 0
	state.next_wave_lanes = ""
	if state.wave < WAVES.size():
		state.next_wave_at = 30 + state.wave * int(tuning.interval)
		state.next_wave_lanes = _warning_text(WAVES[state.wave], state.wave)
		warned = false

func after_tick(sim) -> void:
	var state: Dictionary = sim.match_state
	var temple: Dictionary = sim.units.get(state.temple_tag, {})
	state.temple_hp = temple.get("hp", 0.0)
	if state.temple_hp <= 0:
		sim._finish_match(RAIDERS, "temple_destroyed")
	elif sim.sim_time >= state.hold_until:
		sim._finish_match(1, "temple_activated")

func _warning_text(wave: Dictionary, index: int) -> String:
	var approaches: PackedStringArray = []
	for id in wave.lanes:
		approaches.append(lanes[id].name)
	if active.has("underpass") and index >= 2:
		approaches.append(lanes["Rear"].name)
	var text := ", ".join(approaches)
	var batteries := PackedStringArray()
	for id in _siege_lanes(wave):
		batteries.append(lanes[id].name)
	if not batteries.is_empty():
		text += " | Siege " + "/".join(batteries)
	return text

func _siege_lanes(wave: Dictionary) -> PackedStringArray:
	if not wave.has("siege"):
		return PackedStringArray()
	var lanes := PackedStringArray([wave.siege])
	if active.has("twin_sieges"):
		lanes.append(wave.lanes[1] if wave.lanes[0] == wave.siege else wave.lanes[0])
	return lanes

func _alert(sim, message: String) -> void:
	for owner in [1, 2]:
		sim.notice.emit(owner, message, "warn")

func _spawn_column(sim, lane: String, wave: Dictionary, temple: Dictionary, main_raid: bool = true) -> void:
	var entry: Vector2 = lanes[lane].entry
	var tangent: Vector2 = lanes[lane].formation.normalized()
	var depth := tangent.orthogonal()
	if depth.dot(temple.pos - entry) < 0.0:
		depth = -depth
	var slot := 0
	var counts := float(tuning.count)
	if main_raid and active.has("deeper_nests"):
		counts *= 1.25
	for type in ["skitterling", "bile_crawler", "blight_hurler"]:
		var base := int(wave.get(type, 0))
		if base == 0:
			continue
		var count := maxi(1, roundi(base * counts / wave.lanes.size()))
		for _unit in count:
			var offset := tangent * (float(slot % 7) - 3.0) * 2.15 + depth * floorf(slot / 7.0) * 2.5
			var raider: Dictionary = _spawn_raider(sim, type, entry + offset)
			raider.orders = [{"type": "attack_move", "target_pos": temple.pos, "arrival_radius": 1.5}]
			slot += 1

func _spawn_battery(sim, lane: String, temple: Dictionary) -> void:
	var battery: Dictionary = _spawn_raider(sim, "blight_hurler", lanes[lane].battery)
	battery.name = "Vault Borer"
	battery.max_hp *= 1.75
	battery.hp = battery.max_hp
	battery.coop_range_bonus = 14.0
	battery.coop_damage_multiplier *= 1.35
	battery.orders = [{"type": "attack_target", "target_tag": temple.tag}]

func _spawn_raider(sim, type: String, pos: Vector2) -> Dictionary:
	var raider: Dictionary = sim.spawn_unit(type, RAIDERS, pos)
	raider.max_hp *= float(tuning.health) * (1.35 if active.has("shroud_carapace") else 1.0)
	raider.hp = raider.max_hp
	raider.coop_damage_multiplier = tuning.damage
	raider.coop_objective_multiplier = 1.6 if active.has("seismic_rams") else 1.0
	raider.coop_cooldown_multiplier = 0.75 if active.has("rapid_salvos") else 1.0
	raider.coop_life_leech = 0.5 if active.has("living_carapace") else 0.0
	if active.has("spiked_shells"):
		raider.armor += 2.0
	if active.has("fleet_claws"):
		raider.speed *= 1.3
	return raider
