extends RefCounted

const ConfigGraph = preload("res://scripts/engine/RTSConfigGraph.gd")
static var _catalog := ConfigGraph.load_tables(preload("res://config/evacuation-waves.json"))
static var CHECKPOINTS: Array = _catalog["CHECKPOINTS"]
static var CONVOYS: Array = _catalog["CONVOYS"]

# Wave counts are ordered Casual, Normal, Hard, and Brutal.
# Causeway checkpoints and encounter counts come from THanson01.

# Each encounter has a checkpoint index, entry kind, position, and roster.
# Tunnel encounters also carry the number of timed packs.
