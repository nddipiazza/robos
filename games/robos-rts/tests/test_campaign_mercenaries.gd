extends SceneTree

const Campaign = preload("res://scripts/engine/RTSCampaign.gd")
const HubData = preload("res://scripts/engine/RTSCampaignHubData.gd")
const Mercs = preload("res://scripts/engine/RTSMercenaries.gd")
var failures: Array[String] = []
var sim: Node

func _initialize() -> void:
	call_deferred("_run")

func _check(ok: bool, message: String) -> void:
	if not ok:
		failures.append(message)

func _run() -> void:
	await process_frame
	sim = root.get_node("SimEngine")
	var old_path := OS.get_environment("RTS_CAMPAIGN_PROGRESS_PATH")
	var path := "user://mercenaries-test-%d.cfg" % OS.get_process_id()
	OS.set_environment("RTS_CAMPAIGN_PROGRESS_PATH", path)
	_check(HubData.hired_mercenaries().is_empty(), "A new campaign has no unlocked companies")
	for offer in Mercs.OFFERS:
		_check(not Campaign.mercenary_lock_reason(offer.id, Campaign.profile()).is_empty(), "Fresh contract is locked: " + offer.id)
		_check(not HubData.hire_mercenary(offer.id).ok, "Backend rejects hiring before unlock: " + offer.id)
	for idx in [0, 1, 2]:
		Campaign.save_completion(idx)
	_check(HubData.hired_mercenaries() == ["merc_roadwardens"], "Only the free Rifleman contract unlocks after Hold for Dawn")
	Campaign.save_completion(Campaign.SHRINE)
	_check(Campaign.mercenary_lock_reason("merc_ironbacks", Campaign.profile()).is_empty(), "Relic branch unlocks Breachers")
	_check(not Campaign.mercenary_lock_reason("merc_ashhounds", Campaign.profile()).is_empty(), "Relic win does not unlock the convoy branch's Torchguards")
	var before: int = Campaign.profile().credits
	_check(HubData.hire_mercenary("merc_ironbacks").ok, "Unlocked company can be chartered")
	_check(Campaign.profile().credits == before - 45000 and "merc_ironbacks" in Campaign.profile().mercenaries, "Hiring persists and charges campaign credits")
	_check(not HubData.hire_mercenary("merc_ironbacks").ok and Campaign.profile().credits == before - 45000, "Duplicate hiring cannot charge twice")
	Campaign.save_completion(Campaign.CONTAINMENT)
	_check(Campaign.mercenary_lock_reason("merc_angels", Campaign.profile()).is_empty(), "Alternate Haven branch unlocks the fighter squadron")
	for idx in [Campaign.EVACUATION, Campaign.QUARANTINE, Campaign.RAIL, Campaign.DRILL]:
		Campaign.save_completion(idx)
	for offer in Mercs.OFFERS:
		if offer.id not in Campaign.profile().mercenaries:
			_check(HubData.hire_mercenary(offer.id).ok, "Eligible contract can be hired: " + offer.id)
	_check(HubData.hired_mercenaries().size() == Mercs.OFFERS.size(), "Every eligible hired company persists")
	var profile := Campaign.profile()
	for offer in Mercs.OFFERS:
		_test_deployment(offer, profile)
	Campaign.start_new()
	_check(HubData.hired_mercenaries().is_empty() and Campaign.profile().credits == 0, "New Campaign resets charters and credits")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	OS.set_environment("RTS_CAMPAIGN_PROGRESS_PATH", old_path)
	print("Campaign mercenaries: ", "passed" if failures.is_empty() else failures)
	quit(0 if failures.is_empty() else 1)

func _test_deployment(offer: Dictionary, profile: Dictionary) -> void:
	# Declared mechanics fixture: a paid deployment test budget, no combat.
	_check(sim.start_campaign(Campaign.QUARANTINE, "normal", [], profile).ok, "Starts deployment fixture")
	var post: Dictionary = sim.campaign._named(sim, "settlement_1395")
	var contract = sim.campaign.roadwarden_contract()
	sim.players[1].crystal = 10000
	sim.players[1].aether = 10000
	sim.players[1].supply_cap = 200
	_check(not sim.issue_command([post.tag], offer.ability).ok, "Opening cooldown applies: " + offer.id)
	sim.tick = int(offer.cooldown) * sim.TICK_RATE
	var used: int = sim.players[1].supply_used
	_check(sim.issue_command([post.tag], offer.ability).ok, "Paid squad deploys: " + offer.id)
	_check(sim.players[1].crystal == 10000 - offer.crystal and sim.players[1].aether == 10000 - offer.aether, "Deployment charges resources: " + offer.id)
	_check(sim.players[1].supply_used == used + offer.supply, "Deployment charges supply: " + offer.id)
	var arrivals: Array = sim.units.values().filter(func(unit): return unit.get("mercenary_id") == offer.id)
	_check(arrivals.size() == offer.count, "Correct squad size: " + offer.id)
	if not arrivals.is_empty():
		var unit: Dictionary = arrivals.front()
		var base: Dictionary = root.get_node("RTSData").get_unit_def(unit.unit_type)
		_check(unit.max_hp == roundf(float(base.max_hp) * float(offer.hp_multiplier)), "Veteran health matches offer: " + offer.id)
		_check(is_equal_approx(sim._active_weapon(unit).damage, float(base.weapon.damage) * float(offer.damage_multiplier)), "Veteran weapon matches offer: " + offer.id)
		if offer.unit_id == "howitzer":
			sim._morph_unit_in_place(unit, "howitzer_emplaced")
			_check(is_equal_approx(sim._active_weapon(unit).damage, float(root.get_node("RTSData").get_unit_def("howitzer_emplaced").weapon.damage) * offer.damage_multiplier), "Siege mode retains mercenary firepower")
	var second: Dictionary = sim.spawn_unit("contract_post", 1, post.pos + Vector2(15, 0))
	_check(not sim.issue_command([second.tag], offer.ability).ok, "A second Post cannot bypass the shared cooldown: " + offer.id)
	for call_index in range(1, int(offer.limit)):
		sim.tick += int(offer.cooldown) * sim.TICK_RATE
		_check(sim.issue_command([post.tag], offer.ability).ok, "Next squad becomes available on schedule: " + offer.id)
	sim.tick += int(offer.cooldown) * sim.TICK_RATE
	_check(contract.mercenary_squads_left(offer.id) == 0 and not sim.issue_command([second.tag], offer.ability).ok, "Mission-wide deployment limit cannot be bypassed: " + offer.id)
