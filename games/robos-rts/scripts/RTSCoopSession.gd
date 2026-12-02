extends Node

signal changed

const MISSION_PATH := "res://scenarios/lantern-vault.jsonld"
const DEFAULT_PORT := 18195
const PROTOCOL_VERSION := 1
const SNAPSHOT_INTERVAL := 0.1
const KEYFRAME_INTERVAL := 1.0
const SNAPSHOT_CHUNK_BYTES := 1100
const MAX_SNAPSHOT_CHUNKS := 128
const MAX_SNAPSHOT_BYTES := 4 * 1024 * 1024

var status := ""
var role := ""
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
var _blend_remaining := 0.0
var _last_event := 0
var _command_window := 0
var _commands_in_window := 0
var _join_deadline := 0
var _server_port := DEFAULT_PORT

func _ready() -> void:
	multiplayer.connected_to_server.connect(_on_connected)
	multiplayer.connection_failed.connect(_on_connection_failed)
	multiplayer.server_disconnected.connect(_on_server_disconnected)
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	SimEngine.notice.connect(_on_notice)

func active() -> bool:
	return _transport != null

func seat() -> int:
	return 2 if role == "guest" else 1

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

func join(address: String, port: int) -> bool:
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

func can_start() -> bool:
	return role == "host" and guest_id > 0 and (run_id == 0 or SimEngine.match_state.get("status") == "finished")

func start_match(difficulty: String, intensity: int, seed_value: int = -1) -> bool:
	if not can_start():
		return false
	if seed_value < 0:
		seed_value = int(Time.get_unix_time_from_system() * 1000.0) + Time.get_ticks_msec()
	var result := _load_mission(difficulty, intensity, seed_value)
	if not result.get("ok", false):
		_set_status(str(result.get("error", "Could not load the mission.")))
		return false
	run_id += 1
	ready_to_play = false
	_sent_finished = false
	_snapshot_clock = 0.0
	_keyframe_clock = KEYFRAME_INTERVAL
	_snapshot_number = 0
	_set_status("Loading The Lantern Vault…")
	_begin_match.rpc_id(guest_id, run_id, difficulty, intensity, seed_value)
	return true

func _load_mission(difficulty: String, intensity: int, seed_value: int) -> Dictionary:
	var data = JSON.parse_string(FileAccess.get_file_as_string(MISSION_PATH))
	if data is not Dictionary:
		return {"ok": false, "error": "The Lantern Vault mission file could not be read."}
	data.merge({"difficulty": difficulty, "intensity": intensity, "seed": seed_value, "paused": true}, true)
	return SimEngine.load_scenario_dict(data)

func leave() -> void:
	if active() and role == "host" and guest_id > 0:
		_session_closed.rpc_id(guest_id, "The host closed the session.")
		# Send the reason before closing. Loss of the transport is also handled on the guest.
		multiplayer.multiplayer_peer.poll()
	_close("Left the co-op session.")

func _close(message: String) -> void:
	if active():
		if run_id > 0 and SimEngine.is_coop():
			if SimEngine.match_state.status == "playing":
				SimEngine._finish_match(3, "partner_disconnected")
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
	_commands_in_window = 0
	_frame_targets.clear()
	_chunks.clear()
	role = ""
	_set_status(message)

func _set_status(message: String) -> void:
	status = message
	changed.emit()

func _on_connected() -> void:
	_set_status("Connected. Waiting for the host to start The Lantern Vault.")
	_hello.rpc_id(1, PROTOCOL_VERSION)

func _on_connection_failed() -> void:
	_close("Could not reach the host. Check the address and UDP port.")

func _on_server_disconnected() -> void:
	if active():
		_close("Disconnected from the host.")

func _on_peer_disconnected(peer_id: int) -> void:
	if role != "host" or peer_id != guest_id:
		return
	guest_id = 0
	ready_to_play = false
	if run_id > 0:
		if SimEngine.match_state.status == "playing":
			SimEngine._finish_match(3, "partner_disconnected")
		SimEngine.paused = true
	_set_status("Partner disconnected. Waiting on UDP port %d." % _server_port)

@rpc("any_peer", "reliable")
func _hello(version: int) -> void:
	var sender := multiplayer.get_remote_sender_id()
	if role != "host" or sender <= 1 or guest_id != 0:
		return
	if version != PROTOCOL_VERSION:
		_session_closed.rpc_id(sender, "Your game and the host use different co-op protocol versions.")
		_transport.disconnect_peer(sender)
		return
	guest_id = sender
	_commands_in_window = 0
	_joined_lobby.rpc_id(sender)
	_set_status("Partner connected. Choose a difficulty and start the mission.")

@rpc("authority", "reliable")
func _joined_lobby() -> void:
	_join_deadline = 0

@rpc("authority", "reliable")
func _session_closed(message: String) -> void:
	_close(message)

@rpc("authority", "reliable")
func _begin_match(new_run: int, difficulty: String, intensity: int, seed_value: int) -> void:
	if role != "guest" or new_run <= run_id:
		return
	var result := _load_mission(difficulty, intensity, seed_value)
	if not result.get("ok", false):
		_close("The mission could not be loaded. Check that both players have the same build.")
		return
	run_id = new_run
	_last_event = 0
	_last_snapshot = 0
	_pending_snapshot = 0
	_chunks.clear()
	_frame_targets.clear()
	_blend_remaining = 0.0
	ready_to_play = true
	SimEngine.paused = false
	_set_status("The Lantern Vault is in progress.")
	_acknowledge_match.rpc_id(1, run_id)

# Share the reliable order channel so early commands cannot overtake the acknowledgment.
@rpc("any_peer", "call_remote", "reliable", 1)
func _acknowledge_match(match_id: int) -> void:
	if role != "host" or multiplayer.get_remote_sender_id() != guest_id or match_id != run_id or ready_to_play:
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
	if role != "host" or multiplayer.get_remote_sender_id() != guest_id or match_id != run_id or not ready_to_play:
		return
	var now := Time.get_ticks_msec()
	if now - _command_window >= 1000:
		_command_window = now
		_commands_in_window = 0
	_commands_in_window += 1
	if _commands_in_window <= 60:
		_apply_order(2, tags, command, pos, target, extra, queued)

func _apply_order(owner: int, tags: Array, command: String, pos: Vector2, target: int, extra: String, queued: bool) -> Dictionary:
	var rejected := {"ok": false, "accepted": 0}
	if tags.size() > 200 or command.length() > 40 or extra != "" or not pos.is_finite():
		return rejected
	if pos.x < 0 or pos.x > SimEngine.map_width or pos.y < 0 or pos.y > SimEngine.map_height:
		return rejected
	var required: String = "attack" if command in ["attack_move", "attack_target"] else command
	var owned: Dictionary = {}
	for tag in tags:
		if tag is not int:
			return rejected
		var unit: Dictionary = SimEngine.units.get(tag, {})
		if unit.is_empty() or unit.owner != owner or (queued and unit.orders.size() >= 32):
			continue
		var abilities: Array = RTSData.get_unit_def(unit.unit_type).get("abilities", [])
		if required in abilities:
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
	if role == "host" and multiplayer.get_remote_sender_id() == guest_id and match_id == run_id and ready_to_play:
		SimEngine.surrender(2)

func _on_notice(owner: int, message: String, kind: String) -> void:
	if role == "host" and owner == 2 and guest_id > 0 and ready_to_play:
		_notice.rpc_id(guest_id, run_id, message, kind)

@rpc("authority", "reliable")
func _notice(match_id: int, message: String, kind: String) -> void:
	if run_id == match_id:
		SimEngine.notice.emit(2, message, kind)

func _process(delta: float) -> void:
	if not active():
		return
	if _join_deadline > 0 and Time.get_ticks_msec() >= _join_deadline:
		_on_connection_failed()
		return
	if role == "guest":
		_interpolate_units(delta)
		return
	if not ready_to_play or guest_id == 0:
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
		_keyframe.rpc_id(guest_id, run_id, _snapshot_number, state)
		_set_status("Mission ended. Start another round or leave co-op.")
	elif _keyframe_clock >= KEYFRAME_INTERVAL:
		_keyframe_clock = 0.0
		_keyframe.rpc_id(guest_id, run_id, _snapshot_number, state)
	else:
		var count := ceili(float(state.size()) / SNAPSHOT_CHUNK_BYTES)
		if count <= MAX_SNAPSHOT_CHUNKS:
			for index in count:
				var offset := index * SNAPSHOT_CHUNK_BYTES
				_snapshot_chunk.rpc_id(guest_id, run_id, _snapshot_number, index, count, state.slice(offset, offset + SNAPSHOT_CHUNK_BYTES))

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
		_set_status("Mission ended. The host can start another round.")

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
	SimEngine.tick = state.tick
	SimEngine.sim_time = state.tick * SimEngine.TICK_DT
	SimEngine.match_state = state.match
	SimEngine.players = state.players
	for tag in state.deposits:
		if SimEngine.resources.has(tag):
			SimEngine.resources[tag].amount = state.deposits[tag]
	for tag in SimEngine.units:
		if not state.units.has(tag):
			SimEngine.unit_destroyed.emit(SimEngine.units[tag])
	_frame_targets.clear()
	for tag in state.units:
		var unit: Dictionary = state.units[tag]
		var previous: Dictionary = SimEngine.units.get(tag, {})
		if not previous.is_empty():
			if unit.owner == 2 and (unit.hp < previous.hp or unit.shields < previous.shields):
				SimEngine.unit_damaged.emit(2, unit.pos)
			if previous.pos.distance_to(unit.pos) < 10.0 and state.match.status == "playing":
				_frame_targets[tag] = unit.pos
				unit.pos = previous.pos
	SimEngine.units = state.units
	_blend_remaining = SNAPSHOT_INTERVAL
	for event in state.events:
		if event.event_id <= _last_event:
			continue
		_last_event = event.event_id
		SimEngine.projectile_fired.emit(Vector2(event.from[0], event.from[1]), Vector2(event.to[0], event.to[1]), event.weapon, event.splash, event.owner)
	SimEngine.recent_events.assign(state.events)

func _interpolate_units(delta: float) -> void:
	if _blend_remaining <= 0.0:
		return
	var fraction := minf(delta / _blend_remaining, 1.0)
	for tag in _frame_targets:
		var unit: Dictionary = SimEngine.units[tag]
		unit.pos = unit.pos.lerp(_frame_targets[tag], fraction)
	_blend_remaining -= delta
