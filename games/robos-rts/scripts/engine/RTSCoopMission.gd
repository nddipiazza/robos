extends RefCounted

const Mutators = preload("res://scripts/engine/RTSCoopMutators.gd")
const TEMPLE_TYPE := "lantern_temple"
const RAIDERS := 3
const DIFFICULTIES := {
	"easy": {"count": 0.52, "health": 0.74, "damage": 0.60, "temple_hp": 2900, "interval": 45},
	"medium": {"count": 0.85, "health": 1.0, "damage": 0.90, "temple_hp": 1900, "interval": 42},
	"hard": {"count": 1.0, "health": 1.08, "damage": 1.0, "temple_hp": 1650, "interval": 39},
	"brutal": {"count": 1.16, "health": 1.18, "damage": 1.10, "temple_hp": 1450, "interval": 36},
}
const LANES := {
	"West": {"name": "Southwest Split", "entry": Vector2(38, 164), "battery": Vector2(82, 114), "formation": Vector2(0.71, -0.71), "rock_id": "sw_bridge_rock", "air_only": false},
	"North": {"name": "Northwest Causeway", "entry": Vector2(35, 32), "battery": Vector2(81, 70), "formation": Vector2(0.71, -0.71), "rock_id": "nw_bridge_rock", "air_only": false},
	"East": {"name": "Southeast Arch", "entry": Vector2(174, 164), "battery": Vector2(134, 114), "formation": Vector2(0.71, 0.71), "rock_id": "se_bridge_rock", "air_only": false},
	"Rear": {"name": "Northeast Chasm", "entry": Vector2(174, 26), "formation": Vector2(0.71, 0.71), "rock_id": "", "air_only": true},
}
const GROUND_TYPES := ["skitterling", "bile_crawler", "blight_hurler", "sunblade", "skirmisher", "rift_reaver", "rift_dominator"]
const CHASM_TYPES := ["void_skimmer", "spire_walker"]
const ELITE_TYPES := ["rift_reaver", "rift_dominator", "spire_walker"]

const WAVES := [
	# Wave 1: Southwest Split vanguard snakes through the open upper bypass
	{"lanes": ["West"], "skitterling": 8, "bile_crawler": 2},
	# Wave 2: Northwest Causeway breachers smash nw_bridge_rock and charge the NW Temple face
	{"lanes": ["North"], "skitterling": 8, "bile_crawler": 3, "sunblade": 2, "breach_lanes": ["North"]},
	# Wave 3: Southeast Arch assault sweeps across the outer hook bridge led by the first Rift Reaver
	{"lanes": ["East"], "sunblade": 4, "skirmisher": 3, "rift_reaver": 1},
	# Wave 4: Two-bridge pincer + first Vault Borer siege + SW sappers crack sw_bridge_rock
	{"lanes": ["West", "North"], "skitterling": 10, "bile_crawler": 4, "blight_hurler": 2, "rift_reaver": 1, "siege": "North", "breach_lanes": ["West"]},
	# Wave 5: Northeast Chasm flyer/walker crossing + Southeast Arch Rift Dominator cracking se_bridge_rock
	{"lanes": ["Rear", "East"], "void_skimmer": 5, "spire_walker": 1, "sunblade": 4, "skirmisher": 3, "rift_dominator": 1, "breach_lanes": ["East"]},
	# Wave 6: Heavy hybrid escort on NW & SE while Vault Borer shells from Southwest Split
	{"lanes": ["North", "East"], "skitterling": 10, "bile_crawler": 6, "skirmisher": 4, "rift_reaver": 1, "rift_dominator": 1, "siege": "West"},
	# Wave 7: Northeast Chasm sky-fleet + Southwest direct main-ramp surge
	{"lanes": ["Rear", "West"], "void_skimmer": 6, "spire_walker": 1, "skitterling": 12, "blight_hurler": 4, "rift_reaver": 2, "rift_dominator": 1},
	# Wave 8: Three-bridge ground convergence with twin hybrid pairs & Southeast Vault Borer
	{"lanes": ["West", "North", "East"], "skitterling": 14, "bile_crawler": 8, "blight_hurler": 4, "rift_reaver": 2, "rift_dominator": 2, "siege": "East"},
	# Wave 9: All-out four-front finale across all three bridges + Northeast Chasm + Vault Borer siege
	{"lanes": ["West", "North", "East", "Rear"], "skitterling": 16, "bile_crawler": 9, "blight_hurler": 5, "void_skimmer": 6, "spire_walker": 2, "rift_reaver": 2, "rift_dominator": 2, "siege": "North"},
]

var active: Dictionary = {}
var lanes: Dictionary = {}
var tuning: Dictionary
var warned := false
var bonus_tags: Array[int] = []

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
		lanes[id]["name"] = str(lane.get("name", lanes[id].get("name", id)))
		if lane.has("rock_id"):
			lanes[id]["rock_id"] = str(lane.get("rock_id", ""))
		if lane.has("air_only"):
			lanes[id]["air_only"] = bool(lane.get("air_only", false))
	tuning = DIFFICULTIES["brutal" if intensity > 0 else difficulty]
	var roll := Mutators.roll(intensity, seed_value) if intensity > 0 else {"mutators": [], "score": 0}
	active.clear()
	warned = false
	bonus_tags.clear()
	for entry in roll.mutators:
		active[entry.id] = true
	sim.players[1].name = "Commander 1"
	sim.players[2].name = "Commander 2"
	sim.players[RAIDERS].name = "Riftbound Host"
	var temple: Dictionary = {}
	for unit in sim.units.values():
		if unit.unit_type == TEMPLE_TYPE and unit.owner == 0:
			temple = unit
		elif bool(unit.get("is_bonus_objective", false)):
			bonus_tags.append(int(unit.tag))
	temple.max_hp = float(tuning.temple_hp)
	temple.hp = temple.max_hp
	sim.match_state = {
		"mode": "coop", "status": "playing", "winner": 0, "reason": "",
		"difficulty": difficulty, "intensity": intensity, "seed": seed_value,
		"mutators": roll.mutators, "mutation_score": roll.score, "ai_seats": [],
		"temple_tag": temple.tag, "temple_hp": temple.hp, "temple_max_hp": temple.max_hp,
		"bonus_destroyed": 0, "bonus_total": bonus_tags.size(),
		"wave": 0, "wave_count": WAVES.size(), "next_wave_at": 30,
		"next_wave_lanes": _warning_text(WAVES[0], 0),
		"hold_until": 30 + (WAVES.size() - 1) * int(tuning.interval) + 38,
	}
	if difficulty == "easy":
		var reinforcements: Array = scenario.get("easy_reinforcements", [[96, 86], [118, 98]])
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
	_spawn_wave(sim, wave, temple)
	for lane in _siege_lanes(wave):
		_spawn_battery(sim, lane, temple)
	if active.has("underpass") and index >= 2:
		_spawn_chasm_wing(sim, "Rear", {"void_skimmer": 2 + int(index / 3.0), "spire_walker": 1 if index >= 6 else 0}, temple, false)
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
	if not bonus_tags.is_empty():
		var cleared := 0
		for b_tag in bonus_tags:
			if not sim.units.has(b_tag) or float(sim.units[b_tag].get("hp", 0.0)) <= 0.0:
				cleared += 1
		if cleared > int(state.get("bonus_destroyed", 0)):
			state["bonus_destroyed"] = cleared
			_alert(sim, "Rift Monolith shattered (%d/%d)" % [cleared, bonus_tags.size()])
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
	if active.has("underpass") and index >= 2 and not ("Rear" in wave.lanes):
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
	var primary := str(wave.siege)
	var out := PackedStringArray([primary])
	if active.has("twin_sieges"):
		for candidate in wave.lanes:
			var cid := str(candidate)
			if cid != primary and lanes[cid].has("battery"):
				out.append(cid)
				return out
		for fallback in ["West", "North", "East"]:
			if fallback != primary and lanes[fallback].has("battery"):
				out.append(fallback)
				return out
	return out

func _alert(sim, message: String) -> void:
	for owner in [1, 2]:
		sim.notice.emit(owner, message, "warn")

func _find_rock_tag(sim, rock_id: String) -> int:
	if rock_id == "":
		return 0
	for u in sim.units.values():
		if str(u.get("id", "")) == rock_id and float(u.get("hp", 0.0)) > 0.0:
			return int(u.tag)
	return 0

func _scaled_total(base: int, unit_type: String, main_raid: bool) -> int:
	if base <= 0:
		return 0
	var mult := float(tuning.count)
	if main_raid and active.has("deeper_nests") and not (unit_type in ELITE_TYPES):
		mult *= 1.25
	if unit_type in ELITE_TYPES:
		return maxi(1, roundi(float(base) * clampf(mult, 0.65, 1.35)))
	return maxi(1, roundi(float(base) * mult))

func _spawn_wave(sim, wave: Dictionary, temple: Dictionary) -> void:
	var ground_lanes: Array[String] = []
	var air_lanes: Array[String] = []
	for raw_lane in wave.lanes:
		var lid := str(raw_lane)
		if bool(lanes[lid].get("air_only", false)):
			air_lanes.append(lid)
		else:
			ground_lanes.append(lid)
	var breach_list: Array = wave.get("breach_lanes", [])
	if not ground_lanes.is_empty():
		var slots_by_lane: Dictionary = {}
		for gl in ground_lanes:
			slots_by_lane[gl] = 0
		var g_idx := 0
		for utype in GROUND_TYPES:
			var total := _scaled_total(int(wave.get(utype, 0)), utype, true)
			for _i in range(total):
				var lane_id: String = ground_lanes[g_idx % ground_lanes.size()]
				g_idx += 1
				var slot: int = int(slots_by_lane[lane_id])
				slots_by_lane[lane_id] = slot + 1
				var breach_rock := lane_id in breach_list or lane_id == "North"
				_spawn_lane_unit(sim, lane_id, utype, slot, temple, breach_rock)
	var target_air_lanes: Array[String] = air_lanes if not air_lanes.is_empty() else ground_lanes
	if not target_air_lanes.is_empty():
		var air_slots: Dictionary = {}
		for al in target_air_lanes:
			air_slots[al] = 0
		var a_idx := 0
		for atype in CHASM_TYPES:
			var atotal := _scaled_total(int(wave.get(atype, 0)), atype, true)
			for _j in range(atotal):
				var alane: String = target_air_lanes[a_idx % target_air_lanes.size()]
				a_idx += 1
				var aslot: int = int(air_slots[alane])
				air_slots[alane] = aslot + 1
				_spawn_lane_unit(sim, alane, atype, aslot, temple, false)

func _spawn_chasm_wing(sim, lane_id: String, counts_dict: Dictionary, temple: Dictionary, main_raid: bool) -> void:
	var slot := 0
	for utype in CHASM_TYPES:
		var total := _scaled_total(int(counts_dict.get(utype, 0)), utype, main_raid)
		for _i in range(total):
			_spawn_lane_unit(sim, lane_id, utype, slot, temple, false)
			slot += 1

func _spawn_lane_unit(sim, lane: String, utype: String, slot: int, temple: Dictionary, breach_rock: bool) -> void:
	var entry: Vector2 = lanes[lane].entry
	var tangent: Vector2 = lanes[lane].formation.normalized()
	var depth := tangent.orthogonal()
	if depth.dot(temple.pos - entry) < 0.0:
		depth = -depth
	var offset := tangent * (float(slot % 7) - 3.0) * 2.15 + depth * floorf(float(slot) / 7.0) * 2.5
	var raider: Dictionary = _spawn_raider(sim, utype, entry + offset)
	var orders: Array = []
	if breach_rock and not bool(raider.get("ignores_cliffs", false)):
		var rock_tag := _find_rock_tag(sim, str(lanes[lane].get("rock_id", "")))
		if rock_tag > 0:
			orders.append({"type": "attack_target", "target_tag": rock_tag})
	orders.append({"type": "attack_move", "target_pos": temple.pos, "arrival_radius": 1.5})
	raider.orders = orders

func _spawn_battery(sim, lane: String, temple: Dictionary) -> void:
	var battery: Dictionary = _spawn_raider(sim, "vault_borer", lanes[lane].battery)
	battery.orders = [{"type": "attack_target", "target_tag": temple.tag}]

func _spawn_raider(sim, type: String, pos: Vector2) -> Dictionary:
	var raider: Dictionary = sim.spawn_unit(type, RAIDERS, pos)
	var shield_mult := float(tuning.health) * (1.35 if active.has("shroud_carapace") else 1.0)
	raider.max_hp *= shield_mult
	raider.hp = raider.max_hp
	if float(raider.get("max_shields", 0.0)) > 0.0:
		raider.max_shields *= float(tuning.health)
		raider.shields = raider.max_shields
	raider.coop_damage_multiplier = tuning.damage
	raider.coop_objective_multiplier = 1.6 if active.has("seismic_rams") else 1.0
	raider.coop_cooldown_multiplier = 0.75 if active.has("rapid_salvos") else 1.0
	raider.coop_life_leech = 0.5 if active.has("living_carapace") else 0.0
	if active.has("spiked_shells"):
		raider.armor += 2.0
	if active.has("fleet_claws"):
		raider.speed *= 1.3
	return raider
