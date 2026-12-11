extends RefCounted

const MODELS := {
	"captain_vale": "rifleman", "commander_rook": "breacher", "engineer_holt": "torchguard",
	"doctor_aster": "triage_specialist", "seer_neral": "duskblade", "campaign_goliath": "atlas_walker",
	"experimental_skyship": "dreadnought", "brood_matriarch": "mireweaver", "revenant": "lattice_archon",
	"infection_carrier": "infestation_pit", "civilian_habitat": "silo",
	"secret_laboratory": "specter_academy", "broadcast_tower": "radar_beacon",
	"experiment_core": "ignition_core", "memory_shrine": "aegis_relay", "keeper_prison": "resonator",
	"ancient_tendril": "brood_growth_node", "memory_archive": "canticle_archive", "data_core": "radar_beacon",
	"relic_vault": "aegis_relay", "distortion_generator": "resonator", "concord_prison": "resonator",
	"cooling_tower": "blight_spire", "charged_relic": "aegis_relay", "seismic_charge": "radar_beacon",
	"campaign_bulkhead": "shale_barrier",
	"sky_devourer": "brood_siege_flyer",
	"marshal_arden": "breacher",
}

static func register(data: Node) -> void:
	for id in MODELS:
		var actor: Dictionary = data.units[MODELS[id]].duplicate(true)
		actor.merge({"id": id, "name": id.replace("_", " ").capitalize(), "campaign_only": true, "ladder_only": false,
			"crystal_cost": 0, "aether_cost": 0, "supply_cost": 0, "requires": [], "trains": []}, true)
		data.units[id] = actor
	for id in ["captain_vale", "commander_rook", "engineer_holt", "doctor_aster", "seer_neral"]:
		var actor: Dictionary = data.units[id]
		actor.max_hp = {"captain_vale": 250.0, "commander_rook": 300.0, "engineer_holt": 250.0,
			"doctor_aster": 200.0, "seer_neral": 300.0}[id]
		actor.armor = 2.0
		actor["hero"] = true
		if actor.has("weapon"):
			actor.weapon.damage *= 2.0
		actor["blurb"] = {
			"captain_vale": "Expedition commander. Precision Shot breaks heavily defended targets.",
			"commander_rook": "Heavy weapons specialist. Rapid area fire and Concussion Grenades clear groups.",
			"engineer_holt": "Combat engineer. Deploys temporary turrets to hold a firing line.",
			"doctor_aster": "Field doctor. Automatically heals nearby allies and recovers between fights.",
			"seer_neral": "Cloaked expedition leader. Blink crosses visible gaps; Prismatic Prison suspends enemies."
		}[id]
		if id != "doctor_aster":
			actor.abilities = ["move", "stop", "hold_position", "attack", "patrol"]
	data.units.seer_neral.max_shields = 200.0
	data.units.seer_neral.speed = 5.25
	data.units.seer_neral.sight_range = 21.0
	data.units.seer_neral.name = "Seer Neral"
	data.units.commander_rook.name = "Corporal Trychus"
	data.units.seer_neral.abilities = ["move", "stop", "hold_position", "attack", "phase_step"]
	data.units.seer_neral.abilities.append("seer_prison")
	data.units.captain_vale.abilities.append("commander_shot")
	data.units.commander_rook.abilities.append("commander_grenade")
	data.units.engineer_holt.abilities.append("engineer_turret")
	data.units.doctor_aster.support.rate = 30.0
	data.units.doctor_aster.support.regen = 3.0
	data.units.campaign_goliath.merge({"name": "Goliath Prototype", "max_hp": 2500.0, "armor": 3.0, "radius": 2.5, "speed": 4.0}, true)
	data.units.campaign_goliath.weapon.damage = 100.0
	data.units.campaign_goliath.weapon["splash_radius"] = 3.5
	data.units.experimental_skyship.merge({"name": "Experimental Skyship", "max_hp": 2500.0, "armor": 3.0}, true)
	data.units.brood_matriarch.merge({"name": "Brood Matriarch", "max_hp": 1000.0, "armor": 3.0, "speed": 4.2}, true)
	data.units.brood_matriarch.weapon = {"name": "Psi Lance", "sfx": "crown_lance", "attack_type": "ranged",
		"damage": 60.0, "range": 13.0, "period": 1.8, "targets_air": true, "targets_ground": true}
	data.units.revenant.merge({"name": "Revenant", "max_hp": 1000.0, "max_shields": 1000.0, "speed": 4.0}, true)
	data.units.sky_devourer.merge({"name": "Sky Devourer", "max_hp": 2500.0, "radius": 3.0, "armor": 2.0}, true)
	data.units.sky_devourer.weapon = {"name": "Bioplasma Volley", "sfx": "broodling_launch", "attack_type": "ranged",
		"damage": 35.0, "range": 22.0, "period": 1.5, "targets_air": true, "targets_ground": true}
	data.units.marshal_arden.merge({"name": "Marshal Arden", "max_hp": 500.0, "armor": 2.0}, true)
	for id in ["infection_carrier", "civilian_habitat", "secret_laboratory", "broadcast_tower", "experiment_core",
			"memory_shrine", "keeper_prison", "ancient_tendril", "memory_archive", "data_core", "relic_vault",
			"distortion_generator", "concord_prison", "cooling_tower", "charged_relic", "seismic_charge"]:
		var actor: Dictionary = data.units[id]
		actor.merge({"is_structure": true, "is_worker": false, "is_immobile": true, "max_shields": 0.0,
			"radius": 2.0, "speed": 0.0, "trains": [], "abilities": [], "sight_range": 10.0,
			"attributes": ["Armored", "Structure"], "max_hp": 1000.0, "armor": 1.0}, true)
		actor.erase("weapon")
		actor.erase("air_weapon")
		actor.erase("support")
	data.units.charged_relic.merge({"name": "Charged Relic", "max_hp": 3000.0, "abilities": ["relic_nova"]}, true)
	data.units.seismic_charge.max_hp = 1200.0
	data.units.memory_archive.max_hp = 1500.0
	data.units.civilian_habitat.max_hp = 500.0
	data.units.campaign_bulkhead.merge({"name": "Sealed Bulkhead", "max_hp": 400.0, "radius": 2.2,
		"is_structure": true, "is_immobile": true, "armor": 0.0, "abilities": []}, true)
	data.abilities.relic_nova = {"id": "relic_nova", "name": "Relic Nova", "hotkey": "N", "target": "none", "sfx": "archon_shockwave",
		"desc": "Discharge the relic against nearby Brood. Recharges in 210 game seconds."}
	data.abilities.commander_shot = {"id": "commander_shot", "name": "Precision Shot", "hotkey": "D", "target": "unit", "sfx": "shade_rifle", "cooldown_seconds": 10,
		"desc": "Deal 200 damage to a visible enemy. Into the Deep: 300 damage along the firing line. Range 18; recharge 10 seconds."}
	data.abilities.commander_grenade = {"id": "commander_grenade", "name": "Concussion Grenade", "hotkey": "G", "target": "point", "sfx": "mortar_fire", "cooldown_seconds": 12,
		"desc": "Blast a small area for 100 damage. Recharges in 12 seconds."}
	data.abilities.engineer_turret = {"id": "engineer_turret", "name": "Deploy Field Turret", "hotkey": "T", "target": "point", "sfx": "structure_complete", "cooldown_seconds": 30,
		"desc": "Deploy a temporary turret within 10 units. Lasts 45 seconds. Recharges in 30 seconds."}
	data.abilities.seer_prison = {"id": "seer_prison", "name": "Prismatic Prison", "hotkey": "F", "target": "unit", "sfx": "phase_burst", "cooldown_seconds": 20,
		"desc": "Suspend a visible enemy within 16 units for 12 seconds. Recharges in 20 seconds."}
	# All human production buildings can relocate, including the hub needed in Fireline.
	for id in ["colony_hub", "airframe_hangar"]:
		data.units[id]["lift_speed"] = 2.0
		data.units[id]["lift_duration_ms"] = 1000
		data.units[id]["land_duration_ms"] = 1000
		if "lift" not in data.units[id].abilities:
			data.units[id].abilities.append("lift")
