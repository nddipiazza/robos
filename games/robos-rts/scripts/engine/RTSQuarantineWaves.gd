extends RefCounted

const ConfigGraph = preload("res://scripts/engine/RTSConfigGraph.gd")
static var _catalog := ConfigGraph.load_tables(preload("res://config/quarantine-waves.json"))
static var TIERS: Array = _catalog["TIERS"]

# Night offsets, approach lanes, and counts of melee, ranged, and heavy infected.
