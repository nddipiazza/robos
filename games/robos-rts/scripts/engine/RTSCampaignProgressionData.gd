extends RefCounted

const ConfigGraph = preload("res://scripts/engine/RTSConfigGraph.gd")
static var _catalog := ConfigGraph.load_tables(preload("res://config/campaign-progression.json"))
static var CREDITS: Array = _catalog["CREDITS"] + preload("res://scripts/engine/RTSRemainingCampaignData.gd").CREDITS
static var FIELD_INTEL: Dictionary = _catalog["FIELD_INTEL"]
static var UPGRADES: Dictionary = _catalog["UPGRADES"]
static var CONVERSATIONS: Dictionary = _catalog["CONVERSATIONS"]


# Armory entries use credits. Lab entries use earned research thresholds and share a tier choice.
