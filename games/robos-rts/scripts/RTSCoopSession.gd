extends Node

signal changed
signal room_event(kind: String, data: Dictionary)

const MISSION_PATH := "res://scenarios/lantern-vault-ravine.jsonld"
const DEFAULT_PORT := 18195
const PROTOCOL_VERSION := 6
const SNAPSHOT_INTERVAL := 0.1
const KEYFRAME_INTERVAL := 1.0
const SNAPSHOT_CHUNK_BYTES := 1100
const MAX_SNAPSHOT_CHUNKS := 128
const MAX_SNAPSHOT_BYTES := 4 * 1024 * 1024
const EXTRA_COOP_ORDERS := [
	"attack_move", "attack_target", "force_attack", "follow", "enter_bunker",
	"cancel_training", "undo_queued_order", "reset_rally", "fill_gas",
	"resume_construction", "cancel_queued_build", "cancel_construction", "return_cargo", "repair", "unload_bunker",
	"calldown_harrier_strike", "calldown_flagship_starfall",
	"calldown_power_matrix", "calldown_orbital_lance", "calldown_aegis_overcharge", "calldown_solar_barrage",
]

var status := ""
var role := ""
var watching_ai := false
var configured_commanders: Dictionary = {}
var guest_id := 0
var run_id := 0
var ready_to_play := false
var _transport: ENetMultiplayerPeer
var _previous_pause := false
var _sent_finished := false
var _snapshot_clock := 0.0
var _keyframe_clock := 0.0
var _snapshot_number := 0
var _last_snapshot := 0
var _pending_snapshot := 0
var _chunks: Array[PackedByteArray] = []
var _received_chunks := 0
var _frame_targets: Dictionary = {}
var _frame_altitudes: Dictionary = {}
var _blend_remaining := 0.0
var _last_event := 0
var _command_budget: Dictionary = {}
var _join_deadline := 0
var _server_port := DEFAULT_PORT
var _seat := 1
var _join_ticket := ""
var _joined_dedicated := false
var _remote_seats: Dictionary = {}
var _pending_peers: Dictionary = {}
var _loaded_peers: Dictionary = {}
var _room_tickets: Array = []
var _room_settings: Dictionary = {}

func _ready() -> void:
	multiplayer.connected_to_server.connect(_on_connected)
	multiplayer.connection_failed.connect(_on_connection_failed)
	multiplayer.server_disconnected.connect(_on_server_disconnected)
	multiplayer.peer_connected.connect(_on_peer_connected)
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	SimEngine.notice.connect(_on_notice)

func active() -> bool:
	return _transport != null

func seat() -> int:
	return _seat

func host(port: int) -> bool:
	if active() or port < 1 or port > 65535:
		return false
	var peer := ENetMultiplayerPeer.new()
	var error := peer.create_server(port, 1)
	if error != OK:
		_set_status("Could not host on UDP port %d (%s)." % [port, error_string(error)])
		return false
	_server_port = port
	_connect_peer(peer, "host")
	_set_status("Waiting for your partner on UDP port %d." % port)
	return true

func join_hosted(invite: String) -> bool:
	var pattern := RegEx.new()
	pattern.compile("^([a-zA-Z0-9.-]+|\\[[0-9A-Fa-f:]+\\]):([0-9]{1,5})/([0-9a-f]{32})$")
	var parsed := pattern.search(invite.strip_edges())
	if parsed == null:
		_set_status("Paste the full seat invite from RobOS Game Server.")
		return false
	return join(parsed.get_string(1).trim_prefix("[").trim_suffix("]"), int(parsed.get_string(2)), parsed.get_string(3))

func serve(port: int, tickets: Array, settings: Dictionary) -> bool:
	if active() or port < 1 or port > 65535 or tickets.size() != 2 or tickets[0] == tickets[1]:
		return false
	var peer := ENetMultiplayerPeer.new()
	if peer.create_server(port, 2) != OK:
		return false
	_room_tickets = tickets
	_room_settings = settings
	_connect_peer(peer, "dedicated")
	room_event.emit("ready", {})
	return true

func join(address: String, port: int, ticket: String = "") -> bool:
	address = address.strip_edges()
	if active() or address.is_empty() or port < 1 or port > 65535:
		_set_status("Enter a host address and a port from 1 to 65535.")
		return false
	var peer := ENetMultiplayerPeer.new()
	var error := peer.create_client(address, port)
	if error != OK:
		_set_status("Could not connect to %s (%s)." % [address, error_string(error)])
		return false
	_connect_peer(peer, "guest")
	_join_ticket = ticket
	_join_deadline = Time.get_ticks_msec() + 15000
	_set_status("Connecting to %s on UDP port %d…" % [address, port])
	return true

func _connect_peer(peer: ENetMultiplayerPeer, new_role: String) -> void:
	_previous_pause = SimEngine.paused
	SimEngine.paused = true
	SimEngine.remote_replica = new_role == "guest"
	role = new_role
	_transport = peer
	multiplayer.multiplayer_peer = peer

func has_human_partner() -> bool:
	if role == "host":
		return guest_id > 0
	if role == "dedicated":
		return _remote_seats.size() >= 2
	return role == "guest" and not _joined_dedicated

func can_start() -> bool:
	if not active():
		return true
	if role == "dedicated":
		return run_id == 0 and _remote_seats.size() >= 1
	if role == "guest":
		return _joined_dedicated and _join_deadline == 0 and run_id == 0
	return role == "host" and (run_id == 0 or SimEngine.match_state.get("status") == "finished")

func can_restart() -> bool:
	return not active() or role == "host"

func restart_mission(seed_value: int = -1) -> bool:
	if not SimEngine.is_coop() or not can_restart():
		return false
	var diff := str(SimEngine.match_state.get("difficulty", "medium"))
	var intensity := int(SimEngine.match_state.get("intensity", 0))
	var active_cmds: Dictionary = (SimEngine.match_state.get("coop_commanders", {}) as Dictionary).duplicate(true)
	if not active():
		var prev_speed := SimEngine.sim_speed
		var ok := start_match(diff, intensity, seed_value, watching_ai, active_cmds)
		if ok:
			SimEngine.sim_speed = prev_speed
		return ok
	return _launch_authority_run(diff, intensity, seed_value, active_cmds)

func start_match(difficulty: String, intensity: int, seed_value: int = -1, watch_ai: bool = false, commanders: Dictionary = {}) -> bool:
	if not can_start():
		return false
	var effective_cmds: Dictionary = commanders.duplicate(true) if not commanders.is_empty() else configured_commanders.duplicate(true)
	var conflict := SimEngine.CoopCommanders.commander_conflict(effective_cmds)
	if not conflict.is_empty():
		_set_status(conflict)
		return false
	if has_node("/root/RTSReplay"):
		get_node("/root/RTSReplay").stop_playback()
	if not active():
		if seed_value < 0:
			seed_value = int(Time.get_unix_time_from_system() * 1000.0) + Time.get_ticks_msec()
		_seat = 1
		watching_ai = watch_ai
		var solo_result := _load_mission(difficulty, intensity, seed_value, effective_cmds)
		if not solo_result.get("ok", false):
			watching_ai = false
			_set_status(str(solo_result.get("error", "Could not load the mission.")))
			return false
		SimEngine.match_state["watching_ai"] = watch_ai
		if watch_ai:
			if effective_cmds.is_empty():
				SimEngine.players[1].name = "AI Commander 1"
				SimEngine.players[2].name = "AI Commander 2"
			else:
				SimEngine.players[1].name = "AI · " + str(SimEngine.players[1].name)
				SimEngine.players[2].name = "AI · " + str(SimEngine.players[2].name)
			RTSCommanderAI.set_coop_partner(1, true, difficulty)
			RTSCommanderAI.set_coop_partner(2, true, difficulty)
			SimEngine.paused = false
			_set_status("Watching two AI Commanders defend The Lantern Vault.")
		else:
			RTSCommanderAI.set_coop_partner(1, false, difficulty)
			RTSCommanderAI.set_coop_partner(2, true, difficulty)
			SimEngine.paused = false
			_set_status("Playing The Lantern Vault with an AI partner.")
		if has_node("/root/RTSReplay"):
			get_node("/root/RTSReplay").sync_recording_metadata()
		return true
	watching_ai = false
	if role == "guest" and _joined_dedicated:
		_set_status("Starting hosted mission with an AI partner…")
		_request_start.rpc_id(1)
		return true
	return _launch_authority_run(difficulty, intensity, seed_value, effective_cmds)

func _launch_authority_run(difficulty: String, intensity: int, seed_value: int = -1, commanders: Dictionary = {}) -> bool:
	if seed_value < 0:
		seed_value = int(Time.get_unix_time_from_system() * 1000.0) + Time.get_ticks_msec()
	var result := _load_mission(difficulty, intensity, seed_value, commanders)
	if not result.get("ok", false):
		_set_status(str(result.get("error", "Could not load the mission.")))
		return false
	run_id += 1
	ready_to_play = false
	_loaded_peers.clear()
	_sent_finished = false
	_snapshot_clock = 0.0
	_keyframe_clock = KEYFRAME_INTERVAL
	_snapshot_number = 0
	_configure_authority_ai(difficulty)
	if _remote_seats.is_empty():
		_activate_playing()
		return true
	_set_status("Loading The Lantern Vault…")
	for id in _remote_seats:
		_begin_match.rpc_id(id, run_id, difficulty, intensity, seed_value, commanders)
	return true

func _configure_authority_ai(difficulty: String) -> void:
	var human_seats: Array = []
	if role == "host":
		human_seats.append(1)
		if guest_id > 0:
			human_seats.append(2)
	elif role == "dedicated":
		human_seats = _remote_seats.values()
	for s in [1, 2]:
		RTSCommanderAI.set_coop_partner(s, not (s in human_seats), difficulty)

func _activate_playing() -> void:
	ready_to_play = true
	SimEngine.paused = false
	for id in _remote_seats:
		_room_playing.rpc_id(id, run_id)
	if role == "dedicated":
		room_event.emit("started", {"players": _remote_seats.size()})
	var ai_active: bool = not SimEngine.match_state.get("ai_seats", []).is_empty()
	_set_status("The Lantern Vault is in progress (AI partner active)." if ai_active else "The Lantern Vault is in progress.")

func _load_mission(difficulty: String, intensity: int, seed_value: int, commanders: Dictionary = {}) -> Dictionary:
	var data = JSON.parse_string(FileAccess.get_file_as_string(MISSION_PATH))
	if data is not Dictionary:
		return {"ok": false, "error": "The Lantern Vault mission file could not be read."}
	data.merge({"difficulty": difficulty, "intensity": intensity, "seed": seed_value, "paused": true}, true)
	if not commanders.is_empty():
		data["coop_commanders"] = commanders.duplicate(true)
	return SimEngine.load_scenario_dict(data)

func leave() -> void:
	if active() and role == "host" and guest_id > 0:
		if run_id > 0 and SimEngine.is_coop() and SimEngine.match_state.get("status") == "playing":
			_host_dropped.rpc_id(guest_id)
		else:
			_session_closed.rpc_id(guest_id, "The host closed the session.")
		# Send the reason before closing. Loss of the transport is also handled on the guest.
		multiplayer.multiplayer_peer.poll()
	var both_gone := role == "host" and guest_id == 0
	_close("Left the co-op session.", "all_players_disconnected" if both_gone else "partner_disconnected")

func _close(message: String, end_reason: String = "partner_disconnected") -> void:
	if active():
		if run_id > 0 and SimEngine.is_coop():
			if SimEngine.match_state.status == "playing":
				SimEngine._finish_match(3, end_reason)
			SimEngine.paused = true
		else:
			SimEngine.paused = _previous_pause
		var transport := _transport
		_transport = null
		multiplayer.multiplayer_peer = null
		transport.close()
	SimEngine.remote_replica = false
	guest_id = 0
	run_id = 0
	ready_to_play = false
	_join_deadline = 0
	_snapshot_clock = 0.0
	_command_budget.clear()
	_remote_seats.clear()
	_pending_peers.clear()
	_loaded_peers.clear()
	_room_tickets.clear()
	_room_settings.clear()
	_seat = 1
	_join_ticket = ""
	_joined_dedicated = false
	_frame_targets.clear()
	_frame_altitudes.clear()
	_chunks.clear()
	watching_ai = false
	role = ""
	_set_status(message)

func _continue_after_host_drop() -> void:
	for tag in _frame_targets:
		if SimEngine.units.has(tag):
			SimEngine.units[tag].pos = _frame_targets[tag]
	for tag in _frame_altitudes:
		if SimEngine.units.has(tag):
			SimEngine.units[tag].flight_height = _frame_altitudes[tag]
	for u in SimEngine.units.values():
		if not u.has("path"):
			u["path"] = []
	if active():
		var transport := _transport
		_transport = null
		multiplayer.multiplayer_peer = null
		transport.close()
	SimEngine.remote_replica = false
	guest_id = 0
	run_id = 0
	ready_to_play = false
	_join_deadline = 0
	_snapshot_clock = 0.0
	_command_budget.clear()
	_remote_seats.clear()
	_pending_peers.clear()
	_loaded_peers.clear()
	_room_tickets.clear()
	_room_settings.clear()
	_join_ticket = ""
	_joined_dedicated = false
	_frame_targets.clear()
	_frame_altitudes.clear()
	_chunks.clear()
	role = ""
	if SimEngine.coop_mission != null:
		SimEngine.coop_mission.sync_after_replica_promotion(SimEngine)
	SimEngine.nav_dirty = true
	SimEngine._recompute_supplies()
	var diff := str(SimEngine.match_state.get("difficulty", "medium"))
	RTSCommanderAI.set_coop_partner(1, true, diff)
	SimEngine.paused = false
	SimEngine.notice.emit(_seat, "Partner disconnected · AI Commander took control.", "warn")
	_set_status("Partner disconnected · Continuing with AI Commander.")

func _set_status(message: String) -> void:
	status = message
	changed.emit()

func _on_connected() -> void:
	_set_status("Verifying the co-op connection…")
	_hello.rpc_id(1, PROTOCOL_VERSION, _join_ticket)
	_join_ticket = ""

func _on_connection_failed() -> void:
	_close("Could not reach the host. Check the address and UDP port.")

func _on_server_disconnected() -> void:
	if not active():
		return
	if role == "guest" and not _joined_dedicated and run_id > 0 and SimEngine.is_coop() and SimEngine.match_state.get("status") == "playing":
		_continue_after_host_drop()
		return
	_close("Disconnected from the host.")

func _on_peer_connected(peer_id: int) -> void:
	if role == "dedicated" or role == "host":
		_pending_peers[peer_id] = Time.get_ticks_msec() + 6000

func _on_peer_disconnected(peer_id: int) -> void:
	_pending_peers.erase(peer_id)
	_command_budget.erase(peer_id)
	_loaded_peers.erase(peer_id)
	if not _remote_seats.has(peer_id):
		return
	var dropped_seat := int(_remote_seats[peer_id])
	_remote_seats.erase(peer_id)
	if role == "dedicated":
		room_event.emit("players", {"count": _remote_seats.size()})
		if run_id == 0:
			return
		if _remote_seats.is_empty():
			if SimEngine.match_state.get("status") == "playing":
				SimEngine._finish_match(3, "all_players_disconnected")
			ready_to_play = true
			return
		if SimEngine.match_state.get("status") == "playing":
			RTSCommanderAI.set_coop_partner(dropped_seat, true, str(SimEngine.match_state.get("difficulty", "medium")))
			if not ready_to_play and _loaded_peers.size() == _remote_seats.size():
				_activate_playing()
			SimEngine.notice.emit(3 - dropped_seat, "Partner disconnected · AI Commander took control.", "warn")
		return
	guest_id = 0
	if run_id > 0 and SimEngine.is_coop() and SimEngine.match_state.get("status") == "playing":
		RTSCommanderAI.set_coop_partner(2, true, str(SimEngine.match_state.get("difficulty", "medium")))
		if not ready_to_play:
			_activate_playing()
		SimEngine.notice.emit(1, "Partner disconnected · AI Commander took control.", "warn")
		_set_status("Partner disconnected · AI Commander took over Seat 2.")
		return
	ready_to_play = false
	_set_status("Partner disconnected. Waiting on UDP port %d (or start with AI)." % _server_port)

@rpc("any_peer", "reliable")
func _hello(version: int, ticket: String) -> void:
	var sender := multiplayer.get_remote_sender_id()
	if sender <= 1 or not _pending_peers.has(sender):
		return
	if version != PROTOCOL_VERSION:
		_session_closed.rpc_id(sender, "Your game and the host use different co-op protocol versions.")
		return
	var assigned := 2
	if role == "dedicated":
		assigned = _room_tickets.find(ticket) + 1
		if run_id > 0 or assigned < 1 or assigned in _remote_seats.values():
			_session_closed.rpc_id(sender, "Seat invite is invalid, already in use, or the room has started.")
			return
	elif role != "host" or guest_id != 0 or ticket != "" or (run_id > 0 and SimEngine.match_state.get("status") == "playing"):
		_session_closed.rpc_id(sender, "This direct game does not accept a hosted seat invite.")
		return
	_pending_peers.erase(sender)
	_remote_seats[sender] = assigned
	_joined_lobby.rpc_id(sender, assigned, role == "dedicated")
	if role == "dedicated":
		room_event.emit("players", {"count": _remote_seats.size()})
		if run_id == 0 and _remote_seats.size() == _room_tickets.size():
			start_match(str(_room_settings.difficulty), int(_room_settings.intensity))
	else:
		guest_id = sender
		_set_status("Partner connected. Choose a difficulty and start the mission.")

@rpc("any_peer", "call_remote", "reliable", 1)
func _request_start() -> void:
	var sender := multiplayer.get_remote_sender_id()
	if role == "dedicated" and _remote_seats.has(sender) and run_id == 0 and can_start():
		start_match(str(_room_settings.difficulty), int(_room_settings.intensity))

@rpc("authority", "reliable")
func _joined_lobby(assigned: int, dedicated: bool) -> void:
	_seat = assigned
	_joined_dedicated = dedicated
	_join_deadline = 0
	_set_status("Seat %d reserved. Waiting for your partner, or start with an AI partner." % assigned if dedicated else "Connected. Waiting for the host to start The Lantern Vault.")

@rpc("authority", "reliable")
func _session_closed(message: String) -> void:
	_close(message)

@rpc("authority", "reliable")
func _host_dropped() -> void:
	if role == "guest" and not _joined_dedicated and run_id > 0 and SimEngine.is_coop() and SimEngine.match_state.get("status") == "playing":
		_continue_after_host_drop()
	else:
		_close("The host closed the session.")

@rpc("authority", "reliable")
func _begin_match(new_run: int, difficulty: String, intensity: int, seed_value: int, commanders: Dictionary = {}) -> void:
	if role != "guest" or new_run <= run_id:
		return
	var result := _load_mission(difficulty, intensity, seed_value, commanders)
	if not result.get("ok", false):
		_close("The mission could not be loaded. Check that both players have the same build.")
		return
	run_id = new_run
	_last_event = 0
	_last_snapshot = 0
	_pending_snapshot = 0
	_chunks.clear()
	_frame_targets.clear()
	_frame_altitudes.clear()
	_blend_remaining = 0.0
	ready_to_play = false
	_set_status("Waiting for commanders to load…")
	_acknowledge_match.rpc_id(1, run_id)

# Share the reliable order channel so early commands cannot overtake the acknowledgment.
@rpc("any_peer", "call_remote", "reliable", 1)
func _acknowledge_match(match_id: int) -> void:
	var sender := multiplayer.get_remote_sender_id()
	if not _remote_seats.has(sender) or run_id == 0 or match_id != run_id or ready_to_play:
		return
	_loaded_peers[sender] = true
	if _loaded_peers.size() != _remote_seats.size():
		return
	_activate_playing()

@rpc("authority", "reliable")
func _room_playing(match_id: int) -> void:
	if role != "guest" or match_id != run_id:
		return
	ready_to_play = true
	SimEngine.paused = false
	_set_status("The Lantern Vault is in progress.")

func issue_order(tags: Array, command: String, pos: Vector2, target: int, extra: String, queued: bool) -> Dictionary:
	if not active() or run_id == 0 or not ready_to_play:
		return {"ok": false, "accepted": 0}
	if role == "host":
		return _apply_order(1, tags, command, pos, target, extra, queued)
	if SimEngine.match_state.status != "playing":
		return {"ok": false, "accepted": 0}
	_submit_order.rpc_id(1, run_id, tags, command, pos, target, extra, queued)
	return {"ok": true, "accepted": tags.size()}

@rpc("any_peer", "call_remote", "reliable", 1)
func _submit_order(match_id: int, tags: Array, command: String, pos: Vector2, target: int, extra: String, queued: bool) -> void:
	var sender := multiplayer.get_remote_sender_id()
	if not _remote_seats.has(sender) or match_id != run_id or not ready_to_play:
		return
	var now := Time.get_ticks_msec()
	var budget: Vector2i = _command_budget.get(sender, Vector2i.ZERO)
	if now - budget.x >= 1000:
		budget = Vector2i(now, 0)
	budget.y += 1
	_command_budget[sender] = budget
	if budget.y <= 60:
		_apply_order(_remote_seats[sender], tags, command, pos, target, extra, queued)

func _apply_order(owner: int, tags: Array, command: String, pos: Vector2, target: int, extra: String, queued: bool) -> Dictionary:
	var rejected := {"ok": false, "accepted": 0}
	if tags.size() > 200 or command.length() > 64 or extra.length() > 24 or not pos.is_finite():
		return rejected
	if pos.x < 0 or pos.x > SimEngine.map_width or pos.y < 0 or pos.y > SimEngine.map_height:
		return rejected
	if command not in EXTRA_COOP_ORDERS and RTSData.get_ability_def(command).is_empty():
		return rejected
	if command == "cancel_training" and not extra.is_empty() and not extra.is_valid_int():
		return rejected
	var required: String = "attack" if command in ["attack_move", "attack_target", "force_attack"] else command
	var owned: Dictionary = {}
	for tag in tags:
		if tag is not int:
			return rejected
		var unit: Dictionary = SimEngine.units.get(tag, {})
		if unit.is_empty() or unit.owner != owner or (queued and unit.orders.size() >= 32):
			continue
		if command in EXTRA_COOP_ORDERS and command not in ["attack_move", "attack_target", "force_attack"]:
			owned[tag] = true
		else:
			var abilities: Array = SimEngine.units[tag].get("abilities", RTSData.get_unit_def(unit.unit_type).get("abilities", []))
			if required in abilities or unit.unit_type == "research_module":
				owned[tag] = true
	if owned.is_empty():
		return rejected
	return SimEngine.issue_command(owned.keys(), command, pos, target, extra, queued)

func surrender() -> void:
	if not active() or not ready_to_play:
		return
	if role == "host":
		SimEngine.surrender(1)
	else:
		_yield_match.rpc_id(1, run_id)

@rpc("any_peer", "call_remote", "reliable", 1)
func _yield_match(match_id: int) -> void:
	var sender := multiplayer.get_remote_sender_id()
	if _remote_seats.has(sender) and match_id == run_id and ready_to_play:
		SimEngine.surrender(_remote_seats[sender])

func _on_notice(owner: int, message: String, kind: String) -> void:
	if ready_to_play:
		for id in _remote_seats:
			if _remote_seats[id] == owner:
				_notice.rpc_id(id, run_id, message, kind)

@rpc("authority", "reliable")
func _notice(match_id: int, message: String, kind: String) -> void:
	if run_id == match_id:
		SimEngine.notice.emit(_seat, message, kind)

func _process(delta: float) -> void:
	if not active():
		return
	if _join_deadline > 0 and Time.get_ticks_msec() >= _join_deadline:
		_on_connection_failed()
		return
	if role == "guest":
		_interpolate_units(delta)
		return
	for id in _pending_peers.keys():
		if Time.get_ticks_msec() >= _pending_peers[id]:
			_pending_peers.erase(id)
			_transport.disconnect_peer(id)
	if not ready_to_play:
		return
	_snapshot_clock += delta
	_keyframe_clock += delta
	var finished: bool = SimEngine.match_state.status == "finished"
	if finished and _sent_finished:
		return
	if not finished and _snapshot_clock < SNAPSHOT_INTERVAL:
		return
	_snapshot_clock = 0.0
	_snapshot_number += 1
	var state := _pack_state()
	if finished:
		_sent_finished = true
		for id in _remote_seats:
			_keyframe.rpc_id(id, run_id, _snapshot_number, state)
		if role == "dedicated":
			var match_state: Dictionary = SimEngine.match_state
			room_event.emit("finished", {"result": {"winner": match_state.winner, "reason": match_state.reason,
				"finishedTick": match_state.finished_tick, "wave": match_state.wave, "seed": match_state.seed}})
		_set_status("Mission ended. Start another round or leave co-op.")
	elif _keyframe_clock >= KEYFRAME_INTERVAL:
		_keyframe_clock = 0.0
		for id in _remote_seats:
			_keyframe.rpc_id(id, run_id, _snapshot_number, state)
	else:
		var count := ceili(float(state.size()) / SNAPSHOT_CHUNK_BYTES)
		if count <= MAX_SNAPSHOT_CHUNKS:
			for index in count:
				var offset := index * SNAPSHOT_CHUNK_BYTES
				var chunk := state.slice(offset, offset + SNAPSHOT_CHUNK_BYTES)
				for id in _remote_seats:
					_snapshot_chunk.rpc_id(id, run_id, _snapshot_number, index, count, chunk)

func _pack_state() -> PackedByteArray:
	var entities: Dictionary = {}
	for tag in SimEngine.units:
		var unit: Dictionary = SimEngine.units[tag].duplicate()
		unit.erase("path")
		entities[tag] = unit
	var deposits: Dictionary = {}
	for tag in SimEngine.resources:
		deposits[tag] = SimEngine.resources[tag].amount
	return var_to_bytes({
		"tick": SimEngine.tick, "match": SimEngine.match_state, "players": SimEngine.players,
		"units": entities, "deposits": deposits, "events": SimEngine.recent_events.slice(-40),
		"sweeps": SimEngine.vision._sweeps if SimEngine.vision != null else [],
	}).compress(FileAccess.COMPRESSION_DEFLATE)

@rpc("authority", "call_remote", "unreliable", 2)
func _snapshot_chunk(match_id: int, number: int, index: int, count: int, chunk: PackedByteArray) -> void:
	if match_id != run_id or number <= _last_snapshot or number < _pending_snapshot:
		return
	if count < 1 or count > MAX_SNAPSHOT_CHUNKS or index < 0 or index >= count or chunk.size() > SNAPSHOT_CHUNK_BYTES:
		return
	if number > _pending_snapshot:
		_pending_snapshot = number
		_chunks.clear()
		_chunks.resize(count)
		_received_chunks = 0
	if count != _chunks.size() or not _chunks[index].is_empty():
		return
	_chunks[index] = chunk
	_received_chunks += 1
	if _received_chunks == count:
		var payload := PackedByteArray()
		for part in _chunks:
			payload.append_array(part)
		_apply_snapshot(match_id, number, payload)

@rpc("authority", "reliable")
func _keyframe(match_id: int, number: int, payload: PackedByteArray) -> void:
	_apply_snapshot(match_id, number, payload)
	if run_id == match_id and SimEngine.match_state.status == "finished":
		_set_status("Mission ended. Use a new seat invite for another hosted match." if _joined_dedicated else "Mission ended. The host can start another round.")

func _apply_snapshot(match_id: int, number: int, payload: PackedByteArray) -> void:
	if role != "guest" or run_id != match_id or number <= _last_snapshot:
		return
	var raw := payload.decompress_dynamic(MAX_SNAPSHOT_BYTES, FileAccess.COMPRESSION_DEFLATE)
	if raw.is_empty():
		return
	var state = bytes_to_var(raw)
	if state is not Dictionary or state.get("tick", -1) < SimEngine.tick:
		return
	_last_snapshot = number
	var was_finished: bool = str(SimEngine.match_state.get("status", "")) == "finished"
	var previous_tick: int = SimEngine.tick
	SimEngine.tick = state.tick
	SimEngine.sim_time = state.tick * SimEngine.TICK_DT
	SimEngine.match_state = state.match
	SimEngine.players = state.players
	for tag in state.deposits:
		if SimEngine.resources.has(tag):
			SimEngine.resources[tag].amount = state.deposits[tag]
	for tag in SimEngine.units:
		if not state.units.has(tag):
			if bool(SimEngine.units[tag].get("is_structure", false)):
				SimEngine.nav_dirty = true
			SimEngine.unit_destroyed.emit(SimEngine.units[tag])
	_frame_targets.clear()
	_frame_altitudes.clear()
	for tag in state.units:
		var unit: Dictionary = state.units[tag]
		var previous: Dictionary = SimEngine.units.get(tag, {})
		if previous.is_empty() and str(unit.get("unit_type", "")) == "vault_borer" and float(unit.get("hp", 0.0)) > 0.0 and state.match.status == "playing":
			SimEngine.ability_triggered.emit(unit, "vault_borer_emerge", unit.pos)
		if not previous.is_empty():
			if (bool(unit.get("is_destructible_rock", false)) or str(unit.get("unit_type", "")) == "shale_barrier") and unit.hp < previous.hp:
				SimEngine.rock_attacked.emit(int(unit.tag), int(unit.get("last_rock_attacker_owner", 3)), unit.pos)
			elif (unit.owner == _seat or str(unit.get("unit_type", "")) == "lantern_temple") and (unit.hp < previous.hp or unit.shields < previous.shields):
				SimEngine.unit_damaged.emit(_seat, unit.pos)
			if previous.pos.distance_to(unit.pos) < 10.0 and state.match.status == "playing":
				_frame_targets[tag] = unit.pos
				unit.pos = previous.pos
			if previous.has("harrier_descent") and state.match.status == "playing":
				_frame_altitudes[tag] = unit.flight_height
				unit.flight_height = previous.flight_height
	SimEngine.units = state.units
	if SimEngine.vision != null:
		var sweeps: Array = state.get("sweeps", [])
		if not sweeps.is_empty() or not SimEngine.vision._sweeps.is_empty():
			SimEngine.vision._sweeps.assign(sweeps)
			SimEngine._update_vision_cells()
	for blast in SimEngine.active_borer_blasts():
		if int(blast.starts) > previous_tick:
			var source: Dictionary = SimEngine.units.get(blast.source.tag, blast.source)
			SimEngine.emit_borer_blast_impact(source, blast)
	_blend_remaining = SNAPSHOT_INTERVAL
	var prev_event := _last_event
	for event in state.events:
		if not event is Dictionary:
			continue
		var ev_key := int(event.get("event_id", event.get("tick", -1)))
		if ev_key <= prev_event:
			continue
		_last_event = maxi(_last_event, ev_key)
		if event.get("type") == "harrier_strike_impact":
			var source := {"pos": Vector2(event.from[0], event.from[1]), "flight_height": float(event.height)}
			SimEngine.ability_triggered.emit(source, "harrier_strike_impact", Vector2(event.to[0], event.to[1]))
		elif event.has("from") and event.has("to") and event.has("weapon"):
			var from_pt := Vector2(event.from[0], event.from[1])
			var to_pt := Vector2(event.to[0], event.to[1])
			SimEngine.projectile_fired.emit(from_pt, to_pt, str(event.weapon), bool(event.get("splash", false)), int(event.get("owner", 0)))
	SimEngine.recent_events.assign(state.events)
	if not was_finished and str(SimEngine.match_state.get("status", "")) == "finished":
		SimEngine.match_finished.emit()

func _interpolate_units(delta: float) -> void:
	if _blend_remaining <= 0.0:
		return
	var fraction := minf(delta / _blend_remaining, 1.0)
	for tag in _frame_targets:
		if SimEngine.units.has(tag):
			var unit: Dictionary = SimEngine.units[tag]
			unit.pos = unit.pos.lerp(_frame_targets[tag], fraction)
	for tag in _frame_altitudes:
		if SimEngine.units.has(tag):
			var unit: Dictionary = SimEngine.units[tag]
			unit.flight_height = lerpf(unit.flight_height, _frame_altitudes[tag], fraction)
	_blend_remaining -= delta
