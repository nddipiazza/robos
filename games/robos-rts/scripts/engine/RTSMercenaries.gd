extends RefCounted

const ConfigGraph = preload("res://scripts/engine/RTSConfigGraph.gd")
static var _catalog := ConfigGraph.load_tables(preload("res://config/mercenaries.json"))
static var OFFERS: Array = _catalog["OFFERS"]

# Mission identities, rather than catalog positions, keep contracts correct
# when the player completes the campaign branches in a different order.

static func find(id: String) -> Dictionary:
	for offer in OFFERS:
		if offer.id == id or offer.ability == id:
			return offer
	return {}

static func unlocked(offer: Dictionary, completed: Array) -> bool:
	return not offer.is_empty() and offer.requires_any.any(func(id): return id in completed)

static func deployment_offer(id: String) -> Dictionary:
	var offer := find(id)
	if offer.is_empty():
		return {}
	return {"crystal": offer.crystal, "aether": offer.aether, "supply": offer.supply, "time": 0.0, "requires": []}
