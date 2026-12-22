# Inside AStarGrid2D — One Pioneer around a Provision Silo

*A source walkthrough for [Chapter 8 — How pathfinding is implemented](08-pathfinding.md)*

A Pioneer at `(12, 16)` receives a move order to `(50, 16)`. A Provision Silo at `(30, 16)` blocks the direct line. On the next simulation tick, Starfall Command marks four grid cells solid. Godot returns 20 grid points, and the game reduces them to a turn at `(31, 19)` followed by the exact destination at `(50, 16)`.

![Grid rebuild and the measured Pioneer route. The Silo blocks the straight line at map coordinate (30, 16), so the Pioneer goes through waypoint (31, 19) toward (50, 16). The schematic exaggerates the detour.](images/astar-pioneer-detour.png)

## Build and update the grid

`SimEngine` keeps a default `astar_grid: AStarGrid2D`. `load_scenario_dict()` rebuilds navigation after loading the terrain, deposits, and starting units. During play, `spawn_unit()` and `_remove_destroyed_unit()` set `nav_dirty = true` when they add or remove a structure. At the start of the next tick, the rebuild runs before the spatial index and unit orders. A Silo that finishes extending or retracting is handled in `_update_structures()`, which can also rebuild before unit orders run that same tick. [Scenario load](../scripts/engine/SimEngine.gd#L889), [fixed tick](../scripts/engine/SimEngine.gd#L2784), [structure updates](../scripts/engine/SimEngine.gd#L3664)

| Order | Actual call | Result |
| ---: | --- | --- |
| 1 | `_step_single_tick()` → `_rebuild_astar_grid()` when `nav_dirty` | Increment `_navigation_revision`, rebuild ground ledges, clear the alternate-grid cache and static indexes, and invalidate mobile unit paths. Pending orders stay in `orders`. |
| 2 | `_rebuild_astar_grid()` → `_index_footprint()` | Index present deposits and grounded, non-walkable structures in `_footprint_bins` for continuous line checks. The same pass collects the Silo in `_static_structures`. |
| 3 | `_rebuild_astar_grid()` → `_fill_navigation_grid(astar_grid, INFANTRY_CLEARANCE, false)` | Clear the Godot grid, set its region, cell size, offset, diagonal mode and heuristics, then call `grid.update()`. On this 64 × 40 map, the default grid has 32 × 20 cells of size 2, with an offset of `(1, 1)`. |
| 4 | `_fill_navigation_grid()` → `_mark_navigation_rect()` or `_mark_footprint()` | Mark static terrain and water where present, then rasterize present deposits and ground structures. `_mark_footprint()` calls `set_point_solid()` for grid points inside the expanded footprint. The tick clears `nav_dirty` after the rebuild returns. |

[Grid rebuild and solid marking](../scripts/engine/SimEngine.gd#L2956)

`grid.update()` prepares the lattice and clears existing per-point solidity and weights. That is why the code marks blockers **after** calling it. `DIAGONAL_MODE_ONLY_IF_NO_OBSTACLES` prevents diagonal corner cutting through a blocked neighboring cell. The grid uses octile heuristics for cost and estimation. [Godot 4.8 AStarGrid2D API](https://docs.godotengine.org/en/4.8/classes/class_astargrid2d.html)

For the default lattice, the center of cell `(i, j)` is `(2i + 1, 2j + 1)`. Adding the Silo’s 1.80 footprint radius, the Pioneer’s 0.85 clearance, and the 0.15 lattice margin gives a blocking radius of **2.80 map units**. Cells `(14, 7)`, `(15, 7)`, `(14, 8)`, and `(15, 8)` become solid. The continuous footprint check uses the two actual radii, so the engine also checks whether the straight segment between waypoints stays clear of the circle. [Footprint marking](../scripts/engine/SimEngine.gd#L3062), [continuous walk checks](../scripts/engine/SimEngine.gd#L3372)

## Turn one move order into a detour

A local ground click reaches `RTSMain._issue_smart_right_click()` → `_issue_player_command()` → `SimEngine.issue_command()` → `_issue_command_inner()`. The ordinary `"move"` branch stores a destination and a 1.5-unit arrival radius for this single unit. The order already exists when the next tick starts. [Player input](../scripts/RTSMain.gd#L1427), [command entry](../scripts/engine/SimEngine.gd#L8316)

| Order | Actual call | What happens in this run |
| ---: | --- | --- |
| 1 | `_step_single_tick()` → `_step_unit_order()` → `_update_unit_orders()` → `_step_move_order()` | After the grid rebuild, the Pioneer reads its first order. The `move` branch delegates to the move handler. |
| 2 | `_step_move_order()` → `_prepare_order_path()` → `_prepare_path()` | The empty `path` triggers a fresh route. A later tick can reuse a nonempty route while the goal remains within the handler’s tolerance. |
| 3 | `compute_smooth_path()` → `_compute_smooth_path()` → `_project_destination()` → `_has_clear_line_of_walk()` | Project the requested destination to a valid position. Here it stays `(50, 16)`. The Silo’s footprint blocks the direct segment, so the direct-path shortcut fails. |
| 4 | `_navigation_grid()` → `_trace_navigation_grid()` → `_find_nearest_walkable_cell()` for each endpoint | The Pioneer’s 0.85 radius uses the default infantry grid. The endpoints map to cell IDs `(6, 8)` and `(25, 8)`, whose grid points are `(13, 17)` and `(51, 17)`. |
| 5 | `_trace_navigation_grid()` → `grid.get_point_path(start, end, true)` → `_has_clear_line_of_walk()` | Godot returns 20 map-space points. Near the Silo they run along `y = 19`. The trace appends the exact goal if the final grid point can reach it, then probes ahead for the farthest waypoint it can walk toward on each segment. |
| 6 | Return to `_prepare_path()` and `_prepare_order_path()` | Store `[(31, 19), (50, 16)]` in `unit.path` and `(50, 16)` in `unit.nav_goal`. `_update_path_reach()` records reachability for the current navigation revision. |
| 7 | `_step_move_order()` → `_follow_path()` → `_move_toward_point()` | Set desired velocity toward the first waypoint. Once the Pioneer is close enough to the bend and the next segment is clear, `_follow_path()` can pop that waypoint before the Pioneer reaches its exact position. |
| 8 | `_step_single_tick()` → `_apply_steering_and_push_resolution()` → `_move_on_terrain()` | Apply the tick’s movement after the order pass. The ground step uses `_clamp_to_walkable()` where needed. The renderer later reads the resulting position. |

[Order dispatch](../scripts/engine/SimEngine.gd#L2890), [path query and smoothing](../scripts/engine/SimEngine.gd#L3125), [move handler](../scripts/engine/SimEngine.gd#L6476), [movement integration](../scripts/engine/SimEngine.gd#L7082)

The `true` argument to `get_point_path()` allows a partial path when the destination cannot be reached. If the coarse route stops short, `_compute_smooth_path()` can try 1-unit grids with integer and half-cell offsets. `_navigation_grid()` caches alternate grids by radius, cliff policy, cell size, and offset. This Silo route reaches the goal with the default grid. [Alternate grid selection](../scripts/engine/SimEngine.gd#L3073), [Godot partial-path semantics](https://docs.godotengine.org/en/4.8/classes/class_astargrid2d.html#class-astargrid2d-method-get-point-path)

<details>
<summary>Editable Mermaid call sequence</summary>

```mermaid
sequenceDiagram
    participant S as SimEngine
    participant G as Godot AStarGrid2D
    Note over S: spawn_unit(silo) → nav_dirty = true
    S->>S: issue_command(move) → _issue_command_inner()
    S->>S: _step_single_tick() → _rebuild_astar_grid()
    S->>S: _index_footprint() → _fill_navigation_grid()
    S->>G: clear() → set region and cell size → update()
    S->>G: _mark_footprint() → set_point_solid() for four cells
    S->>S: _step_unit_order() → _update_unit_orders() → _step_move_order()
    S->>S: _prepare_order_path() → _prepare_path() → compute_smooth_path()
    S->>S: _compute_smooth_path() → _project_destination() → _has_clear_line_of_walk()
    alt Direct line blocked by Silo
        S->>S: _navigation_grid() → _trace_navigation_grid() → _find_nearest_walkable_cell()
        S->>G: get_point_path((6, 8), (25, 8), true)
        G-->>S: 20 map-space points around the Silo
        S->>S: Append goal and smooth with _has_clear_line_of_walk()
        Note over S: Store path [(31, 19), (50, 16)]
    else Direct line clear
        Note over S: Store path [(50, 16)]
    end
    S->>S: _follow_path() → _move_toward_point()
    S->>S: _apply_steering_and_push_resolution() → _move_on_terrain()
```

</details>

## Lab — Read the route before and after removing the Silo

Save this script as `games/robos-rts/astar-trace.gd` and run `godot --headless --path games/robos-rts --script res://astar-trace.gd` from the repository root. The lab uses Godot 4.8. The warm-up step leaves the initial grid current before the Silo is spawned, so the next step shows the dirty flag take effect.

```gdscript
extends SceneTree

const START := Vector2(12, 16)
const SITE := Vector2(30, 16)
const GOAL := Vector2(50, 16)

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	await process_frame
	var sim := root.get_node("SimEngine")
	root.get_node("RTSCommanderAI").configure_from_scenario([])
	sim.reset_state(42, 64, 40)
	sim.paused = true
	sim.step_ticks(1)

	var pioneer: Dictionary = sim.spawn_unit("pioneer", 1, START)
	var silo: Dictionary = sim.spawn_unit("silo", 1, SITE)
	sim.issue_command([pioneer.tag], "move", GOAL)
	print(sim.tick, " dirty=", sim.nav_dirty, " path=", pioneer.path)

	sim.step_ticks(1)
	var grid: AStarGrid2D = sim.astar_grid
	print(grid.get_point_path(Vector2i(6, 8), Vector2i(25, 8), true))
	print(sim.tick, " pos=", pioneer.pos, " path=", pioneer.path)

	while not pioneer.orders.is_empty() and sim.tick < 700:
		sim.step_ticks(1)
		if sim.tick == 64 and "--remove-silo" in OS.get_cmdline_user_args():
			sim._remove_destroyed_unit(silo)
		if sim.tick in [65, 128, 168] or pioneer.orders.is_empty():
			print(sim.tick, " pos=", pioneer.pos, " path=", pioneer.path)
	quit(int(not pioneer.orders.is_empty()))
```

| Tick | Measured position, rounded | What changed with the Silo in place |
| ---: | --- | --- |
| 1, after the command | `(12.000, 16.000)` | The move order is queued. The Silo has marked navigation dirty. The cached grid is still open and the Pioneer’s path is empty. |
| 2 | `(12.108, 16.017)` | The grid rebuild marks four cells solid. The Pioneer stores two waypoints and takes its first step. |
| 128 | `(25.721, 18.166)` | The Pioneer is still approaching the bend. |
| 168 | `(30.042, 18.816)` | The next segment is clear, so `_follow_path()` drops the bend waypoint and heads toward `(50, 16)`. |
| 340 | `(48.562, 16.203)` | The Pioneer is within 1.5 units of the goal. The move handler clears the order and path, and saves this position as `home_pos`. |

Repeat with `--remove-silo` as a Godot user argument after `--`. At tick 64, removal sets `nav_dirty` while cell `(15, 8)` is still solid in the cached grid. At tick 65, the cell is open and the navigation revision increments. The Pioneer’s move order still targets `(50, 16)`, but its new path is just `[(50, 16)]`. Its next position is approximately `(18.916, 17.071)`, from `(18.806, 17.075)` one tick earlier. [Route changes regression](../tests/test_route_changes.gd), [route clearance regression](../tests/test_route_clearance.gd), [blocked navigation regression](../tests/test_blocked_navigation.gd)

See [Inside local steering](08-inside-local-steering.md) for a measured time series of two Pioneers yielding, nudging, and replanning around each other.
