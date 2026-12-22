extends RefCounted

const ConfigGraph = preload("res://scripts/engine/RTSConfigGraph.gd")
static var WEAPONS: Dictionary = ConfigGraph.load_records(
	preload("res://config/attack-effects.json"), "RTSWeaponPresentation", false)

# Presentation only. Attack cadence and damage remain in the simulation.
