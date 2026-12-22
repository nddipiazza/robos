extends Node

const ConfigGraph = preload("res://scripts/engine/RTSConfigGraph.gd")
static var _catalog := ConfigGraph.load_tables(preload("res://config/registry.json"))
static var _ladder_abilities := ConfigGraph.load_records(
	preload("res://config/ladder-abilities.json"), "RTSAbilityOverride")
static var _variants := ConfigGraph.load_records(
	preload("res://config/unit-variants.json"), "RTSUnitVariantDefinition")

# RTSData.gd — Three-faction unit, structure and ability registry
# Factions:
# 1. HUMANS   ("humans" / Meridian Guard): Pioneer, Rifleman (Surge Injector), Breacher (Concussive Slow), Howitzer (Mobile/Emplaced Mode), Colony Hub, Provision Silo (Retract/Extend), Aether Tap, Muster Hall, Workshop
# 2. MONSTERS ("monsters" / Gnarl Brood): Forager, Skitterling (fast melee), Bile Crawler (armored acid), Blight Hurler (corrosive bile), Brood Nest
# 3. ALIENS   ("aliens" / Aurelian Concord): Mote, Sunblade (Aegis Shields + Charge), Skirmisher (Aegis Shields + Phase Step teleport!),Spire Walker (Prism Beam splash + Cliff-Walk), Heartstone, Resonator (Power Matrix +8 Supply), Waystone

const FACTION_HUMANS = "humans"
const FACTION_MONSTERS = "monsters"
const FACTION_ALIENS = "aliens"
static var RESOURCE_RADIUS: Dictionary = _catalog["RESOURCE_RADIUS"]
const LadderRules = preload("res://scripts/engine/RTSLadderRules.gd")
static var DIALOGUE_BASE_FORMS: Dictionary = _catalog["DIALOGUE_BASE_FORMS"]
var ladder_active := false
var coop_palette := false
var _ladder_units := {}
var named_voice_profiles: Dictionary = {}

# Production durations are in Normal-speed game seconds.
var units: Dictionary = ConfigGraph.load_records(preload("res://config/units.json"), "RTSUnitDefinition")

var abilities: Dictionary = ConfigGraph.load_records(preload("res://config/abilities.json"), "RTSAbilityDefinition")

var faction_info: Dictionary = ConfigGraph.load_records(preload("res://config/factions.json"), "RTSFactionDefinition", false)

var player_colors: Dictionary = _catalog["player_colors"]

func _ready() -> void:
	for offer in preload("res://scripts/engine/RTSMercenaries.gd").OFFERS:
		if offer.ability not in units.contract_post.abilities:
			units.contract_post.abilities.append(offer.ability)
		abilities[offer.ability] = {"id": offer.ability, "name": "Call " + offer.name, "hotkey": offer.hotkey,
			"target": "none", "mercenary": offer.id, "icon_unit": offer.unit_id, "desc": offer.desc}
	preload("res://scripts/engine/RTSCampaignActors.gd").register(self)
	var voice_manifest: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://assets/audio/voice/manifest.json"))
	if voice_manifest is Dictionary:
		for unit_type in voice_manifest:
			if not units.has(unit_type) or units[unit_type].get("hero", false):
				named_voice_profiles[unit_type] = voice_manifest[unit_type]
			if units.has(unit_type):
				units[unit_type]["dialogues"] = voice_manifest[unit_type].get("categories", {})
	for id in _variants:
		var variant: Dictionary = _variants[id]
		var definition: Dictionary = units[variant.base_unit].duplicate()
		definition.merge(variant.overrides, true)
		definition["id"] = id
		units[id] = definition
	for unit_type in LadderRules.HALLUCINATIONS:
		var spec: Dictionary = LadderRules.HALLUCINATIONS[unit_type]
		var id := "hallucinate_" + str(unit_type)
		abilities[id] = {
			"id": id, "name": "Hallucinate %s" % units[unit_type].name, "hotkey": spec.hotkey,
			"target": "none", "hallucination_unit": unit_type,
			"desc": "Spend 75 energy to create %d temporary copies." % spec.count,
		}

func get_faction_name(faction_id: String) -> String:
	return str(faction_info.get(faction_id, {}).get("name", faction_id.capitalize()))

func get_player_color(owner_id: int) -> Color:
	if coop_palette:
		match owner_id:
			0: return Color("#efbd62")
			1: return Color("#1e78ff")
			2: return Color("#12d68e")
			3: return Color("#f02428")
	return player_colors.get(owner_id, Color("#9ca3af"))

func get_unit_def(unit_type: String) -> Dictionary:
	var id := unit_type.to_lower()
	if ladder_active and (LadderRules.UNITS.has(id) or LadderRules.BURROW_TIMINGS.has(id)):
		if not _ladder_units.has(id):
			var definition: Dictionary = units[id].duplicate()
			var overrides: Dictionary = LadderRules.UNITS.get(id, {})
			definition.merge(overrides, true)
			if overrides.has("additional_abilities"):
				definition["abilities"] = definition.abilities + overrides.additional_abilities
			if LadderRules.BURROW_TIMINGS.has(id) and not definition.abilities.has("burrow"):
				definition["abilities"] = definition.abilities + ["burrow"]
			if overrides.has("weapon"):
				var weapon: Dictionary = units[id].get("weapon", {}).duplicate()
				weapon.merge(overrides.weapon, true)
				definition["weapon"] = weapon
			if overrides.get("support", null) == {}:
				definition.erase("support")
			if overrides.get("lifetime_seconds", -1) == 0:
				definition.erase("lifetime_seconds")
			_ladder_units[id] = definition
		return _ladder_units[id]
	return units.get(id, {})

func get_ability_def(ability_id: String) -> Dictionary:
	var definition: Dictionary = abilities.get(ability_id.to_lower(), {})
	if ladder_active and _ladder_abilities.has(ability_id):
		definition = definition.duplicate()
		definition.merge(_ladder_abilities[ability_id].overrides, true)
	return definition

func get_unit_dialogues(unit_type: String, category: String) -> Array:
	if named_voice_profiles.has(unit_type):
		return named_voice_profiles[unit_type].categories.get(category.to_lower(), [])
	var u_def: Dictionary = get_unit_def(DIALOGUE_BASE_FORMS.get(unit_type, unit_type))
	var dlgs: Dictionary = u_def.get("dialogues", {})
	return dlgs.get(category.to_lower(), [])
