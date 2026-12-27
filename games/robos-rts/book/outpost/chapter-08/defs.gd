class_name Defs
extends RefCounted
## Indexes the unit and building records in units.json by gameplay ID.
##
## building  true for things that never move
## radius    how much ground it covers, in map units
## speed     map units per second (units only)
## cost      crystal paid when it is ordered
## supply    supply it uses (units) / provides (buildings)
## seconds   how long it takes to train or to build
## hotkey    the key that orders it
## builds    building kinds a worker can place
## trains    unit kinds a building can train
## hp        health; at 0 it is destroyed
## damage    health one hit takes away (units only)
## range     how far apart the two edges may be for a hit to land
## windup    seconds of aiming before the hit lands
## cooldown  seconds after a hit before the next windup can start

const UNIT_CATALOG = preload("res://units.json")
static var KINDS := _load_kinds()

static func _load_kinds() -> Dictionary:
	var kinds := {}
	for record in UNIT_CATALOG.data["@graph"]:
		var kind: Dictionary = record.duplicate(true)
		for field in ["cost", "supply", "hp", "damage"]:
			if kind.has(field):
				kind[field] = int(kind[field])
		kinds[kind.id] = kind
	return kinds