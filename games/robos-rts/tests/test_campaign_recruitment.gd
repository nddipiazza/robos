extends SceneTree

const Campaign = preload("res://scripts/engine/RTSCampaign.gd")
var _sim: Node
var _failures: Array[String] = []

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	_sim = root.get_node("SimEngine")
	for index in [Campaign.RAIL, Campaign.EVACUATION]:
		_check_handoff(index)
	print("Campaign recruitment: ", "passed" if _failures.is_empty() else _failures)
	quit(int(not _failures.is_empty()))

func _check_handoff(index: int) -> void:
	if not _check(_sim.start_campaign(index).ok, "Campaign %d loads" % index):
		return
	var campaign = _sim.campaign
	var recruit: Dictionary
	var approach: Vector2
	var rally: Vector2
	if index == Campaign.RAIL:
		recruit = campaign._named(_sim, "abandoned_1")
		approach = recruit.pos + Vector2(6, 0)
		rally = recruit.pos + Vector2(3, 0)
	else:
		for unit in _sim.units.values():
			if unit.owner == 0 and unit.unit_type == "rifleman":
				recruit = unit
				break
		approach = recruit.pos + Vector2(0, -6)
		rally = campaign.evacuation.SETTLEMENT + Vector2(0, -4)
	var escort: Dictionary = _sim.spawn_unit("rifleman", 1, approach)
	_sim._rebuild_spatial_grid()
	_sim._refresh_vision()
	var recruit_hp: float = recruit.hp
	var escort_hp: float = escort.hp
	_check(not _sim.issue_command([escort.tag], "attack_target", recruit.pos, recruit.tag).ok,
		"An escort cannot target an unrecruited ally")
	var battle = load("res://scripts/RTSMain.gd").new()
	root.add_child(battle)
	battle.selected_tags.assign([escort.tag])
	battle._issue_smart_right_click(recruit.pos, false)
	_check(not escort.orders.is_empty() and escort.orders.front().type == "move",
		"Right-clicking a neutral recruit moves the escort into recruitment range")
	battle.pending_ability = "attack"
	battle._execute_pending_ability_at(recruit.pos, false)
	_check(not escort.orders.is_empty() and escort.orders.front().type == "attack_move",
		"Attack-clicking a neutral recruit issues a ground attack-move")
	battle.free()
	_sim.issue_command([escort.tag], "stop")
	_sim.step_ticks(32)
	_check(recruit.owner == 0 and recruit.hp == recruit_hp and escort.hp == escort_hp,
		"A nearby neutral guard and escort do not exchange fire before recruitment")

	recruit.attack_state = "windup"
	recruit.attack_target_tag = escort.tag
	recruit.attack_state_timer = 0.0
	escort.pos = rally
	_sim._rebuild_spatial_grid()
	_sim.step_ticks(8)
	if not _check(recruit.owner == 1 and not _sim.is_recruitable_neutral(recruit), "Proximity recruits the unit"):
		return
	_check(recruit.attack_state == "idle" and recruit.attack_target_tag == 0,
		"The recruit's old shot is cleared during the transfer")

	# Model a shot and a queued attack whose target changed sides before they fired.
	var stale := {"type": "attack_target", "target_tag": recruit.tag, "target_pos": recruit.pos}
	escort.orders.assign([stale, stale.merged({"waiting_for_turn": true}), {"type": "move", "target_pos": rally + Vector2(5, 0)}])
	escort.attack_state = "windup"
	escort.attack_target_tag = recruit.tag
	escort.attack_state_timer = 0.0
	_sim.step_ticks(8)
	_check(recruit.hp == recruit_hp and escort.hp == escort_hp and escort.attack_target_tag == 0,
		"A stale shot does no damage after recruitment")
	_check(not escort.orders.is_empty() and escort.orders.front().type == "move",
		"Stale attack orders are discarded and the next movement order stays queued")

func _check(condition: bool, message: String) -> bool:
	if not condition:
		_failures.append(message)
	return condition
