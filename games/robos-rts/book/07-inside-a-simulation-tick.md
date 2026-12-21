# Inside one 64 Hz simulation tick

*A source walkthrough for Chapters 7 and 8*

For the current grid rebuild, move handler, and a measured detour around a building, see [Inside AStarGrid2D](08-inside-astargrid2d.md). The general tick lab below was measured on the [original walkthrough revision](https://github.com/nddipiazza/robos/tree/3ef5d6015fdf3e4e70da2b2583cd4248498fcb85/games/robos-rts).

Select one Pioneer and right-click empty ground on the far side of an obstacle. Follow that unit’s `tag` as the input handler stores its order, the simulation computes where it can move, and the renderer places the Pioneer’s mesh. This example follows the machine running the authoritative simulation, either a local game or the co-op host.

![A move order passes from the input event into the fixed tick. The tick reads the order, follows a route, and writes the position after steering. The rendered frame uses that position to update the Pioneer’s mesh transforms.](images/simulation-tick.png)

## The click stores an order

1. `RTSMain._unhandled_input()` receives the right-click. `RTSMain.screen_to_world()` delegates to `RTSWorld3D.screen_to_world()`, which projects a `Camera3D` ray and uses `SimEngine.get_elevation_at()` to find the point on the terrain. The result is a `Vector2` in map coordinates.
2. `RTSMain._issue_smart_right_click()` gets the selected owned unit tags. A click on empty ground takes the `move` branch. `_issue_order()` calls `SimEngine.issue_command()` directly in a local game. In co-op it goes through `RTSCoop.issue_order()` and the host applies the command, as traced in Chapter 16. [Input code](../scripts/RTSMain.gd), [camera projection](../scripts/RTSWorld3D.gd), [co-op walkthrough](16-inside-the-coop-engine.md)
3. `SimEngine.issue_command()` finds the unit by tag. With Shift released, `queue` is false and it clears the previous orders and path. It appends a dictionary with `type = "move"`, `target_pos`, and `arrival_radius`. For one selected unit, the computed arrival radius is `0.85 + sqrt(1) × 0.65 = 1.5` map units. At this point the order is stored and the unit is still at its original position. [Command handler](../scripts/engine/SimEngine.gd)

## The actual call order inside the tick

`SimEngine._process(delta)` accumulates frame time. For each `TICK_DT = 1.0 / 64.0` of available game time, it calls `step_ticks(1)`, which calls `_step_single_tick()` until the match is marked finished. That increment is **15.625 ms of game time**. A rendered frame can advance zero, one, or several ticks. A headless test can call `step_ticks()` directly to advance by a known count. [Simulation clock](../scripts/engine/SimEngine.gd)

| Order | Call or operation in `_step_single_tick()` | What it does |
| --- | --- | --- |
| 1 | Increment `tick` and set `sim_time` | Establish the time for this step. |
| 2 | `coop_mission.before_tick(self)` | In co-op, check for warnings or waves due at this time. |
| 3 | `_rebuild_astar_grid()` | Run when `nav_dirty` is set, then clear the flag. Update the static navigation grid and invalidate mobile route caches. |
| 4 | `_rebuild_spatial_grid()` | Bucket current units by map position for nearby-unit queries. |
| 5 | `RTSCommanderAI.step_ai(TICK_DT * 8.0)` | Run every eighth tick. |
| 6 | `_update_structures(TICK_DT)` | Advance construction and production. |
| 7 | Sort unit tags, save `prev_pos`, call `_update_unit_timers()`, then `_update_unit_orders()` | Visit each surviving entity in tag order. Only non-structures reach the order update. |
| 8 | `_apply_steering_and_push_resolution(all_tags, TICK_DT)` | Integrate movement and resolve nearby overlaps. |
| 9 | `_check_match_result()` | Check whether play ends. In a running co-op mission this calls `coop_mission.after_tick(self)`. |
| 10 | `emit_signal("simulation_ticked", tick)` | Publish that the step completed. |

## How the Pioneer gets from its order to a new position

**Read the order.** `_update_unit_orders()` resets `u["vel"]`, then reads the first entry in `u["orders"]`. For `move`, it checks the distance to the goal and whether the unit can settle beside allies that already arrived. On arrival it removes the order, clears the route, and records the current position as `home_pos`. Otherwise it calls `_follow_order_path(u, target_pos, dt)`.

**Find the next waypoint.** `_follow_order_path()` reuses `u["path"]` while it has waypoints and its cached goal is within three map units of the current target. For a new order with an empty path, it calls `compute_smooth_path()` and records the target in `nav_goal`. The wrapper times `_compute_smooth_path()`, which runs `_has_clear_line_of_walk()` first. A clear route returns the destination alone. For a blocked route, it maps the endpoints onto two-unit cells, uses `_find_nearest_walkable_cell()` when needed, and calls `astar_grid.get_point_path()`. The GDScript then converts grid points to waypoints and uses the same clearance check to skip intermediate points where it can. If A* returns no points, the current fallback is the original destination. Check the state of the order and the resulting position before concluding that the destination is reachable.

**Choose a velocity.** `_follow_order_path()` uses the first waypoint and advances to the next one when the unit is close enough. `_move_toward_point()` normalizes the direction to that waypoint, applies the unit’s speed and any active speed modifiers, and writes `u["vel"]` and `u["facing"]`. This is the requested velocity for the step. The position is still the old one.

**Move and resolve crowding.** After the per-unit order loop, `_apply_steering_and_push_resolution()` queries nearby units with `query_units_in_radius()`. It adds a separation force and may nudge an idle ally aside if the mover’s `push_priority` is high enough. It caps the resulting velocity, proposes `position + final_vel * TICK_DT`, and writes the result of `_clamp_to_walkable()` back to `u["pos"]`. A second pass corrects residual overlaps and clamps those corrections as well. Pathfinding chooses a route around static blockers. Steering handles the units sharing that route this tick. [Movement and steering functions](../scripts/engine/SimEngine.gd)

## How the new position becomes a visible Pioneer

The graphical game enters through `RTSMain._process(delta)`, a frame callback separate from the simulation’s `_process()`. It calls `RTSWorld3D.sync_3d_entities()`. For a visible Pioneer, that function looks up the render node by the same unit tag, reads `u["pos"]` and `u["facing"]`, and maps the position to `Vector3(map_x, terrain_elevation + bob, map_y)`. It sets the node’s yaw to `-facing`. The walking bob is calculated from frame animation time and the change since the last rendered position. `_sync_human_batches()` collects transforms by unit type and owner, then sends them to Godot with `MultiMesh.set_instance_transform()`. In co-op the guest uses the same view path after applying and blending snapshots. [Frame callback](../scripts/RTSMain.gd), [unit view and mesh batching](../scripts/RTSWorld3D.gd), [snapshot interpolation](../scripts/RTSCoopSession.gd)

<details>
<summary>Editable Mermaid call sequence</summary>

```mermaid
sequenceDiagram
    participant I as RTSMain input
    participant S as SimEngine
    participant A as AStarGrid2D
    participant V as RTSWorld3D view
    I->>I: _unhandled_input() → _issue_smart_right_click() → _issue_order()
    I->>S: issue_command() stores move order and destination
    Note over S: Next fixed step from _process() → step_ticks(1) → _step_single_tick()
    S->>S: _update_unit_orders() → _follow_order_path()
    opt Route cache is empty or goal changed
        S->>S: compute_smooth_path() → _compute_smooth_path() → _has_clear_line_of_walk()
        opt Direct route is blocked
            S->>A: get_point_path(start cell, end cell)
            A-->>S: Grid points for waypoint smoothing
        end
    end
    S->>S: _move_toward_point() writes desired velocity and facing
    S->>S: After order loop, _apply_steering_and_push_resolution() writes position
    Note over V: RTSMain._process() calls sync_3d_entities() on a rendered frame
    V->>S: Read position, facing, and get_elevation_at()
    V->>V: _sync_human_batches() → MultiMesh.set_instance_transform()
```

</details>

## Lab — Read the same unit across several ticks

The fixture below places a Pioneer at `(12, 16)` with a rectangle between it and the target at `(40, 16)`. Save it as `tick-trace.jsonld` and launch with `godot --path games/robos-rts -- --scenario=/absolute/path/tick-trace.jsonld`. Select the Pioneer and right-click beyond the obstacle. The click path is useful for observing projection and rendering, since the mouse may land on a slightly different map coordinate.

```json
{
  "seed": 42,
  "map": {
    "width": 64,
    "height": 40,
    "obstacles": [{"x": 22, "y": 10, "w": 6, "h": 15}]
  },
  "units": [{"type": "pioneer", "owner": 1, "x": 12, "y": 16}]
}
```

To reproduce the numbers, wait for the first `process_frame` in a headless test script, load the fixture with `SimEngine.load_scenario_dict()`, and take the tag of the first entry in `SimEngine.units.values()`. Call `SimEngine.issue_command([pioneer_tag], "move", Vector2(40, 16))` and advance with `SimEngine.step_ticks(1)`. The project’s navigation test shows how to set up a headless script and access the autoload. [Headless navigation test](../tests/test_frontier_navigation.gd)

| Sample from Godot 4.8 | Pioneer position, rounded | What to inspect |
| --- | --- | --- |
| After `issue_command()`, before tick 1 | `(12.000, 16.000)` | `orders[0]` holds the goal and `path` is empty. |
| After tick 1 | `(12.086, 15.933)` | The route is `[(21, 9), (29, 9), (40, 16)]`. With no nearby units, the first step is about `0.1094` units at the Pioneer’s base speed of `7`. |
| First view sync after tick 1 | `(12.086, 0.061, 15.933)` in 3D | The map coordinates become 3D X and Z. The small Y value is walking bob on this flat map. |
| After tick 128 | `(22.666, 9.298)` | The first waypoint has been removed and the next remains in `path[0]`. |
| After tick 291 | `(38.776, 15.292)` | The goal is within the 1.5-unit arrival radius. `orders` and `path` are empty and `home_pos` records where it settled. |

Add an idle allied Pioneer at `(20, 11)` and replay. The initial route is the same, but by tick 67 the mover’s velocity differs from the solo run. By tick 128 the ally has been nudged to approximately `(20.235, 11.250)`. Move that ally to `(20, 9)` for a debugging exercise. In this fixture, the mover reached `x ≈ 21.355` and stayed against the corner through tick 700 with a live order, a waypoint across the corner, and positive X velocity. Compare the proposed position with the return value of `_clamp_to_walkable()` to see why a unit can have a route and velocity while its position barely changes.

For more branches of `_update_unit_orders()`, follow [Inside a Pioneer harvest](09-inside-a-pioneer-harvest.md) from a crystal field to the resource counter, or [Inside a Rifleman attack](10-inside-a-rifleman-attack.md) from a targeted order to damage and the on-screen tracer.
