# Chapter 7 — Harvest resources and build a base

At the end of Chapter 6 your units could get anywhere on the map, around rocks and through a crowd. But they have no reason to go anywhere. What turns a crowd of units into a real-time *strategy* game is an economy: workers gather something, the something buys buildings and more units, and the player is always deciding what to spend it on next.

This chapter adds that loop. You'll put crystals and a base on the map, teach workers to mine and carry the crystal home, and spend it on two new buildings and on new units. By the end, Outpost has the cycle every RTS shares: mine, spend, train more workers, mine faster.

## What you'll build

- A single table, `Defs`, that describes every kind of unit and building: size, speed, cost, supply, build time and hotkey.
- A base, which is just a unit that never moves.
- A curve of crystals, and a harvest order that walks to a crystal, mines it, carries the crystal home and goes back for more.
- Crystal and supply for each team, shown in a line of text at the top of the screen.
- Building placement: press D or B with a worker selected, and a see-through copy of the building follows the mouse, green where it fits and red where it doesn't.
- Buildings that rise from the ground while they're built, then train units from a queue and send them to a rally point.
- One way for the simulation to say no ("Not enough crystal"), used by every order.
- A test that plays a tiny economy without a window.

Start from your Chapter 6 project. The finished version is in [`games/robos-rts/book/outpost/chapter-07/`](outpost/chapter-07/).

![Outpost with a grey hexagonal base beside a curve of cyan crystals. A worker is selected and a green see-through barracks follows the mouse. The text at the top reads "Crystal 45, Supply 8 / 10", then "Worker [D] Depot 100 [B] Barracks 150", then "Not enough crystal".](images/ch07-economy.png)

## The idea: buildings are units, and money is a number

In StarCraft a Command Center looks nothing like a Marine, but to the game they are mostly the same kind of thing: something on the map with an owner, a position, a size, a cost and a build time. Outpost treats a building as **a unit that never moves**. Buildings go in the same `units` dictionary, get IDs from the same counter, are selected with the same click and are made by the same `spawn_unit`. Each tick, a building runs `_step_building` instead of `_step_unit`. And because units must walk around buildings, buildings join rocks as things the pathfinding grid treats as solid.

The crystals are a **resource node**: a spot on the map that workers gather from. Gathering is a loop, often called the **harvest-return loop**. A worker walks to a crystal, mines it for two seconds, carries 5 crystal to the nearest base, adds it to its team's total and walks back. Outpost makes that one order that goes round three **phases**: going to the crystal, mining, going home. The order never finishes on its own; the worker keeps at it until you give it a different order.

Crystal is just a number for each team. An order that costs crystal is paid for when the simulation *accepts* it, inside a tick, not when the player clicks. If the team can't afford it, the simulation refuses the order and says why. Because the refusal lives in the simulation, the same rules apply to the player, to the computer opponent of Chapter 8 and to your tests. An order that was paid for and then cancelled gives the crystal back: a **refund**.

**Supply** limits the size of your army. Buildings provide it (the base gives 10, a depot 8) and every unit uses 1. You can't train past your **supply cap**, so to grow you must build depots. Outpost doesn't add and subtract supply as things come and go, which drifts out of step the first time you forget a case; it counts it from scratch at the end of every tick.

Last, a building that trains units has a **production queue**, a short list of units waiting to be made. When the first one is finished, it appears at the edge of the building and walks to the building's **rally point**.

## Build it

### Step 1: One table for every kind

Replace the project’s `units.json` with the [Chapter 7 catalog](outpost/chapter-07/units.json). It adds the Base, Depot and Barracks and gives each kind its build time, cost, supply and hotkey. Create `defs.gd` in the project root so the simulation and interface can use the same records.

```gdscript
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
```

`class_name Defs` exposes `Defs.KINDS` to both scripts. The loader keeps crystal and supply as whole numbers. Remove `UNIT_CATALOG`, `KINDS`, and the old `_load_kinds()` from `sim.gd`. Use **Search > Replace** to qualify reads of `KINDS[` as `Defs.KINDS[` in `sim.gd`, and change reads of `Sim.KINDS` to `Defs.KINDS` in `main.gd`.

Both worker and soldier have the hotkey Q. With a Base selected, Q trains a worker. With a Barracks selected, it trains a soldier. The selected building’s `trains` list tells the interface which command to show.

### Step 2: Crystals and a base in the simulation

Crystals work like rocks: a position, a radius and a signal so `main.gd` can draw them. Give each one an `id`, its place in the list, so a harvest order can name the crystal it means. Add to `sim.gd`, next to `rock_added`, the signal `signal crystal_added(crystal: Dictionary)`, a constant `const CRYSTAL_RADIUS := 0.8`, and a list `var crystals: Array[Dictionary] = []` that `start` clears just like `rocks`. Then add the function, below `add_rock`:

```gdscript
func add_crystal(pos: Vector2) -> void:
	var crystal := {"id": crystals.size(), "pos": pos, "radius": CRYSTAL_RADIUS}
	crystals.append(crystal)
	nav_dirty = true
	crystal_added.emit(crystal)
```

At the end of `_setup_map`, replace the lines that place units with a curve of crystals near the west edge, the units beside them and a base:

```gdscript
	# A curve of crystals west of where the base stands.
	for i in 7:
		add_crystal(Vector2(5.0 + absf(i - 3) * 0.7, 14 + i * 2))
	for i in 4:
		spawn_unit("worker", 1, Vector2(19, 17 + i * 2))
	for i in 3:
		spawn_unit("soldier", 1, Vector2(24, 18 + i * 2))
	spawn_unit("base", 1, Vector2(15, 20))
```

The base goes in `units` like everything else, so `spawn_unit` needs to know about buildings:

```gdscript
func is_building(unit: Dictionary) -> bool:
	return Defs.KINDS[unit.kind].building


func spawn_unit(kind: String, team: int, pos: Vector2, built := true) -> int:
	var id := next_id
	next_id += 1
	var unit := {
		"id": id, "kind": kind, "team": team,
		"pos": pos, "prev_pos": pos, "orders": [], "path": [], "cargo": 0,
	}
	if Defs.KINDS[kind].building:
		var rally := pos + Vector2(0, Defs.KINDS[kind].radius + 2.0)
		unit.merge({"built": built, "progress": 0, "queue": [], "rally": rally})
		nav_dirty = true
	units[id] = unit
	unit_spawned.emit(unit)
	return id
```

Every unit now has `cargo`, the crystal it's carrying. A building also gets `built` (finished yet?), `progress` (ticks spent on its current job), `queue` (units waiting to be trained) and `rally` (where new units go, just south of it to start with). `built` defaults to `true` because the starting base is already standing; a worker's new building will start unfinished. And a new building marks the grid dirty, because it blocks the ground it stands on.

Units must now walk around crystals and buildings as well as rocks. `Nav.rebuild` from Chapter 6 only needs circles with a `pos` and a `radius`, so give it every circle that blocks:

```gdscript
## Every circle units have to walk around: rocks, crystals and buildings.
func _blockers() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	result.append_array(rocks)
	result.append_array(crystals)
	for id in units:
		var unit: Dictionary = units[id]
		if is_building(unit):
			result.append({"pos": unit.pos, "radius": Defs.KINDS[unit.kind].radius})
	return result
```

In `step`, change `nav.rebuild(rocks)` to `nav.rebuild(_blockers())`.

One more thing: `_separate` must never push a building. Add a small rule and use it at the top of the inner loop in `_separate`, right after `a` and `b` are read, with `if not _pushable(a) or not _pushable(b): continue`:

```gdscript
## Buildings never get pushed. Workers on a harvest run slide through everyone,
## as they do in StarCraft; without that, a crystal field jams in seconds.
func _pushable(unit: Dictionary) -> bool:
	if is_building(unit):
		return false
	return unit.orders.is_empty() or unit.orders[0].type != "harvest"
```

The second half of that rule is for Step 4. Until then, nobody has a harvest order.

Buildings still go through `_step_unit` each tick. That's harmless for now, because a building never has orders, so `_step_unit` returns at once.

### Step 3: Draw buildings and crystals

A building needs its own scene. Make a new 3D scene with a `Node3D` root called `Building`, and save it as `building.tscn`. Give it two children, much like the unit scene in Chapter 4:

1. A `MeshInstance3D` called `Body`, with a **New CylinderMesh**: top radius `0.85`, bottom radius `1.0`, height `1.0`, **Radial Segments** `6` and **Rings** `1`. That makes a six-sided block. Set the node's position to `(0, 0.5, 0)`.
2. A `MeshInstance3D` called `Ring`, with a **New TorusMesh**: inner radius `1.1`, outer radius `1.22`. Give it the same bright green, unshaded material as the unit's ring, set its position to `(0, 0.05, 0)` and untick **Visible**.

Attach a script to `Building` and save it as `building_view.gd`:

```gdscript
extends Node3D
## Draws one building: a six-sided block that rises from the ground while it
## is being built, and a ring that shows when it's selected.

@onready var body: MeshInstance3D = $Body
@onready var ring: MeshInstance3D = $Ring


func setup(color: Color, radius: float) -> void:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	body.material_override = material
	# The scene is built for a radius of 1, so scale it to fit.
	scale = Vector3(radius, radius * 0.8, radius)


func set_selected(on: bool) -> void:
	ring.visible = on


## 0.0 for a fresh building site, 1.0 for a finished building.
func set_built_fraction(fraction: float) -> void:
	body.scale.y = lerpf(0.1, 1.0, fraction)
	body.position.y = body.scale.y * 0.5
```

It has the same `setup` and `set_selected` as `unit_view.gd`, so `main.gd` can treat both views alike. `set_built_fraction` squashes the block while the building is under construction; you'll use it in Step 7.

In `main.gd`, preload the new scene with `const BUILDING_SCENE := preload("res://building.tscn")` and add colours for the three buildings to `COLORS` (any greys or blues you like). In `_on_unit_spawned`, pick the scene first, `var scene := BUILDING_SCENE if Sim.is_building(unit) else UNIT_SCENE`, and instantiate that; the rest of the function stays the same.

Crystals are drawn like rocks, as a cyan cylinder with five sides and a pointed top. Connect `Sim.crystal_added` in `_ready` as you did `rock_added`:

```gdscript
func _on_crystal_added(crystal: Dictionary) -> void:
	var mesh := CylinderMesh.new()
	mesh.bottom_radius = crystal.radius
	mesh.top_radius = 0.15
	mesh.height = 1.8
	mesh.radial_segments = 5
	_add_prop(mesh, CRYSTAL_COLOR, Map.to_world(crystal.pos, 0.9))
```

`_add_prop` is the last few lines of your `_on_rock_added` (make a material in the given colour, put the mesh in a `MeshInstance3D` at the given spot, add it to the scene), moved into a helper so rocks and crystals can share them. Add `const CRYSTAL_COLOR := Color(0.3, 0.9, 1.0)` at the top.

Two small fixes to selection. In `_unit_at`, use the unit's own radius, `Defs.KINDS[unit.kind].radius + 0.4`, so you can click anywhere on the big base. And in StarCraft, dragging a box selects units, never buildings, so in `_units_in_box` add `and not Sim.is_building(unit)` to the test.

**What you should see:** a grey six-sided base west of your units, with a curve of cyan crystals behind it. Click the base and its ring lights up. Send soldiers to the far side of the base and their gold route lines bend around it, because the base is in the grid now.

### Step 4: Mine crystal

Each team needs a wallet. Add `var players := {}` to `sim.gd`, a constant `const START_CRYSTAL := 50`, and in `start`, before `_setup_map()`:

```gdscript
	players = {1: {"crystal": START_CRYSTAL, "supply_used": 0, "supply_cap": 0}}
```

Next, a way to give a unit an order. Until now `_order_move` did it inline; harvest, build and train orders all need the same thing, so make it a function:

```gdscript
## Gives a unit a new order. Without queue, the old orders are dropped, and
## any building it had been paid to place is refunded.
func _give_order(unit: Dictionary, order: Dictionary, queue: bool) -> void:
	if not queue:
		for old in unit.orders:
			if old.type == "build":
				players[unit.team].crystal += Defs.KINDS[old.kind].cost
		unit.orders.clear()
		unit.path = []
	unit.orders.append(order)
```

The refund loop does nothing yet, because there are no build orders until Step 6.

In `_order_move`, replace the lines that set or append the order with a call to `_give_order`. While you're there, deal with buildings: you can select the base now, and a right-click would hand it a move order and slide it across the map. A building can't move, so it moves its **rally point** instead, the spot where the units it trains will walk to (Step 7). Inside the loop in `_order_move`:

```gdscript
		if is_building(unit):
			unit.rally = target   # a building can't move, so it moves its rally point
		else:
			_give_order(unit, {"type": "move", "target": target + offset}, command.queue)
```

Here is the new order. A worker gets a harvest order; anything else that's told to harvest simply walks to the crystal:

```gdscript
func _order_harvest(command: Dictionary) -> void:
	for id in command.ids:
		if not _owns(command, id) or is_building(units[id]):
			continue
		var unit: Dictionary = units[id]
		if unit.kind == "worker":
			var order := {"type": "harvest", "crystal": command.crystal, "phase": "to_crystal", "timer": 0}
			_give_order(unit, order, command.queue)
		else:
			_give_order(unit, {"type": "move", "target": command.target}, command.queue)
```

`_owns` is the ownership check from Chapter 5, moved into a function because every order needs it: `return units.has(id) and units[id].team == command.team`. Add a `"harvest":` case to `_apply_command` that calls `_order_harvest(command)`.

Each phase of the loop needs to walk somewhere, so pull the walking out of `_step_unit` into its own function. It takes a `reach`: how close is close enough. A move order wants to reach its exact spot; a worker only needs to get next to a crystal.

```gdscript
## Moves the unit one tick along its route to target. Returns true once it is
## within reach of the target, or has gone as close as the route allows.
func _walk(unit: Dictionary, target: Vector2, reach: float) -> bool:
	if unit.pos.distance_to(target) <= reach:
		unit.path = []
		return true
	if unit.path.is_empty():
		unit.path = nav.find_path(unit.pos, target)
		if unit.path.is_empty():
			return true   # nowhere to go
	var waypoint: Vector2 = unit.path[0]
	unit.pos = unit.pos.move_toward(waypoint, Defs.KINDS[unit.kind].speed * TICK_DT)
	# Corners only need to be passed near; in a crowded gap, nobody can
	# stand exactly on one. The last point is where the unit stops.
	var close_enough: float = 0.01 if unit.path.size() == 1 else Defs.KINDS[unit.kind].radius
	if unit.pos.distance_to(waypoint) < close_enough:
		unit.path.pop_front()
		return unit.path.is_empty()
	return false
```

Most of this is the walking code from Chapter 6. The new part is `close_enough`. In Chapter 6 a unit had to step exactly onto each waypoint. With seven units in the ridge's gap that fails: two units can't stand on the same corner, separation keeps pushing them off it, and they shuffle there forever. So now a unit moves on once it's within its own radius of any waypoint except the last.

Now `_step_unit` becomes a short dispatcher, one branch per kind of order:

```gdscript
func _step_unit(unit: Dictionary) -> void:
	if unit.orders.is_empty():
		return
	var order: Dictionary = unit.orders[0]
	match order.type:
		"move":
			if _walk(unit, order.target, 0.0):
				unit.orders.pop_front()
		"harvest":
			_step_harvest(unit, order)
```

And here is the loop itself:

```gdscript
## A harvest order goes round three phases for as long as it lasts:
## walk to the crystal, mine it, carry the crystal home.
func _step_harvest(unit: Dictionary, order: Dictionary) -> void:
	var crystal: Dictionary = crystals[order.crystal]
	match order.phase:
		"to_crystal":
			if _walk(unit, crystal.pos, CRYSTAL_RADIUS + 1.5):
				order.phase = "mining"
				order.timer = MINE_TICKS
		"mining":
			order.timer -= 1
			if order.timer <= 0:
				unit.cargo = CARGO
				order.phase = "to_base"
		"to_base":
			var base := _nearest_base(unit)
			if base.is_empty():
				return   # nowhere to drop it off, so wait
			if _walk(unit, base.pos, Defs.KINDS.base.radius + 1.5):
				players[unit.team].crystal += unit.cargo
				unit.cargo = 0
				order.phase = "to_crystal"
```

Add the two constants it uses at the top of `sim.gd`: `const CARGO := 5` and `const MINE_TICKS := 40`, two seconds at 20 ticks a second. The `phase` and `timer` are plain values inside the order, so the whole loop is part of the game state and is covered by the determinism test.

`_nearest_base` returns the closest finished base on the worker's team, or an empty dictionary if there is none. Try writing it yourself before you look at the checkpoint.

Last, the right-click. When the click lands on a crystal, the command becomes a harvest. In `_right_click` in `main.gd`, just before `Sim.issue_command(command)`:

```gdscript
	var crystal := _crystal_at(target)
	if crystal != -1:
		command.type = "harvest"
		command.crystal = crystal
```

`_crystal_at` loops over `Sim.crystals` and returns the `id` of the first one within its radius plus 0.4 of the click, or `-1` if the click missed them all.

**What you should see:** select the four workers and right-click a crystal. They walk over, stand still for two seconds, walk back to the base, then go out again, over and over. They slide through each other as they pass, thanks to `_pushable`. You can't see the crystal yet; that's next.

### Step 5: Crystal and supply on screen

Supply is counted, not tracked. At the end of every tick, throw away the old numbers and add everything up again:

```gdscript
## Counts supply from scratch: finished buildings provide it, and every unit,
## alive or still waiting in a queue, uses it.
func _count_supply() -> void:
	for team in players:
		players[team].supply_used = 0
		players[team].supply_cap = 0
	for id in units:
		var unit: Dictionary = units[id]
		var player: Dictionary = players[unit.team]
		if not is_building(unit):
			player.supply_used += Defs.KINDS[unit.kind].supply
			continue
		if unit.built:
			player.supply_cap += Defs.KINDS[unit.kind].supply
		for kind in unit.queue:
			player.supply_used += Defs.KINDS[kind].supply
```

Call it at the end of `step`, just before `tick += 1`, and once at the end of `start`, so the numbers are right before the first tick. Notice that a unit still waiting in a queue already uses supply. That stops a player from queuing ten workers with room for one.

To show the numbers, add a `Label` under the `UI` node in `main.tscn` and call it `Hud`. Put it near the top-left corner, at about `(16, 12)`, and make it easy to read over the ground: in the Inspector under **Theme Overrides**, set **Font Sizes > Font Size** to `20`, **Constants > Outline Size** to `5`, and **Colors > Font Outline Color** to black. Then, in `main.gd`, add `@onready var hud: Label = $UI/Hud` and call `_update_hud()` at the end of `_process`:

```gdscript
func _update_hud() -> void:
	var me: Dictionary = Sim.players[PLAYER_TEAM]
	var text := "Crystal %d      Supply %d / %d" % [me.crystal, me.supply_used, me.supply_cap]
	if not selected.is_empty():
		text += "\n" + _describe(Sim.units[selected[0]])
	if Time.get_ticks_msec() < _message_until:
		text += "\n" + _message
	hud.text = text
```

The last two lines show a message for a few seconds after the simulation refuses an order. Add the two fields now, `var _message := ""` and `var _message_until := 0`; Step 6 fills them in.

The second line comes from `_describe`, which names the first selected unit, adds what it's doing ("building, 40%", "training worker, 2 in queue" or "carrying 5 crystal") and lists what it can build or train with the key and the price, all read from `Defs`. It's plain string formatting, so copy it from the checkpoint. The percentage comes from a new question you can ask the simulation:

```gdscript
## How far along a building's current job is, from 0.0 to 1.0.
func progress_fraction(building: Dictionary) -> float:
	var job: String = building.kind
	if building.built:
		if building.queue.is_empty():
			return 0.0
		job = building.queue[0]
	return float(building.progress) / ticks_for(Defs.KINDS[job].seconds)
```

`ticks_for` turns seconds into ticks, so the table can stay in seconds, which are easier to think about: `return roundi(seconds * TICK_RATE)`.

**What you should see:** "Crystal 50      Supply 7 / 10" at the top. Seven units use 7 supply and the base provides 10. Send the workers to mine and the crystal goes up by 5 each time one reaches the base. Select a worker and the second line reads "Worker     [D] Depot 100     [B] Barracks 150"; select the base and it reads "Base     [Q] Worker 50".

### Step 6: Spend crystal on buildings

Every order that costs something goes through one function, and every refusal goes through another. Add a signal to `sim.gd`, `signal rejected(team: int, reason: String)`, and:

```gdscript
func _reject(team: int, reason: String) -> void:
	rejected.emit(team, reason)


func _pay(team: int, cost: int) -> bool:
	if players[team].crystal < cost:
		_reject(team, "Not enough crystal")
		return false
	players[team].crystal -= cost
	return true
```

In `main.gd`, connect `Sim.rejected` in `_ready` to a function `_on_rejected(team, reason)`. If `team` is `PLAYER_TEAM`, it sets `_message` to the reason and `_message_until` to `Time.get_ticks_msec()` plus 2.5 seconds. Messages for other teams are ignored, so in Chapter 8 the computer's failures won't show up on your screen.

Before taking the money, a build order must check that the building fits. **Placement validation** asks two questions: is the whole building inside the map, and is it clear of everything else?

```gdscript
## True when a building of this kind fits at pos: inside the map, and not
## touching any rock, crystal, building or unit (except the builder).
func site_is_clear(kind: String, pos: Vector2, builder_id := 0) -> bool:
	var radius: float = Defs.KINDS[kind].radius
	if not Rect2(Vector2.ZERO, Map.SIZE).grow(-radius).has_point(pos):
		return false
	for blocker in _blockers():
		if pos.distance_to(blocker.pos) < radius + blocker.radius + 0.5:
			return false
	for id in units:
		var unit: Dictionary = units[id]
		if id != builder_id and not is_building(unit):
			if pos.distance_to(unit.pos) < radius + Defs.KINDS[unit.kind].radius:
				return false
	return true
```

The extra `0.5` around rocks, crystals and buildings leaves a lane between them, so you can't wall off a crystal by accident. The worker who will build it doesn't count as in the way, because it will be standing right there.

Now the order. Check the site, then pay, then hand the worker a build order:

```gdscript
func _order_build(command: Dictionary) -> void:
	var builder_id: int = command.ids[0]
	if not _owns(command, builder_id) or units[builder_id].kind != "worker":
		return
	if not site_is_clear(command.kind, command.target, builder_id):
		_reject(command.team, "Can't build there")
		return
	if not _pay(command.team, Defs.KINDS[command.kind].cost):
		return
	var order := {"type": "build", "kind": command.kind, "target": command.target}
	_give_order(units[builder_id], order, command.queue)
```

Add a `"build":` case to `_apply_command`. The worker walks to the site, and when it's close enough, it places the building. Add this branch to the `match` in `_step_unit`:

```gdscript
		"build":
			if _walk(unit, order.target, Defs.KINDS[order.kind].radius + 1.5):
				unit.orders.pop_front()
				_place_building(unit, order)
```

The site was clear when the order was given, but the worker may take a while to get there, and something may have moved in. So check again on arrival. If the site is blocked now, give the money back:

```gdscript
func _place_building(worker: Dictionary, order: Dictionary) -> void:
	if site_is_clear(order.kind, order.target, worker.id):
		spawn_unit(order.kind, worker.team, order.target, false)
	else:
		players[worker.team].crystal += Defs.KINDS[order.kind].cost
		_reject(worker.team, "The site is blocked")
```

That's the second refund. The first is the loop at the top of `_give_order`: a worker that was paid to build something and then gets a new order (without Shift) gets its building's cost back.

Now the player's side. In `main.gd`, add `var placing := ""`, the kind of building waiting for a left-click. Then change the key handling: Escape sets `placing` back to `""`, the number keys still handle control groups (move the Chapter 4 code into a function `_handle_group_key(event)`), and any other key, when something is selected, calls `_use_hotkey(OS.get_keycode_string(event.keycode))`. `OS.get_keycode_string` turns a key into its name, such as `"D"`, which you can compare with the hotkeys in `Defs`:

```gdscript
## The first selected unit decides what a letter key does. A key for a
## building starts placing it; a key for a unit orders it trained.
func _use_hotkey(key: String) -> void:
	var first: Dictionary = Sim.units[selected[0]]
	var kind: Dictionary = Defs.KINDS[first.kind]
	for option in kind.builds:
		if Defs.KINDS[option].hotkey == key:
			placing = option
	for option in kind.trains:
		if Defs.KINDS[option].hotkey == key:
			Sim.issue_command({
				"type": "train",
				"team": PLAYER_TEAM,
				"ids": selected.duplicate(),
				"kind": option,
				"queue": false,
			})
```

The second loop sends train orders; the simulation learns those in Step 7.

While `placing` is set, a left press places the building instead of starting a selection box. In `_unhandled_input`, make the left-button branch check `placing` first: `if event.pressed and placing != "":` calls `_place_building(event.position, event.shift_pressed)`, and the old press code moves to an `elif event.pressed:` after it. Right-click cancels placement, as in StarCraft: start `_right_click` with `if placing != "":`, set `placing = ""` and `return`.

`_place_building` turns the click into a map point, picks the selected worker nearest to it with `_nearest_worker` (which returns `0` if no worker is selected) and issues `{"type": "build", "team": PLAYER_TEAM, "ids": [builder], "kind": placing, "target": site, "queue": shift}`. Then it clears `placing`, unless Shift is held, so you can place several in a row.

Last, the **ghost**: a see-through copy of the building that follows the mouse. In `main.tscn`, add a `MeshInstance3D` called `Ghost` under `Main`. Give it a **New CylinderMesh** with top and bottom radius `1.0`, height `1.0`, **Radial Segments** `6` and **Rings** `1`. Open the mesh and give its own **Material** slot a **New StandardMaterial3D**, with **Transparency** set to **Alpha**, **Shading Mode** set to **Unshaded** and a half-transparent green albedo. Untick **Visible**. Then add `@onready var ghost: MeshInstance3D = $Ghost`, two colours, `GHOST_OK` (green, alpha 0.4) and `GHOST_BLOCKED` (red, alpha 0.4), and call this from `_process`:

```gdscript
## While placing a building, a see-through copy follows the mouse:
## green where it fits, red where it doesn't.
func _update_ghost() -> void:
	ghost.visible = placing != ""
	if placing == "":
		return
	var site := camera_rig.screen_to_map(get_viewport().get_mouse_position())
	var radius: float = Defs.KINDS[placing].radius
	ghost.position = Map.to_world(site, 0.5)
	ghost.scale = Vector3(radius, 1.0, radius)
	var fits := Sim.site_is_clear(placing, site, _nearest_worker(site))
	ghost.mesh.material.albedo_color = GHOST_OK if fits else GHOST_BLOCKED
```

`main.gd` calls `Sim.site_is_clear` to colour the ghost, but only to *read*. Whether the building really goes up is still decided inside the tick, by `_order_build` and `_place_building`.

**What you should see:** mine until you have 100 crystal. Select a worker and press D; a green hexagon follows the mouse and turns red over a crystal, a rock or the base. Left-click on open ground. The crystal drops by 100 at once, the worker walks over, and a depot appears where you clicked. It stands at full height and does nothing yet. Try to place a barracks with too little crystal and "Not enough crystal" appears under the HUD.

### Step 7: Build, train and rally

A building has two jobs: first it builds itself, then it trains whatever is in its queue. Both are timed by one counter, `progress`, counting ticks:

```gdscript
## A building first builds itself, then trains whatever is in its queue.
## One counter, progress, times both jobs.
func _step_building(building: Dictionary) -> void:
	if not building.built:
		building.progress += 1
		if building.progress >= ticks_for(Defs.KINDS[building.kind].seconds):
			building.built = true
			building.progress = 0
		return
	if building.queue.is_empty():
		return
	building.progress += 1
	var kind: String = building.queue[0]
	if building.progress >= ticks_for(Defs.KINDS[kind].seconds):
		building.queue.pop_front()
		building.progress = 0
		_spawn_from(building, kind)
```

In the loop in `step`, send buildings here instead of to `_step_unit`: `if is_building(unit): _step_building(unit)`, `else: _step_unit(unit)`.

In `main.gd`'s `_process`, after a view's position is set, show how far along it is: `if Sim.is_building(unit):` then `unit_views[id].set_built_fraction(1.0 if unit.built else Sim.progress_fraction(unit))`.

Now training. With several barracks selected, StarCraft gives the order to whichever is least busy, and so does Outpost. The order is refused if the queue is full, if there isn't enough supply or if there isn't enough crystal, each with its own message. Add `const MAX_QUEUE := 5` and a `"train":` case in `_apply_command`:

```gdscript
func _order_train(command: Dictionary) -> void:
	# Of the selected buildings that can train this kind, use the least busy one.
	var best := {}
	for id in command.ids:
		if not _owns(command, id):
			continue
		var building: Dictionary = units[id]
		if is_building(building) and building.built and Defs.KINDS[building.kind].trains.has(command.kind):
			if best.is_empty() or building.queue.size() < best.queue.size():
				best = building
	if best.is_empty():
		return
	var player: Dictionary = players[command.team]
	var supply: int = Defs.KINDS[command.kind].supply
	if best.queue.size() >= MAX_QUEUE:
		_reject(command.team, "The queue is full")
	elif player.supply_used + supply > player.supply_cap:
		_reject(command.team, "Not enough supply: build a depot")
	elif _pay(command.team, Defs.KINDS[command.kind].cost):
		best.queue.append(command.kind)
		player.supply_used += supply   # so a second order this tick sees it
```

The last line matters. `_count_supply` only runs at the end of the tick. If the player presses Q five times in one frame, five train orders arrive in the same tick, and without that line, each would see the same old supply number and all five would be accepted.

When a unit is finished, it appears just outside the building on the side facing the rally point, and walks to it:

```gdscript
func _spawn_from(building: Dictionary, kind: String) -> void:
	var toward: Vector2 = (building.rally - building.pos).normalized()
	if toward == Vector2.ZERO:
		toward = Vector2.DOWN
	var edge: float = Defs.KINDS[building.kind].radius + 1.0
	var pos: Vector2 = building.pos + toward.rotated(rng.randf_range(-0.5, 0.5)) * edge
	var id := spawn_unit(kind, building.team, pos)
	_give_order(units[id], {"type": "move", "target": building.rally}, false)
```

The small random turn, taken from the simulation's own seeded `rng`, stops units trained one after another from appearing in exactly the same spot.

You already let the player set the rally point in Step 4: select a building and right-click the ground, and `_order_move` stores the spot in `rally`.

**What you should see:** the depot you placed rises from the ground over 15 seconds, and when it finishes, your supply cap jumps from 10 to 18. Select the base and press Q: the crystal drops by 50, supply goes up by 1 straight away, and the HUD shows "Base (training worker, 1 in queue)". Twelve seconds later a new worker steps out and walks south. Right-click west of the base with the base selected, and the next worker walks there instead. Build a barracks and train soldiers from it with Q.

### Step 8: Test the economy

Like the earlier tests, this one makes its own `Sim`, gives it commands and steps it as fast as it can. It mines for 30 seconds of game time, then orders a worker and a depot, waits 25 seconds and checks the result. Save it as `tests/economy_test.gd`:

```gdscript
	sim.issue_command({"type": "harvest", "team": 1, "ids": [1, 2, 3, 4],
			"target": Vector2(5, 20), "crystal": 3, "queue": false})
	_run(sim, sim.ticks_for(30.0))
	print("After 30 seconds of mining: %d crystal" % me.crystal)
	ok = ok and me.crystal > 100

	sim.issue_command({"type": "train", "team": 1, "ids": [8], "kind": "worker", "queue": false})
	sim.issue_command({"type": "build", "team": 1, "ids": [2], "kind": "depot",
			"target": Vector2(24, 27), "queue": false})
	print("Ordered a worker and a depot: supply %d / %d" % [me.supply_used, me.supply_cap])
```

Units 1 to 4 are the workers, because `_setup_map` spawns them first, and unit 8 is the base. The rest of the file, which counts the workers and finished depots and prints PASS or FAIL, is in the checkpoint. Run it:

```sh
godot --headless --script res://tests/economy_test.gd
```

```text
After 30 seconds of mining: 190 crystal
Ordered a worker and a depot: supply 7 / 10
25 seconds later: 5 workers, 1 finished depot, supply 8 / 18
PASS: the economy works
```

Notice the middle line. The commands haven't run yet, because they only run on the next tick, so supply is still 7. That's the command queue from Chapter 5 at work.

Then update the determinism test. Units now carry `cargo`, buildings carry `progress` and `queue`, and each team has crystal and supply, so `state_hash` must cover all of it. The simplest way is to hash everything: start `parts` with `[tick, players]` and append each unit's whole dictionary, in sorted ID order as before. Godot's `hash()` looks inside arrays and dictionaries, so two runs with the same contents get the same number. Give the test's `COMMANDS` a harvest, a train order, a depot and a rally move for the base, then run it at both frame rates as before. Both runs should end with the same number.

## Peek at Starfall

Starfall's version of this chapter is the same loop with more rules. Its worker is the Pioneer, its base is the Colony Hub, its depot is the Provision Silo (100 crystal, +8 supply) and its barracks is the Muster Hall, which trains Riflemen.

![A right-click queues a harvest order. In fixed ticks, the Pioneer gathers crystal, finds an owned Colony Hub, deposits the cargo and repeats. The HUD reads the resulting balance from the simulation's players.](images/pioneer-harvest.png)

A Pioneer's harvest lives in `_process_worker_harvest_order` in [`scripts/engine/SimEngine.gd`](../scripts/engine/SimEngine.gd). It's the same walk, mine and carry home as yours, and it ends a mining trip with 5 crystal, like yours. Starfall runs 64 ticks a second rather than 20, and it measures mining in seconds rather than ticks. By default a trip takes a little under two seconds:

```gdscript
		var gather_seconds := 1.75
```

Most of the rest of that function handles crowds: workers wait their turn at a crystal and look for a free one nearby. Yours simply share.

Supply is counted the way you count it, from scratch. Here is the start of `_recompute_supplies`:

```gdscript
func _recompute_supplies() -> void:
	for pid in players.keys():
		players[pid]["supply_used"] = 0
		players[pid]["supply_cap"] = 0

	for u in units.values():
		var pid = u.get("neural_original_owner", u.owner)
		if not players.has(pid) or u.get("campaign_reserve", false) or u.get("hallucinated", false):
			continue
		var def = RTSData.get_unit_def(u["unit_type"])
		if u.build_progress >= 1.0:
			players[pid]["supply_cap"] += supply_from(u)
		if u["is_structure"] or u.unit_type == "brood_egg":
			for q in u["production_queue"]:
				players[pid]["supply_used"] += production_supply_reserved(q)
		else:
			players[pid]["supply_used"] += def.get("supply_cost", 1)
```

Reset to zero, finished things provide supply, queues reserve it and units use it: line for line, your `_count_supply`. The extras are units with an unusual owner (a mind-controlled unit still counts for its first owner), fake units that use nothing and, a few lines further down, a cap of 200.

![The Train command chooses a completed Muster Hall, charges crystal and reserves supply, advances the training queue, and spawns a Rifleman beside the Hall with a move order to its rally point.](images/rifleman-production.png)

Training follows the same path as yours. `_enqueue_unit_production` charges the cost and reserves the supply when the order is accepted. `_update_structures` advances each queue every tick, and when a unit is done, `_rally_spawn_position` finds a free spot on the building's edge facing the rally point. Where you refund in `_give_order`, Starfall has `_refund_pending_build`, called whenever a worker's paid-for build order is thrown away.

## When it goes wrong

**"Can't build there" on what looks like open ground.** A site must clear every rock, crystal and building by both radii plus half a unit. A depot (radius 1.5) at (18, 28) looks fine, but the boulder at (20, 30) has radius 2, and the two are only 2.8 apart, well under the 4 they need. The ghost tells you before you click: if it's red, the simulation will say no.

**Workers stop in the ridge's gap and wiggle.** That's the Chapter 6 waypoint rule: a unit has to stand exactly on a corner before turning. Check that `_walk` uses `close_enough`, the unit's radius, for every waypoint except the last.

**Units walk straight through a new building.** The grid was never rebuilt. `spawn_unit` must set `nav_dirty = true` for buildings, and `step` must rebuild from `_blockers()`, not just `rocks`.

## Try it yourself

1. **Crystals that run out.** Give each crystal an `amount` of 500 in `add_crystal`. When a worker finishes mining, take its `CARGO` out of the crystal's amount; when the amount reaches zero, stop drawing it (add a `crystal_removed` signal) and send the worker's order to the nearest crystal that's left. Remember the crystal is in `_blockers()`, so set `nav_dirty` when it goes.
2. **Rally to a crystal.** In StarCraft, if a base's rally point is on a crystal field, new workers start mining straight away. In `_order_move`, when a building's target is on a crystal, store the crystal's ID with the rally point. In `_spawn_from`, give a new worker a harvest order for that crystal instead of a move.

## Recap and what's next

`Defs` holds the rules of the game in one table. A building is a unit that never moves: it lives in `units`, blocks the grid, builds itself and then trains from a queue. Workers run a three-phase harvest order, and the crystal they bring home is a number in `players`. Orders pay through `_pay` when they're accepted, refusals go through `_reject` with a reason the player can read, and a cancelled or blocked building gives its money back. Supply is counted from scratch every tick. All of it runs inside the tick, so the determinism test still passes.

You have an economy, but nothing to spend it against. In Chapter 8, soldiers get weapons and health, buildings can be destroyed, a computer opponent builds its own base across the ridge, and the match ends when one side has no buildings left.
