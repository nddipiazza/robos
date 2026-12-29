# Chapter 6 — Find a path and move through a crowd

In Chapter 4 you sent your units to the far side of a corner post and watched them walk straight through it, and through each other, and end up stacked on one spot. Chapter 5 gave each unit in a group its own spot, but they still walk in straight lines through anything in the way. This chapter fixes both problems. Units will plan a route around obstacles, follow it, and keep a little distance from each other along the way.

You'll do it inside the simulation you built in Chapter 5, so everything in this chapter happens on ticks, in a fixed order, and the determinism test still has to pass at the end.

## What you'll build

- Rocks that belong to the game, not just to the scene: a ridge down the middle of the map with one gap, and a few boulders.
- A `Nav` class that cuts the map into a grid of cells and asks Godot's `AStarGrid2D` for a route between two points.
- Route smoothing, so units walk in long straight lines instead of zig-zagging from cell to cell.
- Units that follow their route, one waypoint at a time, and plan a new one when the map changes.
- A gold line on the ground showing where each selected unit is headed.
- A simple push that keeps units from standing inside each other.
- A test that sends the whole army across the ridge and checks that nobody walked through a rock.

Start from your Chapter 5 project. The finished version is in [`games/robos-rts/book/outpost/chapter-06/`](outpost/chapter-06/).

![Outpost with a ridge of grey rocks down the middle of the map. Four selected units have gold route lines that bend through the gap in the ridge toward a point on the far side.](images/ch06-routes.png)

## The idea: plan on a grid, walk in straight lines

A person looking at the map can see the gap in the ridge at once. A program can't "see" anything; it needs the map in a form it can search. The usual trick is to lay a grid over the ground, like graph paper, and mark each square, called a **cell**, as open or **solid**. Outpost's map is 64 by 40, so with cells one unit wide that's 64 × 40 cells.

Now "how do I get from here to there?" becomes "which chain of open cells joins this cell to that one?", and there is a classic answer called **A\*** (say "A star"). A\* starts at your cell and spreads out to neighbouring cells, always exploring next the cell that looks most promising: the one with the shortest distance walked so far *plus* a straight-line guess of the distance still to go. Because it always works on the most promising cell, it finds the shortest chain of cells without exploring the whole map. You don't have to write A\* yourself. Godot has it built in, for exactly this kind of grid, as `AStarGrid2D`.

Two details make the grid fit real units.

**Clearance.** A unit isn't a point; a soldier is a circle 0.6 units across from its centre to its edge. If you only mark the cells a rock covers, a soldier's centre could pass right next to the rock while its body overlaps it. The fix is to make every rock *bigger* on the grid by the radius of a unit, called the **clearance**. Then you can treat the unit as a point: wherever its centre can go on the grid, its whole body fits.

**Smoothing.** A\* hands back the centres of the cells along the route, which makes a jagged staircase whenever the route isn't straight up, down or diagonal. Units that follow it look robotic. So after A\* has found the route, you walk along it and throw away every point the unit could skip by walking in a straight line. What's left is a few **waypoints**, the corners of the route.

On top of that, units need to deal with each other. Planning routes around other units would be slow and pointless, because the others keep moving. Instead, each tick, after everybody has moved, any two units that overlap get pushed apart. That's called **separation**, and it's the simplest kind of **steering**: small corrections to movement that happen every tick, as opposed to the big plan made once.

## Build it

### Step 1: Rocks become game data

The corner posts from Chapter 3 are only pictures. The simulation has never heard of them, which is why units walk through them. Anything that blocks movement has to live in the simulation, so in this step obstacles move into `sim.gd` as **rocks**, and the scene only draws them.

Open `main.tscn` and delete the four `Post` nodes. Then add the rocks to the top of `sim.gd`, under the other variables. The `Nav` class doesn't exist yet; you'll write it in the next step, and Godot will complain until you do.

```gdscript
signal rock_added(rock: Dictionary)
```

```gdscript
var rocks: Array[Dictionary] = []
var nav := Nav.new()
var nav_dirty := true         # true when rocks changed and the grid is out of date
```

In `start`, clear them along with everything else:

```gdscript
	rocks.clear()
	nav_dirty = true
```

Each rock is a dictionary with a position and a radius. Adding one goes through a single function, so nothing can add a rock and forget to mark the grid out of date:

```gdscript
func add_rock(pos: Vector2, radius: float) -> void:
	var rock := {"pos": pos, "radius": radius}
	rocks.append(rock)
	nav_dirty = true
	rock_added.emit(rock)
```

Now give `_setup_map` some rocks, before the units:

```gdscript
func _setup_map() -> void:
	# A ridge of rocks from the top edge to the bottom, with one gap in it.
	for y in range(0, 41, 2):
		if y != 20 and y != 22:
			add_rock(Vector2(40, y), 1.2)
	# A few loose boulders, and the four corner posts.
	add_rock(Vector2(20, 30), 2.0)
	add_rock(Vector2(14, 12), 1.5)
	add_rock(Vector2(52, 12), 2.5)
	for corner in [Vector2(2, 2), Vector2(62, 2), Vector2(2, 38), Vector2(62, 38)]:
		add_rock(corner, 0.7)
```

The ridge is a column of rocks two units apart at x = 40, running the full height of the map, with the ones at y = 20 and y = 22 left out. That leaves a gap a little under four units wide. To get from the left half of the map to the right, every unit has to go through it.

`rock_added` works exactly like `unit_spawned` from Chapter 5: the simulation announces the new rock, and `main.gd` draws it. Add a colour constant at the top of `main.gd`:

```gdscript
const ROCK_COLOR := Color(0.5, 0.47, 0.43)
```

connect the signal in `_ready`, before `Sim.start`, so you hear about the rocks made during start:

```gdscript
	Sim.unit_spawned.connect(_on_unit_spawned)
	Sim.rock_added.connect(_on_rock_added)
	Sim.start(MATCH_SEED)
```

and build a mesh for each rock:

```gdscript
func _on_rock_added(rock: Dictionary) -> void:
	var mesh := CylinderMesh.new()
	mesh.bottom_radius = rock.radius
	mesh.top_radius = rock.radius * 0.7
	mesh.height = 1.5
	var material := StandardMaterial3D.new()
	material.albedo_color = ROCK_COLOR
	mesh.material = material
	var view := MeshInstance3D.new()
	view.mesh = mesh
	view.position = Map.to_world(rock.pos, 0.75)
	add_child(view)
```

That's the same thing you did by hand in the editor for the posts in Chapter 3, written as code: a mesh, a material, and a `MeshInstance3D` to show them. A cylinder that's narrower at the top looks enough like a rock for now. The height of 0.75 lifts it by half its height so it sits on the ground.

### Step 2: The grid

Make a new script, `nav.gd`. Like `Map`, it has a `class_name`, so any script can use it by name. It extends `RefCounted` rather than `Node`, because it's not something in the scene, just an object that holds data and gets cleaned up when nothing uses it any more.

```gdscript
class_name Nav
extends RefCounted
## Finds walkable routes across the map with Godot's AStarGrid2D.
##
## The map is cut into 1 x 1 cells. A cell is solid when a unit standing on
## its centre would touch a rock.

const CLEARANCE := 0.6     # the radius of the widest unit
const SEARCH_LIMIT := 12   # how far to look for an open cell near a blocked one

var grid := AStarGrid2D.new()


func rebuild(rocks: Array[Dictionary]) -> void:
	grid = AStarGrid2D.new()
	grid.region = Rect2i(0, 0, int(Map.SIZE.x), int(Map.SIZE.y))
	grid.cell_size = Vector2.ONE
	grid.offset = Vector2(0.5, 0.5)
	grid.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_ONLY_IF_NO_OBSTACLES
	grid.update()
	for rock in rocks:
		_mark_circle(rock.pos, rock.radius + CLEARANCE)
```

`rebuild` makes a fresh grid each time, so no solid cell is left over from the last one. Going through the settings:

- `region` is the grid's size in cells: 64 by 40, the same as the map, so cell `(x, y)` covers the square from `(x, y)` to `(x + 1, y + 1)`.
- `cell_size` is how big a cell is in map units, and `offset` moves each cell's point to its centre. When the grid tells you where cell `(40, 20)` is, it answers `(40.5, 20.5)`.
- `DIAGONAL_MODE_ONLY_IF_NO_OBSTACLES` lets a route move diagonally, but only when both of the cells beside the diagonal are open. Without it, routes would cut across the corner of a solid cell.
- `update()` builds the grid's internal data from those settings. **Mark solid cells after calling it**: `update()` starts every cell out as open.

Marking a rock means marking every cell whose centre is within the rock's radius plus the clearance:

```gdscript
func _mark_circle(center: Vector2, reach: float) -> void:
	for x in range(floori(center.x - reach), ceili(center.x + reach) + 1):
		for y in range(floori(center.y - reach), ceili(center.y + reach) + 1):
			var cell := Vector2i(x, y)
			if grid.is_in_boundsv(cell) and grid.get_point_position(cell).distance_to(center) < reach:
				grid.set_point_solid(cell)
```

The two loops cover a square of cells around the rock; the `if` keeps only the ones inside the circle, and skips any that fall off the edge of the map. `Vector2i` is a `Vector2` made of whole numbers, which is what grids use for cell coordinates.

The clearance is 0.6, a soldier's radius, for every unit. Workers are a little smaller and could squeeze through gaps a soldier can't, but one grid for everybody is much simpler, and nobody will notice in Outpost.

### Step 3: Asking for a route

Add the function the rest of the game calls:

```gdscript
## A list of points from `from` to `to` that goes around rocks.
## The unit's own position is not included; the last point is where it stops.
func find_path(from: Vector2, to: Vector2) -> Array[Vector2]:
	var start := _nearest_open_cell(from)
	var goal := _nearest_open_cell(to)
	var path: Array[Vector2] = []
	for point in grid.get_point_path(start, goal, true):
		path.append(point)
	# Finish on the exact click, not on the centre of its cell.
	if not path.is_empty() and _cell_of(to) == goal and path.back() == grid.get_point_position(goal):
		path.append(to)
	return _smooth(from, path)
```

`get_point_path` is where A\* runs. You give it two cells and it returns the centres of every cell on the shortest route between them. The `true` at the end allows a **partial path**: if the goal can't be reached at all, say it's inside a ring of rocks, you get a route to the closest cell it *can* reach, instead of nothing.

Then, if the player clicked inside an open cell, the exact click point goes on the end. Otherwise the unit would stop at the middle of the cell, up to 0.7 units from where you clicked, and that looks sloppy.

The first and last lines need two small helpers. `_cell_of` turns a map point into the cell it's in, clamped to the map so a click on the very edge still lands in a real cell:

```gdscript
func _cell_of(point: Vector2) -> Vector2i:
	return Vector2i(
		clampi(floori(point.x), 0, grid.region.size.x - 1),
		clampi(floori(point.y), 0, grid.region.size.y - 1))
```

`_nearest_open_cell` handles a question the player will ask all the time without meaning to: "go *there*", where *there* is the middle of a rock, or so close to one that the cell is solid. A\* can't start or end on a solid cell, so you look outwards in growing squares for the nearest open one:

```gdscript
func _nearest_open_cell(point: Vector2) -> Vector2i:
	var center := _cell_of(point)
	for ring in SEARCH_LIMIT:
		var best := center
		var best_dist := INF
		for x in range(center.x - ring, center.x + ring + 1):
			for y in range(center.y - ring, center.y + ring + 1):
				var cell := Vector2i(x, y)
				if not grid.is_in_boundsv(cell) or grid.is_point_solid(cell):
					continue
				var dist := grid.get_point_position(cell).distance_squared_to(point)
				if dist < best_dist:
					best = cell
					best_dist = dist
		if best_dist < INF:
			return best
	return center
```

On the first pass, `ring` is 0 and the square is just the cell itself; if it's open, you're done. Otherwise the square grows by one cell on every side, and the first time it contains any open cells, you take the one nearest the click. `distance_squared_to` skips the square root, which you don't need when you're only comparing distances.

### Step 4: Smoothing

Now the clean-up. Starting from the unit, look along the route for the furthest point you can walk to in a straight line. Keep that point, stand on it, and look again:

```gdscript
## Skips every waypoint the unit can reach in a straight line anyway.
func _smooth(from: Vector2, points: Array[Vector2]) -> Array[Vector2]:
	var result: Array[Vector2] = []
	var anchor := from
	var i := 0
	while i < points.size():
		var furthest := i
		while furthest + 1 < points.size() and has_line_of_walk(anchor, points[furthest + 1]):
			furthest += 1
		result.append(points[furthest])
		anchor = points[furthest]
		i = furthest + 1
	return result
```

On an open field, the unit can see the whole route from where it stands, so the result is one point: the destination. Through the gap in the ridge it's usually two or three.

"Can I walk in a straight line from here to there?" is answered by stepping along the line a quarter of a unit at a time and checking that every step lands in an open cell:

```gdscript
## True when every step along the straight line from a to b is walkable.
func has_line_of_walk(a: Vector2, b: Vector2) -> bool:
	var steps := ceili(a.distance_to(b) / 0.25)
	for i in range(1, steps + 1):
		if not is_walkable(a.lerp(b, float(i) / steps)):
			return false
	return true
```

```gdscript
func is_walkable(point: Vector2) -> bool:
	var cell := Vector2i(point.floor())
	return grid.is_in_boundsv(cell) and not grid.is_point_solid(cell)
```

`lerp`, which you met in Chapter 5 for smooth drawing, gives the point a fraction of the way from `a` to `b`. Sampling isn't perfect: a line could clip the corner of a solid cell between two samples. With samples a quarter of a cell apart, and rocks already grown by the clearance, it's close enough.

### Step 5: Rebuild the grid when rocks change

Back in `sim.gd`, the grid has to be built before anybody asks for a route, and built again whenever the rocks change. That's what `nav_dirty` is for. Put this at the very top of `step()`:

```gdscript
func step() -> void:
	if nav_dirty:
		nav.rebuild(rocks)
		nav_dirty = false
		for id in units:
			units[id].path = []   # old routes may cross the new rocks
```

`start` sets `nav_dirty` to `true`, so the first tick of every match builds the grid. After that it's only rebuilt if something calls `add_rock` again. A flag like this, "something changed, redo the work later", is called a **dirty flag**. It means that adding ten rocks in one tick costs one rebuild, not ten.

Throwing away every unit's route is the simplest way to make sure nobody follows a route through a rock that wasn't there when the route was made. Each unit will plan a new one on its next step.

### Step 6: Follow the route

Each unit now carries its route. Add `"path": []` to the dictionary in `spawn_unit`:

```gdscript
	var unit := {
		"id": id, "kind": kind, "team": team,
		"pos": pos, "prev_pos": pos, "orders": [], "path": [],
	}
```

When a new move replaces the unit's orders, its old route is no longer any use, so `_order_move` clears it. A Shift-queued move leaves the current route alone, because the unit is still finishing its current order:

```gdscript
		if command.queue:
			unit.orders.append(order)
		else:
			unit.orders = [order]
			unit.path = []
```

And `_step_unit` now walks toward the next waypoint instead of straight at the target:

```gdscript
func _step_unit(unit: Dictionary) -> void:
	if unit.orders.is_empty():
		return
	var order: Dictionary = unit.orders[0]
	if unit.path.is_empty():
		unit.path = nav.find_path(unit.pos, order.target)
		if unit.path.is_empty():
			unit.orders.pop_front()   # nowhere to go
			return
	var waypoint: Vector2 = unit.path[0]
	var speed: float = KINDS[unit.kind].speed
	unit.pos = unit.pos.move_toward(waypoint, speed * TICK_DT)
	if unit.pos.distance_to(waypoint) < 0.01:
		unit.path.pop_front()
		if unit.path.is_empty():
			unit.orders.pop_front()   # arrived; the next order plans its own path
```

An empty path means one of two things: the unit hasn't planned yet, or it has just finished. The function keeps them apart by when it looks. At the start of the step, an empty path means "plan one". After moving, the path only becomes empty when the unit reaches its last waypoint, so that means "this order is done". Either way, the next order starts with an empty path and plans its own route.

A unit plans its route once, when it starts an order, not every tick. A\* across a whole map is quick, but not so quick that you want a hundred units doing it twenty times a second.

Run the game. Select everyone and right-click on the far side of the ridge. The units head for the gap, file through, and fan out to their spots on the other side.

### Step 7: See the route

It's hard to tell what a unit is thinking just by watching it, so draw each selected unit's route as a line on the ground. In `main.tscn`, add a `MeshInstance3D` under `Main` and call it `PathLines`. In the Inspector:

1. Set **Mesh** to **New ImmediateMesh**. An `ImmediateMesh` is a mesh you rebuild from code whenever you like, which is just what a line that changes every frame needs.
2. Under **Geometry**, set **Material Override** to **New StandardMaterial3D**. Click the material, set **Shading > Shading Mode** to **Unshaded**, and set **Albedo > Color** to a bright gold.

Unshaded means the light and shadows don't affect it, so the line is the same bright colour everywhere. In `main.gd`, add the node to the `@onready` variables:

```gdscript
@onready var path_lines: MeshInstance3D = $PathLines
```

then call a new function at the end of `_process`, after the units have been placed:

```gdscript
	_draw_paths()


## Draws the route each selected unit is following, as a line on the ground.
func _draw_paths() -> void:
	var lines: ImmediateMesh = path_lines.mesh
	lines.clear_surfaces()
	for id in selected:
		var unit: Dictionary = Sim.units[id]
		if unit.path.is_empty():
			continue
		lines.surface_begin(Mesh.PRIMITIVE_LINE_STRIP)
		lines.surface_add_vertex(Map.to_world(unit.pos, 0.1))
		for point in unit.path:
			lines.surface_add_vertex(Map.to_world(point, 0.1))
		lines.surface_end()
```

Every frame, the old lines are thrown away and new ones drawn. A **line strip** joins each point to the next, so each unit gets one line from where it stands through all its remaining waypoints. The 0.1 lifts it just above the ground so the grass doesn't hide it.

Run the game, select a few units and send them across the ridge. You should see something like the picture at the start of the chapter: gold lines that run to the gap, bend, and spread out on the far side. As each unit reaches a waypoint, that corner disappears from its line.

### Step 8: Keep your distance

Send everybody to one spot. They now come through the gap nicely, but they still walk through each other on the way. Add a separation pass to `step()`, after all the units have moved:

```gdscript
	var ids := units.keys()
	ids.sort()
	for id in ids:
		var unit: Dictionary = units[id]
		unit.prev_pos = unit.pos
		_step_unit(unit)
	_separate(ids)
	tick += 1
```

and the pass itself:

```gdscript
## Pushes apart any two units that overlap. A unit with orders shoves an idle
## unit out of its way; two moving (or two idle) units share the push.
func _separate(ids: Array) -> void:
	for i in ids.size():
		for j in range(i + 1, ids.size()):
			var a: Dictionary = units[ids[i]]
			var b: Dictionary = units[ids[j]]
			var min_dist: float = KINDS[a.kind].radius + KINDS[b.kind].radius
			var offset: Vector2 = b.pos - a.pos
			var dist := offset.length()
			if dist >= min_dist:
				continue
			var away := offset / dist if dist > 0.001 else Vector2.RIGHT
			var overlap := min_dist - dist
			var a_share := 0.5
			if a.orders.is_empty() != b.orders.is_empty():
				a_share = 1.0 if a.orders.is_empty() else 0.0
			_nudge(a, -away * overlap * a_share)
			_nudge(b, away * overlap * (1.0 - a_share))
```

Two circles overlap when their centres are closer than the sum of their radii. The two loops visit every pair of units once (`j` always starts after `i`), in the sorted order that keeps the simulation the same on every computer. For each pair that overlaps, `away` is the direction from `a` to `b`, shrunk to length 1, and the overlap is how far they need to move apart in total. If two units are exactly on top of each other there's no direction between them, so they're pushed apart sideways.

Who moves? Normally they share the push, half each. But if one has orders and the other is standing idle, the idle one takes all of it. Without that rule, a unit arriving at a crowded spot pushes back and forth against a unit already standing there, and never quite reaches its waypoint, so its order never ends. With it, the moving unit walks to its spot and the idle unit shuffles aside, which is how RTS players expect units to behave.

A push must never shove a unit into a rock:

```gdscript
func _nudge(unit: Dictionary, by: Vector2) -> void:
	var to: Vector2 = unit.pos + by
	if nav.is_walkable(to):
		unit.pos = to
```

Run the game and send everybody to one point again. They arrive as a small cluster instead of a single stack, and if you send a few units through a group that's standing still, the idle ones step aside.

Checking every pair is fine for a few dozen units. For hundreds it gets slow, because the number of pairs grows with the square of the number of units. Real games first sort units into a coarse grid of "buckets" and only compare units in nearby buckets. Outpost doesn't need it yet.

### Step 9: Test it

First, run the determinism test from Chapter 5 again. You don't need to change it. Its commands send units across the ridge now, through route planning and separation, and both runs should still end in the same state:

```sh
godot --headless --script res://tests/determinism_test.gd
```

```text
PASS: both runs match
```

It passes because everything you added follows the rules from Chapter 5. The grid is rebuilt at the start of a tick, routes are planned inside a tick, and separation visits pairs in sorted order. Nothing reads the clock or uses the global random numbers.

Then add a test for the new behaviour, `tests/path_test.gd`. It sends all seven units across the ridge, watches every tick for a unit inside a rock, and at the end checks that everyone arrived and nobody overlaps:

```gdscript
func _initialize() -> void:
	var sim: Node = SimScript.new()
	sim.start(7)
	sim.step()   # the first tick builds the grid

	var route: Array[Vector2] = sim.nav.find_path(Vector2(30, 18), Vector2(50, 28))
	print("Route across the ridge: ", route)

	sim.issue_command({"type": "move", "team": 1, "ids": [1, 2, 3, 4, 5, 6, 7],
			"target": Vector2(50, 10), "queue": false})
	var ok := true
	for i in 400:
		sim.step()
		for id in sim.units:
			var unit: Dictionary = sim.units[id]
			for rock in sim.rocks:
				if unit.pos.distance_to(rock.pos) < rock.radius:
					print("FAIL: unit %d is inside a rock on tick %d" % [id, sim.tick])
					ok = false
```

This test calls `step()` directly, one tick at a time, instead of pretending to be frames. That's fine here: it's checking what happens on the ground, not whether frame rates matter. The end of the file checks arrival and overlap the same way. Open the checkpoint's copy to see it whole. Run it:

```sh
godot --headless --script res://tests/path_test.gd
```

```text
Route across the ridge: [(42.5, 22.5), (50, 28)]
PASS: every unit went around the rocks
```

The route is just two waypoints. The unit at (30, 18) can see straight through the gap to a point just past it, and from there straight to the destination. Everything else A\* found was smoothed away.

The group's target, (50, 10), is right beside the big boulder at (52, 12) on purpose. The point itself, and some of the units' spread-out spots around it, are inside the boulder's clearance, so `_nearest_open_cell` moves those routes' ends to the edge of the solid cells. Everyone still arrives.

## Peek at Starfall

Starfall builds its grid in `_fill_navigation_grid`, in [`games/robos-rts/scripts/engine/SimEngine.gd`](../scripts/engine/SimEngine.gd). The start will look very familiar:

```gdscript
func _fill_navigation_grid(grid: AStarGrid2D, clearance: float, ignore_cliffs: bool, cell_size: float = PATH_CELL_SIZE, lattice_offset: float = 0.5) -> void:
	grid.clear()
	grid.region = Rect2i(0, 0, ceili(map_width / cell_size), ceili(map_height / cell_size))
	grid.cell_size = Vector2.ONE * cell_size
	grid.offset = grid.cell_size * lattice_offset
	grid.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_ONLY_IF_NO_OBSTACLES
	grid.default_compute_heuristic = AStarGrid2D.HEURISTIC_OCTILE
	grid.default_estimate_heuristic = AStarGrid2D.HEURISTIC_OCTILE
	grid.update()
```

Region, cell size, offset at the centre of the cell, the same diagonal rule, then `update()` before anything is marked solid. The **heuristic** lines choose how A\* guesses the distance still to go; "octile" is the right guess when diagonal moves are allowed. After this come the solid cells: map edges, cliffs, water, crystal fields and buildings, each grown by the clearance, just as your rocks are. Starfall's cells are 2 units wide, because its map is bigger, and when a narrow gap falls between rows of coarse cells it tries again on a finer 1-unit grid. It also keeps a separate grid for each unit size, so a small unit really can squeeze through a gap that a big one can't.

The route itself comes from `_trace_navigation_grid`, a few functions further down. It finds the nearest walkable cell to each end, calls `get_point_path(start, end, true)` like your `find_path`, adds the exact goal, and smooths the result with straight-line checks.

![Three gameplay frames following one Pioneer. The first shows a selected Pioneer and a Move destination beyond the Silo. The second shows the Pioneer passing alongside the Silo. The third shows it on the far side after finishing the order.](images/pathfinding-silo-detour.png)

Where Starfall goes much further is steering. Its `_apply_steering_and_push_resolution` starts edging units apart *before* they touch, lets one unit wait for another at a narrow gap, and plans a new route when a unit has been stuck for a while. Your separation only fixes overlaps after they happen, which is enough for a handful of units on an open map.

For a deeper Starfall lab, start with the [rendered pathfinding scenarios and east-bank AI recovery](08-pathfinding.md). [Building and updating AStarGrid2D](08-inside-astargrid2d.md) follows the same Pioneer through actual grid calls. The [local steering time series](08-inside-local-steering.md) follows two workers frame by frame through avoidance, pushing and replanning.

## When it goes wrong

**Nothing is solid; units walk straight through the rocks.** Check that `_mark_circle` runs *after* `grid.update()` in `rebuild`. `update()` makes every cell open, so anything marked before it is wiped. Also check that `start` sets `nav_dirty` to `true`, or the grid is never built at all.

**A unit ignores a click on a rock.** If `_nearest_open_cell` returns the solid cell itself, `get_point_path` finds no route, `find_path` returns an empty list, and `_step_unit` drops the order as "nowhere to go". That happens if the search gives up too early: make sure `SEARCH_LIMIT` is large enough for your biggest rock.

**Two units shuffle back and forth in the gap.** When two units walk at each other head-on, the push between them points straight back along their paths, so neither gets past. Separation only pushes apart; it doesn't steer around. It's rare, because group spots are scattered, but you will see it. It's the problem Starfall's yielding at narrow gaps solves.

**The determinism test fails after your own changes.** Look for anything you added that doesn't happen inside a tick in a fixed order: iterating `units` without sorting the IDs first, using global `randf()`, or changing rocks from `main.gd` instead of from inside the simulation.

## Try it yourself

1. **Drop a rock during play.** Rocks can only change inside the simulation, so make it a command. Add a `"rock"` case to `_apply_command` that calls `add_rock(command.target, 1.5)`. In `main.gd`, when the player presses R, issue `{"type": "rock", "team": PLAYER_TEAM, "target": ...}` at the point under the mouse (`get_viewport().get_mouse_position()` gives you the screen position). Drop a rock in the middle of the gap while units are walking toward it, and watch their gold lines jump to the long way round on the next tick. `nav_dirty` did that.
2. **Show the grid.** Write a function in `main.gd` that loops over every cell of `Sim.nav.grid` and, for each solid one, draws a small dark square on the ground with the same `ImmediateMesh` trick as the route lines (use `Mesh.PRIMITIVE_TRIANGLES`, two triangles per square). Draw it once after `Sim.start` and again when a rock is added. You'll see each rock as a blocky circle, bigger than the rock by the clearance, and the two open rows in the ridge's gap.

## Recap and what's next

Rocks now belong to the simulation, and a `Nav` grid knows which cells a unit can stand on. When a unit starts an order, A\* finds the shortest chain of open cells, smoothing turns it into a few straight walks, and the unit follows them one waypoint at a time. A dirty flag rebuilds the grid when the rocks change. Separation pushes overlapping units apart each tick, idle ones out of the way of busy ones. And it all still runs on ticks, so the determinism test still passes.

Your units can now get anywhere on the map. In Chapter 7 you give them a reason to go there: crystals to mine, a base to bring them back to, and buildings to make more units with.
