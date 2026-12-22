extends RefCounted

const ConfigGraph = preload("res://scripts/engine/RTSConfigGraph.gd")
static var _actors := ConfigGraph.load_records(
	preload("res://config/campaign-actors.json"), "RTSCampaignActorDefinition")
static var _abilities := ConfigGraph.load_records(
	preload("res://config/campaign-abilities.json"), "RTSAbilityDefinition")
# Presentation callers use the same base model as the definition builder.
static var MODELS := _base_models()

static func _base_models() -> Dictionary:
	var models := {}
	for id in _actors:
		models[id] = _actors[id].base_unit
	return models

static func register(data: Node) -> void:
	for id in _actors:
		var spec: Dictionary = _actors[id]
		var actor: Dictionary = data.units[spec.base_unit].duplicate(true)
		actor.merge({"id": id, "name": id.replace("_", " ").capitalize(), "campaign_only": true,
			"ladder_only": false, "crystal_cost": 0, "aether_cost": 0, "supply_cost": 0,
			"requires": [], "trains": []}, true)
		actor.merge(spec.get("overrides", {}).duplicate(true), true)
		if spec.has("weapon_damage_multiplier"):
			actor.weapon.damage *= spec.weapon_damage_multiplier
		if spec.has("weapon_overrides"):
			actor.weapon.merge(spec.weapon_overrides, true)
		if spec.has("support_overrides"):
			actor.support.merge(spec.support_overrides, true)
		for field in spec.get("remove_fields", []):
			actor.erase(field)
		data.units[id] = actor
	data.abilities.merge(_abilities.duplicate(true), true)
