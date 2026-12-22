extends RefCounted

const ConfigGraph = preload("res://scripts/engine/RTSConfigGraph.gd")
static var _catalog := ConfigGraph.load_tables(preload("res://config/campaign-hub.json"))
static var MISSION_META: Array = _catalog["MISSION_META"]
static var CONCEPT_ARMORY_CATEGORIES: Array = _catalog["CONCEPT_ARMORY_CATEGORIES"]
static var CONCEPT_LAB_TRACKS: Dictionary = _catalog["CONCEPT_LAB_TRACKS"]
static var NEWS_HEADLINES: Array = _catalog["NEWS_HEADLINES"]

const Campaign = preload("res://scripts/engine/RTSCampaign.gd")

const Progression = preload("res://scripts/engine/RTSCampaignProgressionData.gd")
static var CREDITS = Progression.CREDITS
const UPGRADES = Progression.UPGRADES
const FIELD_INTEL = Progression.FIELD_INTEL
const CONVERSATIONS = Progression.CONVERSATIONS
const INITIAL_CREDITS := 0
static var ARMORY_CATEGORIES: Array = _armory_catalog()
static var LAB_TRACKS: Dictionary = _lab_catalog()


const MERCENARIES = Campaign.Mercenaries.OFFERS


static func _load_config() -> ConfigFile:
	var config := ConfigFile.new()
	config.load(Campaign._progress_path())
	return config

static func format_credits(amount: int) -> String:
	var s := str(maxi(0, amount))
	var out := ""
	var count := 0
	for i in range(s.length() - 1, -1, -1):
		if count > 0 and count % 3 == 0:
			out = "," + out
		out = s[i] + out
		count += 1
	return out

static func mission_meta(index: int) -> Dictionary:
	var meta: Dictionary = MISSION_META[clampi(index, 0, MISSION_META.size() - 1)].duplicate(true)
	if index < 0 or index >= Campaign.MISSIONS.size():
		return meta
	var mission: Dictionary = Campaign.MISSIONS[index]
	meta.credits = CREDITS[index]
	meta.research_label = FIELD_INTEL.get(mission.id, "")
	if index >= MISSION_META.size():
		meta.sector = mission.title
		meta.planet_name = "FRONTIER OPERATIONS"
		meta.voice_cue = ""
		var unlocked: Array = Campaign.ROSTER_UNLOCKS[index].units
		meta.tech_unit = unlocked.back() if not unlocked.is_empty() else ""
		meta.tech_title = str(meta.tech_unit).replace("_", " ").capitalize() if not unlocked.is_empty() else "Field Operations"
		meta.tech_desc = mission.brief
	return meta

static func purchased_techs() -> Array[String]:
	var result: Array[String] = []
	for id in Campaign.profile().upgrades:
		if not UPGRADES[id].has("track"):
			result.append(id)
	return result

static func hired_mercenaries() -> Array[String]:
	var result: Array[String] = []
	result.assign(Campaign.profile().mercenaries)
	return result

static func selected_lab_perks() -> Dictionary:
	var result := {}
	var installed: Array = Campaign.profile().upgrades
	for track in LAB_TRACKS:
		for idx in LAB_TRACKS[track].tiers.size():
			for choice in LAB_TRACKS[track].tiers[idx].choices:
				if choice.id in installed:
					result["%s_%d" % [track, idx]] = choice.id
	return result

static func research_totals() -> Dictionary:
	var state := Campaign.profile()
	return {"brood": state.brood, "concord": state.concord}

static func credits_earned() -> int:
	var total := 0
	var completed := Campaign.completed_missions()
	for idx in Campaign.MISSIONS.size():
		if Campaign.MISSIONS[idx].id in completed:
			total += int(CREDITS[idx])
	return total

static func credits_spent() -> int:
	return credits_earned() - credits_available()

static func credits_available() -> int:
	return int(Campaign.profile().credits)

static func find_tech(tech_id: String) -> Dictionary:
	for cat in ARMORY_CATEGORIES:
		for unit_entry in cat.units:
			for upg in unit_entry.upgrades:
				if upg.id == tech_id:
					return upg
	return {}

static func purchase_tech(tech_id: String) -> Dictionary:
	if find_tech(tech_id).is_empty():
		return {"ok": false, "error": "Unknown upgrade."}
	var error := Campaign.purchase_upgrade(tech_id)
	return {"ok": error.is_empty(), "error": error, "credits": credits_available()}

static func hire_mercenary(merc_id: String) -> Dictionary:
	return Campaign.hire_mercenary(merc_id)

static func select_lab_perk(track: String, tier_idx: int, perk_id: String) -> Dictionary:
	if not LAB_TRACKS.has(track) or tier_idx < 0 or tier_idx >= LAB_TRACKS[track].tiers.size():
		return {"ok": false, "error": "Unknown research tier."}
	var valid := false
	for choice in LAB_TRACKS[track].tiers[tier_idx].choices:
		valid = valid or choice.id == perk_id
	if not valid:
		return {"ok": false, "error": "Unknown research choice."}
	var error := Campaign.purchase_upgrade(perk_id)
	return {"ok": error.is_empty(), "error": error, "selected": selected_lab_perks()}

static func current_news_item() -> Array:
	var count := mini(Campaign.completed_missions().size(), NEWS_HEADLINES.size() - 1)
	return NEWS_HEADLINES[count]

# Present the actual permanent upgrades used by mission simulation.
static func _armory_catalog() -> Array:
	var result: Array = []
	for category in ["base", "infantry", "vehicles", "starships"]:
		var units: Array = []
		for id in UPGRADES:
			var offer: Dictionary = UPGRADES[id]
			if offer.has("track"):
				continue
			var type: String = offer.types.front()
			var group := "infantry"
			if type in ["field_bunker", "pioneer"]:
				group = "base"
			elif type in ["cinder_runner", "rail_skimmer", "warden_walker", "howitzer", "atlas_walker"]:
				group = "vehicles"
			elif type in ["kestrel_interceptor", "night_harrier", "dreadnought"]:
				group = "starships"
			if group != category:
				continue
			units.append({"unit_id": type, "name": type.replace("_", " ").capitalize(), "upgrades": [{
				"id": id, "name": offer.title, "cost": offer.cost, "glyph": "armor_plate", "summary": offer.desc, "desc": offer.desc}]})
		result.append({"id": category, "label": category.capitalize(), "units": units})
	return result

static func _lab_catalog() -> Dictionary:
	var result := {}
	for track in ["brood", "concord"]:
		var tiers: Array = []
		for id in UPGRADES:
			var offer: Dictionary = UPGRADES[id]
			if offer.get("track", "") != track:
				continue
			var tier_index := -1
			for idx in tiers.size():
				if tiers[idx].points == offer.points:
					tier_index = idx
			if tier_index < 0:
				tiers.append({"points": offer.points, "choices": []})
				tier_index = tiers.size() - 1
			tiers[tier_index].choices.append({"id": id, "name": offer.title, "desc": offer.desc, "unit_id": offer.types.front(), "glyph": "armor_plate"})
		result[track] = {"title": track.capitalize() + " Research", "subtitle": "Permanent campaign adaptations", "color": Color("#4ef28a") if track == "brood" else Color("#63e6ff"), "tiers": tiers}
	return result
