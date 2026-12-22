extends SceneTree
## Steady Aim lets a Marksman hit a target it otherwise can't reach.

const FIXTURE := "res://book/labs/chapter-12/muster-hall-ready.jsonld"
const SECOND := 64

var sim: Node
var failures: Array[String] = []


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	await process_frame
	sim = root.get_node("SimEngine")
	sim.rts_mode = "backend"
	_check(sim.load_scenario_file(FIXTURE).ok, "the fixture loads")

	var marksman: Dictionary = sim.spawn_unit("marksman", 1, Vector2(20, 40))
	var enemy: Dictionary = sim.spawn_unit("rifleman", 2, Vector2(39, 40))
	enemy.max_hp = 500.0
	enemy.hp = 500.0
	sim.issue_command([marksman.tag], "hold_position")
	sim.issue_command([enemy.tag], "hold_position")

	sim.step_ticks(3 * SECOND)
	_check(enemy.hp == enemy.max_hp, "without Steady Aim the Rifleman is out of reach")

	var result: Dictionary = sim.issue_command([marksman.tag], "steady_aim")
	_check(result.accepted == 1, "the Marksman takes the order")
	sim.step_ticks(2 * SECOND)
	_check(enemy.hp < enemy.max_hp, "with Steady Aim the Marksman hits it")

	result = sim.issue_command([marksman.tag], "steady_aim")
	_check(result.accepted == 0, "a second Steady Aim is refused while it recharges")
	_check(sim.steady_aim_block_reason(marksman) == "Steady Aim is recharging.", "the reason says why")

	sim.step_ticks(5 * SECOND)
	var hp_after_aim: float = enemy.hp
	sim.step_ticks(3 * SECOND)
	_check(enemy.hp == hp_after_aim, "after 6 seconds the extra range is gone")

	sim.step_ticks(11 * SECOND)
	_check(sim.issue_command([marksman.tag], "steady_aim").accepted == 1, "after 20 seconds it works again")
	_check(sim.issue_command([enemy.tag], "steady_aim").accepted == 0, "a Rifleman can't use it")
	_finish()


func _finish() -> void:
	print("PASS" if failures.is_empty() else "FAIL: %s" % ", ".join(failures))
	quit(0 if failures.is_empty() else 1)


func _check(condition: bool, label: String) -> void:
	if not condition:
		failures.append(label)
