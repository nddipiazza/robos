extends SceneTree
## A Provision Silo needs some clear ground around a crystal field.
## This test pins down how much, and checks that a legal Silo gets built.

const FIXTURE := "res://book/labs/chapter-11/silo-near-crystal.jsonld"

var sim: Node
var failures: Array[String] = []


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	await process_frame
	sim = root.get_node("SimEngine")
	sim.rts_mode = "backend"
	var loaded: Dictionary = sim.load_scenario_file(FIXTURE)
	if not loaded.ok:
		printerr(loaded)
		quit(1)
		return

	var pioneer := _unit("builder")
	var crystal := _deposit("crystal")
	var player: Dictionary = sim.players[1]

	var too_close: Vector2 = crystal.pos - Vector2(3.3, 0)
	var result: Dictionary = sim.issue_command([pioneer.tag], "build_silo", too_close)
	_check(not result.ok, "a Silo 3.3 from the crystal is refused")
	_check(pioneer.orders.is_empty(), "the refused Silo leaves no order behind")
	_check(player.crystal == 300, "the refused Silo costs nothing")

	var just_clear: Vector2 = crystal.pos - Vector2(3.4, 0)
	result = sim.issue_command([pioneer.tag], "build_silo", just_clear)
	_check(result.ok, "a Silo 3.4 from the crystal is accepted")
	_check(player.crystal == 200, "the accepted Silo is paid for at once")

	var cancellation: Dictionary = sim.issue_command([pioneer.tag], "cancel_construction")
	_check(cancellation.ok and pioneer.orders.is_empty(), "a pending Silo can be cancelled")
	_check(player.crystal == 300 and _first_of_type("silo").is_empty(),
		"cancelling before the foundation refunds the full payment")
	result = sim.issue_command([pioneer.tag], "build_silo", just_clear)
	_check(result.ok and player.crystal == 200, "placing again takes a single payment")

	sim.step_ticks(40 * sim.TICK_RATE)
	var silo := _first_of_type("silo")
	_check(not silo.is_empty() and silo.build_progress >= 1.0, "the Silo finishes within 40 seconds")
	_check(player.supply_cap == 8, "the finished Silo adds 8 supply")

	print("PASS: Silo spacing" if failures.is_empty() else "FAIL: %s" % ", ".join(failures))
	quit(0 if failures.is_empty() else 1)


func _check(ok: bool, what: String) -> void:
	if not ok:
		failures.append(what)


func _unit(id: String) -> Dictionary:
	for u in sim.units.values():
		if u.get("id", "") == id:
			return u
	return {}


func _deposit(id: String) -> Dictionary:
	for d in sim.resources.values():
		if d.get("id", "") == id:
			return d
	return {}


func _first_of_type(unit_type: String) -> Dictionary:
	for u in sim.units.values():
		if u.unit_type == unit_type:
			return u
	return {}
