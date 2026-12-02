extends RefCounted

# Mission identities, rather than catalog positions, keep contracts correct
# when the player completes the campaign branches in a different order.
const OFFERS := [
	{"id": "merc_roadwardens", "name": "Bracken Roadwardens", "unit_id": "rifleman", "cost": 0,
		"requires_any": ["campaign-hold-for-dawn"], "ability": "call_roadwardens", "hotkey": "R",
		"count": 4, "limit": 3, "cooldown": 300, "crystal": 250, "aether": 0, "supply": 4, "hp_multiplier": 1.45, "damage_multiplier": 1.0,
		"squad_label": "4 Veteran Riflemen · 3 squads per mission", "summary": "Veteran frontier guards.", "desc": "Four Riflemen with reinforced flak vests. Five-minute deployment cooldown."},
	{"id": "merc_ashhounds", "name": "Ashfall Hellhounds", "unit_id": "torchguard", "cost": 35000,
		"requires_any": ["campaign-last-road"], "ability": "call_ashhounds", "hotkey": "F",
		"count": 3, "limit": 2, "cooldown": 300, "crystal": 250, "aether": 75, "supply": 6, "hp_multiplier": 1.35, "damage_multiplier": 1.25,
		"squad_label": "3 Elite Torchguards · 2 squads per mission", "summary": "Quarantine breach specialists.", "desc": "Torchguards with +35% health and +25% weapon damage."},
	{"id": "merc_ironbacks", "name": "Vesper Ironbacks", "unit_id": "breacher", "cost": 45000,
		"requires_any": ["campaign-shattered-shrine"], "ability": "call_ironbacks", "hotkey": "D",
		"count": 2, "limit": 2, "cooldown": 360, "crystal": 250, "aether": 75, "supply": 4, "hp_multiplier": 1.4, "damage_multiplier": 1.25,
		"squad_label": "2 Heavy Breachers · 2 squads per mission", "summary": "Former Directorate shock troops.", "desc": "Breachers with +40% health and +25% weapon damage."},
	{"id": "merc_outriders", "name": "Tarsus Rail Raiders", "unit_id": "rail_skimmer", "cost": 60000,
		"requires_any": ["campaign-iron-intercept"], "ability": "call_outriders", "hotkey": "G",
		"count": 2, "limit": 2, "cooldown": 360, "crystal": 300, "aether": 125, "supply": 8, "hp_multiplier": 1.0, "damage_multiplier": 1.3, "speed_multiplier": 1.3,
		"squad_label": "2 Modified Rail Skimmers · 2 squads per mission", "summary": "Tarsus hover-tank aces.", "desc": "Rail Skimmers with +30% movement speed and weapon damage."},
	{"id": "merc_deadfall", "name": "Deadfall Siege Battery", "unit_id": "howitzer", "cost": 75000,
		"requires_any": ["campaign-vaultbreaker"], "ability": "call_deadfall", "hotkey": "S",
		"count": 2, "limit": 2, "cooldown": 420, "crystal": 400, "aether": 200, "supply": 6, "hp_multiplier": 1.0, "damage_multiplier": 1.35,
		"squad_label": "2 Heavy Howitzers · 2 squads per mission", "summary": "Veteran canyon artillery crews.", "desc": "Howitzers with +35% weapon damage in mobile and emplaced modes."},
	{"id": "merc_angels", "name": "Duskwing Squadron", "unit_id": "kestrel_interceptor", "cost": 70000,
		"requires_any": ["campaign-sanctuary-skies", "campaign-cinder-haven"], "ability": "call_angels", "hotkey": "V",
		"count": 3, "limit": 2, "cooldown": 300, "crystal": 400, "aether": 300, "supply": 9, "hp_multiplier": 1.3, "damage_multiplier": 1.3,
		"squad_label": "3 Ace Kestrels · 2 squads per mission", "summary": "Pilot Sable's veteran escort wing.", "desc": "Kestrel Interceptors with +30% hull and weapon damage."},
]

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
