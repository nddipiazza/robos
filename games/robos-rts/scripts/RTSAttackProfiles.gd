extends RefCounted

const ConfigGraph = preload("res://scripts/engine/RTSConfigGraph.gd")
static var _catalog := ConfigGraph.load_tables(preload("res://config/attack-effects.json"))
static var WEAPONS: Dictionary = _catalog["WEAPONS"]

# Presentation only. Attack cadence and damage remain in the simulation.
