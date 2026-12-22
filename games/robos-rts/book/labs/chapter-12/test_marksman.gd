extends SceneTree
## The Marksman trains at a Muster Hall and outranges a Rifleman.

const FIXTURE := "res://book/labs/chapter-12/muster-hall-ready.jsonld"
const SECOND := 64

var sim: Node
var failures: Array[String] = []


func _initialize() -> void:
	call_deferred("_run")


func _finish() -> void:
	print("PASS" if failures.is_empty() else "FAIL: %s" % ", ".join(failures))
	quit(0 if failures.is_empty() else 1)


func _first(unit_type: String) -> Dictionary:
	for u in sim.units.values():
		if u.unit_type == unit_type:
			return u
	return {}


func _run() -> void:
	await process_frame
	sim = root.get_node("SimEngine")
	sim.rts_mode = "backend"
	_check(sim.load_scenario_file(FIXTURE).ok, "the fixture loads")
	var hall := _unit("hall")
	var me: Dictionary = sim.players[1]

	var result: Dictionary = sim.issue_command([hall.tag], "train_marksman")
	_check(result.accepted == 1, "the Muster Hall accepts the order")
	_check(me.crystal == 225 and me.aether == 75, "the order costs 75 crystal and 25 aether")

	sim.step_ticks(29 * SECOND)
	_check(_first("marksman").is_empty(), "no Marksman before 30 seconds")
	sim.step_ticks(2 * SECOND)
	var marksman := _first("marksman")
	_check(not marksman.is_empty(), "a Marksman by 31 seconds")
	if marksman.is_empty():
		_finish()
		return
	_check(marksman.max_hp == 40.0, "the Marksman has its own stats")
	var enemy: Dictionary = sim.spawn_unit("rifleman", 2, marksman.pos + Vector2(15, 0))
	sim.issue_command([enemy.tag], "hold_position")
	var start: Vector2 = marksman.pos
	sim.issue_command([marksman.tag], "attack", Vector2.ZERO, enemy.tag)
	sim.step_ticks(4 * SECOND)
	_check(enemy.hp < 45.0, "the Marksman hits a Rifleman 15 away")
	_check(marksman.hp == 40.0, "the Rifleman can't shoot back")
	_check(marksman.pos.distance_to(start) < 0.5, "the Marksman fires without walking closer")
	_finish()


func _unit(id: String) -> Dictionary:
	for u in sim.units.values():
		if u.get("id", "") == id:
			return u
	return {}

func _check(condition: bool, label: String) -> void:
	if not condition:
		failures.append(label)
