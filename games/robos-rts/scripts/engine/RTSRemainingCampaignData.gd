extends RefCounted

const ConfigGraph = preload("res://scripts/engine/RTSConfigGraph.gd")
static var _catalog := ConfigGraph.load_tables(preload("res://config/remaining-campaign.json"))
static var MISSIONS: Array = ConfigGraph.load_records(
	preload("res://config/remaining-campaign-missions.json"), "RTSCampaignMission").values()
static var CREDITS: Array = _catalog["CREDITS"]
static var PREREQUISITES: Array = _catalog["PREREQUISITES"]
static var BRANCHES: Array = _catalog["BRANCHES"]
static var INTEL: Array = _catalog["INTEL"]
static var UNLOCKS: Array = _catalog["UNLOCKS"]

# Indices are append-only so existing campaign saves and replays remain valid.
const FIRST := 14

static func lock_reason(index: int, completed: Array[String], missions: Array, secret: bool) -> String:
	var local := index - FIRST
	var prerequisite: Dictionary = missions[PREREQUISITES[local]]
	if prerequisite.id not in completed:
		return "Complete " + prerequisite.title
	if index == 17 and not secret:
		return "Recover the secret documents in Airwave Coup"
	if index == 28 and not (missions[26].id in completed or missions[27].id in completed):
		return "Complete Into the Deep or Skybreaker"
	if index in [15, 22, 23, 25]:
		var minimum := {15: 8, 22: 11, 23: 14, 25: 18}
		if completed.size() < minimum[index]:
			return "Complete %d more operations" % (minimum[index] - completed.size())
	return ""
