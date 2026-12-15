extends RefCounted

# One deterministic grid for scouting, target acquisition and both renderers.
const CELL_SIZE := 4.0
const UNEXPLORED := 0
const EXPLORED := 1
const VISIBLE := 2

class PlayerSight:
	var cells := PackedByteArray()
	var last_seen := PackedInt32Array()
	var row_deltas := PackedInt32Array()
	var high_deltas := PackedInt32Array()
	var covered_rows := PackedByteArray()
	var previous_rows := PackedByteArray()
	var buildings := {}
	var cover_sources := PackedInt32Array()
	var cover_radii := PackedFloat64Array()

var size := Vector2i.ZERO
var revision := 0
var coverage_kernel: RefCounted
var coverage_kernel_updates := 0
var _players := {}
var _disks := {}
var _high_cells := PackedByteArray()
var _sweeps: Array[Dictionary] = []
var _shared_allies: Array[int] = []

func configure_coop_vision(allies: Array[int], pre_explore_terrain: bool = true) -> void:
	_shared_allies = allies.duplicate()
	if pre_explore_terrain:
		for pid in _shared_allies:
			if _players.has(pid):
				(_players[pid] as PlayerSight).cells.fill(EXPLORED)

func _init(width: float, height: float, players: Array) -> void:
	size = Vector2i(ceili(width / CELL_SIZE), ceili(height / CELL_SIZE))
	for player in players:
		var sight := PlayerSight.new()
		sight.cells.resize(size.x * size.y)
		sight.last_seen.resize(size.x * size.y)
		sight.row_deltas.resize((size.x + 1) * size.y)
		sight.covered_rows.resize(size.y)
		sight.previous_rows.resize(size.y)
		_players[player] = sight

func configure_elevation(elevation_at: Callable) -> void:
	_high_cells.resize(size.x * size.y)
	for y in range(size.y):
		for x in range(size.x):
			var center := (Vector2(x, y) + Vector2(0.5, 0.5)) * CELL_SIZE
			_high_cells[y * size.x + x] = int(float(elevation_at.call(center)) >= 1.1)
	for sight in _players.values():
		sight.high_deltas.resize((size.x + 1) * size.y)

func add_sweep(owner: int, position: Vector2, radius: float, expires: int, detects: bool = true, starts: int = -1) -> void:
	_sweeps.append({"owner": owner, "pos": position, "radius": radius, "expires": expires, "detects": detects, "starts": starts})

func sweeps_for(owner: int) -> Array[Dictionary]:
	return _sweeps.filter(func(sweep): return sweep.owner == owner)

func sweep_detects(owner: int, position: Vector2) -> bool:
	for sweep in _sweeps:
		if sweep.owner == owner and sweep.get("detects", true) and position.distance_squared_to(sweep.pos) <= sweep.radius * sweep.radius:
			return true
	return false

func _cell(pos: Vector2) -> Vector2i:
	return Vector2i((pos / CELL_SIZE).floor()).clamp(Vector2i.ZERO, size - Vector2i.ONE)

func state_at(player: int, pos: Vector2) -> int:
	var sight: PlayerSight = _players.get(player)
	if sight == null:
		return UNEXPLORED
	var cell := _cell(pos)
	return sight.cells[cell.y * size.x + cell.x]

func last_seen_at(player: int, pos: Vector2) -> int:
	var cell := _cell(pos)
	return _players[player].last_seen[cell.y * size.x + cell.x]

func cells_for(player: int) -> PackedByteArray:
	var sight: PlayerSight = _players.get(player)
	return sight.cells if sight != null else PackedByteArray()

func buildings_for(player: int) -> Array:
	var sight: PlayerSight = _players.get(player)
	return sight.buildings.values() if sight != null else []

func _disk(radius: float) -> PackedInt32Array:
	if not _disks.has(radius):
		var extent := floori(radius / CELL_SIZE)
		var radius_cells := radius / CELL_SIZE
		var spans := PackedInt32Array()
		for y in range(-extent, extent + 1):
			spans.append(floori(sqrt(radius_cells * radius_cells - y * y)))
		_disks[radius] = spans
	return _disks[radius]

func _cover(sight: PlayerSight, center: Vector2i, radius: float, sees_high: bool) -> void:
	if coverage_kernel:
		sight.cover_sources.append(center.x)
		sight.cover_sources.append(center.y)
		sight.cover_sources.append(int(sees_high))
		sight.cover_radii.append(radius)
		return
	var stride := size.x + 1
	var spans := _disk(radius)
	var top := center.y - (spans.size() >> 1)
	# Difference arrays let each disk mark just two endpoints per row.
	for row in range(maxi(0, top), mini(size.y, top + spans.size())):
		sight.covered_rows[row] = 1
		var reach := spans[row - top]
		var left := row * stride + maxi(0, center.x - reach)
		var right := row * stride + mini(size.x, center.x + reach + 1)
		sight.row_deltas[left] += 1
		sight.row_deltas[right] -= 1
		if sees_high:
			sight.high_deltas[left] += 1
			sight.high_deltas[right] -= 1

func _merge_source_disk(disks: Dictionary, center: Vector2i, radius: float, sees_high: bool, viewer: int) -> void:
	# For a common cell and elevation rule, the largest radius covers the rest.
	var key := Vector3i(center.x, center.y, viewer * 2 + int(sees_high))
	if radius > float(disks.get(key, -1.0)):
		disks[key] = radius

func update(units: Dictionary, tick: int, watch_stations: Array[Dictionary] = [], station_sight: float = 0.0, revealed: Callable = Callable(), capture_appearance: Callable = Callable()) -> void:
	var stride := size.x + 1
	var has_elevation := not _high_cells.is_empty()
	var has_capture := capture_appearance.is_valid()
	for sight in _players.values():
		if coverage_kernel:
			sight.cover_sources.clear()
			sight.cover_radii.clear()
		else:
			sight.row_deltas.fill(0)
			sight.high_deltas.fill(0)
			sight.covered_rows.fill(0)
	var structures: Array = []
	var source_disks := {}
	for unit in units.values():
		if unit.hp <= 0.0 or unit.get("dread_in_transit", false) or unit.get("gas_extracting", false):
			continue
		if unit.is_structure:
			structures.append(unit)
		var owner: int = unit.owner
		var shared: bool = not _shared_allies.is_empty() and (owner in _shared_allies
			or unit.unit_type == "lantern_temple" or unit.get("shares_coop_vision", false))
		if not shared and not _players.has(owner):
			continue
		var center := _cell(unit.pos)
		var sees_high: bool = has_elevation and (unit.flight_height > 0.0 or unit.get("vision_over_cliffs", false)
			or _high_cells[center.y * size.x + center.x] != 0)
		var viewer := -1 if shared else owner
		_merge_source_disk(source_disks, center, unit.sight_range, sees_high, viewer)
		if unit.has("sky_zone"):
			_merge_source_disk(source_disks, _cell(unit.sky_zone.pos), float(unit.sky_zone.radius), has_elevation, viewer)

	for source: Vector3i in source_disks:
		var center := Vector2i(source.x, source.y)
		var radius: float = source_disks[source]
		var sees_high := (source.z & 1) != 0
		if source.z < 0:
			for ally in _shared_allies:
				if _players.has(ally):
					_cover(_players[ally], center, radius, sees_high)
		else:
			_cover(_players[source.z >> 1], center, radius, sees_high)

	for station in watch_stations:
		if _players.has(station.owner):
			_cover(_players[station.owner], _cell(station.pos), station_sight, has_elevation)

	for i in range(_sweeps.size() - 1, -1, -1):
		var sweep := _sweeps[i]
		if tick >= sweep.expires:
			_sweeps.remove_at(i)
		else:
			_cover(_players[sweep.owner], _cell(sweep.pos), sweep.radius, has_elevation)

	for player in _players:
		var sight: PlayerSight = _players[player]
		if coverage_kernel:
			var result: Array = coverage_kernel.rasterize(size.x, size.y, tick, _high_cells,
				sight.cover_sources, sight.cover_radii, sight.cells, sight.last_seen, sight.previous_rows)
			sight.cells = result[0]
			sight.last_seen = result[1]
			sight.previous_rows = result[2]
		else:
			for y in range(size.y):
				# Visit a vacated row once to turn its visible cells into explored fog.
				if sight.covered_rows[y] == 0 and sight.previous_rows[y] == 0:
					continue
				sight.previous_rows[y] = sight.covered_rows[y]
				var coverage := 0
				var high_coverage := 0
				for x in range(size.x):
					var offset := y * stride + x
					coverage += sight.row_deltas[offset]
					if has_elevation:
						high_coverage += sight.high_deltas[offset]
					var index := y * size.x + x
					var effective := high_coverage if has_elevation and _high_cells[index] != 0 else coverage
					if effective > 0:
						sight.cells[index] = VISIBLE
						sight.last_seen[index] = tick + 1
					elif sight.cells[index] == VISIBLE:
						sight.cells[index] = EXPLORED
		# A hidden building is a snapshot. Remove it only when its old site
		# comes into view and can be confirmed empty.
		for tag in sight.buildings.keys():
			var old: Dictionary = sight.buildings[tag]
			var live: Dictionary = units.get(tag, {})
			var public_structure: bool = revealed.is_valid() and revealed.call(old)
			if not public_structure and state_at(player, old.pos) != VISIBLE:
				continue
			if live.is_empty() or live.hp <= 0.0 or not live.is_structure or live.pos != old.pos:
				sight.buildings.erase(tag)
		for building in structures:
			if building.owner != player and (state_at(player, building.pos) == VISIBLE or (revealed.is_valid() and revealed.call(building))):
				var appearance: Dictionary = capture_appearance.call(player, building) if has_capture else {}
				if has_capture and appearance.is_empty():
					continue
				var snapshot := {
					"tag": building.tag, "owner": building.owner,
					"unit_type": building.unit_type, "name": building.name,
					"radius": building.radius, "pos": building.pos,
					"build_progress": building.build_progress, "facing": building.facing,
				}
				snapshot.merge(appearance, true)
				sight.buildings[building.tag] = snapshot
	if coverage_kernel:
		coverage_kernel_updates += 1
	revision += 1
