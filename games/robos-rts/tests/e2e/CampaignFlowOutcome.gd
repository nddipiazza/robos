extends "res://scripts/engine/RTSCampaign.gd"

# TEST ONLY: substitute the mission outcome, never its progression/purchase code.
# Nothing in the shipping game loads this script.
var test_awards: Dictionary = {}

func award_all(engine) -> void:
	if quarantine != null:
		quarantine.carriers_announced = true
	var initial := super.snapshot(engine)
	test_awards = {"bonus_done": initial.bonus_total, "extra_done": initial.extra_total,
		"brood_research": 0, "concord_research": 0, "secret_found": mission_index == BROADCAST,
		"markers": [], "cue": {}, "primary": "All mission objectives awarded by test fixture"}
	match mission_index:
		DEFENSE: test_awards.concord_research = artifacts.size()
		EVACUATION: test_awards.brood_research = Evacuation.SAMPLES.size()
		QUARANTINE: test_awards.brood_research = Quarantine.CARRIERS.size()
		REDSTONE: test_awards.brood_research = 3
		SHRINE: test_awards.concord_research = frontier._relics.size()
		SANCTUARY: test_awards.brood_research = mini(3, frontier.COLONIES.size())
		RAIL: test_awards.brood_research = operation._data.samples.size()
		GAS, DRILL: test_awards.concord_research = operation._data.samples.size()
		CONTRACT: test_awards.concord_research = contract._data.relics.size()
		_:
			if remaining != null:
				var data: Dictionary = remaining.data
				for sample in data.get("bonus", []):
					test_awards[str(sample.get("track", "concord")) + "_research"] += 1
				var target_track := "brood" if remaining.kind in ["shrines", "cores", "platforms", "laboratory"] else "concord"
				test_awards[target_track + "_research"] += data.get("bonus_targets", []).size()
				test_awards.concord_research += data.get("power_sites", []).size()
				if remaining.kind in ["fields", "tendrils"]:
					test_awards.concord_research += data.get("sites", []).size()
				if remaining.kind == "containment":
					test_awards.brood_research += mini(3, data.get("sites", []).size())
				if remaining.kind == "prisons":
					test_awards.concord_research += 3
				if remaining.kind == "last_stand":
					test_awards.brood_research += 3
	_finish(engine, true, "Campaign-flow test: immediate victory; all bonuses awarded.")

func snapshot(engine, viewer: int = 0) -> Dictionary:
	var result := super.snapshot(engine, viewer)
	result.merge(test_awards, true)
	return result
