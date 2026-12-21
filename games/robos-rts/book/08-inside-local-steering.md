# Inside local steering — Two Pioneers at a choke

*A source walkthrough for [Chapter 8 — How pathfinding is implemented](08-pathfinding.md)*

At tick 81, the westbound Pioneer reverses its local heading and moves toward a turnout on the east side of the choke. Its move order still points west. At tick 146 the yield ends and clears its cached path, then at tick 147 the Pioneer plans a fresh route to the same destination. A second run parks one Pioneer at the entrance so the nudge and wall-stall branches are visible.

![Measured time series. The head-on panel plots both Pioneers’ map X positions and shades the yield from ticks 81 to 146. The idle-ally panels plot the mover’s distance per tick and the idle ally’s displacement, including the nudge on tick 41 and replan on tick 58.](images/pioneer-steering-time-series.svg)

*Each plotted sample comes from the simulation’s unit positions after one fixed tick. The head-on chart projects positions onto the choke’s east–west axis. The idle-ally chart uses actual distance traveled per tick, which can be much smaller than the velocity requests.*

![Godot battlefield render at tick 114. The eastbound Pioneer approaches the exit from the left. The westbound Pioneer is moving aside at the right-hand mouth. Both display green selection rings.](images/pioneer-choke-tick-114.png)

*Tick 114 of the head-on run, captured from the game’s `RTSWorld3D` viewport. The eastbound Pioneer is on the left. The westbound Pioneer has moved to the upper side of the right-hand mouth. The capture uses a raised camera to keep both units and the choke visible.*

## From AStarGrid2D to movement for this tick

The flat 96 × 64 map has an 8-unit-long corridor from `x = 38` to `x = 46`, centered on `y = 24`. Both Pioneers have radius `0.85`, base speed `7`, and `push_priority = 1`. Each receives its own move order. The measured runs use the GDScript movement backend. [Pioneer definition](../scripts/engine/RTSData.gd#L496), [AStarGrid2D walkthrough](08-inside-astargrid2d.md)

1. **Read the routes.** `_step_single_tick()` visits the sorted tags in `_step_unit_order()`. The move branch follows `_update_unit_orders()` → `_step_move_order()` → `_prepare_order_path()` → `_prepare_path()`. On an empty path, `compute_smooth_path()` → `_compute_smooth_path()` → `_trace_navigation_grid()` queries `AStarGrid2D.get_point_path()` when the direct line is blocked. The coarse default grid misses this lane. The route reaches the goal on the 1-unit, integer-centered clearance grid.
2. **Request a velocity.** `_step_move_order()` calls `_follow_path()`. It follows the first waypoint and can drop it once the unit is close and the next segment is clear. `_move_toward_point()` writes a desired `vel` toward the active waypoint. Both units request their headings before local steering runs.
3. **Look up nearby bodies.** `_apply_steering_and_push_resolution()` builds separate ground and air collision bins using 4-unit cells. `_nearby_collision_bodies()` collects contact candidates from the appropriate layer. The choke-yield routine also uses `query_units_in_radius()` to find nearby allies and occupied turnouts.
4. **Yield, avoid, or nudge.** If a same-owner ground unit is in front and both lateral checks show a narrow lane, `_start_choke_yield()` can assign a temporary turnout. With two opposing move orders, the positive direction on the dominant axis has priority. For ordinary avoidance, the separation force starts inside `1.55 × (radius_a + radius_b)`, or **2.635 units** for these two Pioneers. A close ally can receive a direct nudge inside `1.25 × (radius_a + radius_b)`, or **2.125 units**, when its orders are empty, its attack state is idle, it can move, and the mover’s `push_priority` is at least as high.
5. **Apply movement and correct contacts.** The engine adds the separation force to the desired velocity and caps the result to the unit’s effective speed. `_move_on_terrain()` applies the displacement. Near walls it can call `_clamp_to_walkable()` and `_slide_along_static()`. A second pass in `_apply_steering_and_push_resolution()` separates overlapping bodies. For ordinary ground Pioneers the contact threshold is `0.92 × (radius_a + radius_b)`, or **1.564 units**. If both bodies can move, each gets half the correction, checked against terrain.

[Tick and unit dispatch](../scripts/engine/SimEngine.gd#L2754), [move and waypoint following](../scripts/engine/SimEngine.gd#L6404), [local steering](../scripts/engine/SimEngine.gd#L6753), [terrain movement](../scripts/engine/SimEngine.gd#L7052)

## Run A — Both Pioneers have opposing move orders

The eastbound Pioneer starts at `(34, 20)` for `(58, 29)`. The westbound Pioneer starts at `(51, 29)` for `(28, 20)`. Both orders are active when they meet.

| Tick | What the engine did |
| ---: | --- |
| 1 | The eastbound path is `[(38, 24), (47, 24), (58, 29)]`. The westbound path is `[(47, 24), (37, 24), (28, 20)]`. |
| 81 | `_start_choke_yield()` gives the westbound Pioneer a `choke_yield` dictionary. `_find_choke_berth()` and `_choke_turnout()` find a turn near `(46.764, 24.749)` and a waiting point near `(46.956, 22.256)`. The westbound unit’s regular order remains queued. `_follow_choke_yield()` takes over its heading in the same steering pass. |
| 103 | The westbound unit is turning aside. At a measured separation of about **2.601**, ordinary avoidance adjusts its requested velocity from about `(1.692, -6.792)` to `(1.765, -6.774)`. |
| 146 | The eastbound unit passes the turnout. On the westbound unit’s release check, `_follow_choke_yield()` erases `choke_yield` and clears the cached path. Its move order is still present. |
| 147 | `_prepare_path()` fills a route back through `(47, 24)` and `(37, 24)` toward the original westbound goal. |
| 232 and 319 | The eastbound Pioneer finishes first. The westbound Pioneer finishes at tick 319. |

This encounter uses the turnout reservation and soft separation. The westbound Pioneer keeps its move order throughout the yield, making it ineligible for the idle-ally nudge. Both runs stayed outside the final overlap-correction threshold. [Yield assignment and turnout search](../scripts/engine/SimEngine.gd#L6599), [yield movement and release](../scripts/engine/SimEngine.gd#L6711)

## Run B — An idle ally at a narrower entrance

Narrow the corridor to 2.8 units. The eastbound unit keeps the same start and goal. Put the second Pioneer at `(37, 25.5)` with an empty order queue.

| Tick | What the engine did |
| ---: | --- |
| 36 | The moving Pioneer comes within **2.537** units of the idle ally. Its requested velocity is approximately `(4.200, 5.600)`. After separation, the recorded velocity is `(4.139, 5.387)`. |
| 41 | The centers are **2.084** units apart. Both Pioneers have push priority 1, so the moving Pioneer can nudge its idle ally through `_move_on_terrain()`. The ally shifts from `(37.000, 25.500)` to about `(37.001, 25.598)` and gets `pushed_timer = 0.35`. |
| 57 | Avoidance has displaced the mover off the approach line. The terrain sweep lets it advance only **0.0051** map units on this tick, below the **0.021875** low-progress threshold. Its body is on walkable ground, but the line from its current position to `path.front()` crosses the wall. The steering pass clears `path` and keeps the move order. |
| 58 | `_prepare_path()` replans from the mover’s current position. The route first heads for `(37, 24)`, then continues through `(47, 24)` to `(58, 29)`. |
| 247 | The mover finishes its original order. |

The local stall check is staggered by unit tag with `tick % 16 == tag % 16`. It also requires a moving ground unit, a live path, and no active yield. For this Pioneer, tag `1001` and tick `57` both have remainder 9. The measured low-progress threshold is `base_speed × dt × 0.2`. Emptying the path makes the next order tick request a fresh route from the current position. [Avoidance, direct push, and stall check](../scripts/engine/SimEngine.gd#L6842)

<details>
<summary>Editable Mermaid call sequence</summary>

```mermaid
sequenceDiagram
    participant O as Unit order pass
    participant A as Godot AStarGrid2D
    participant S as Local steering pass
    O->>O: _step_move_order() → _prepare_order_path() → _prepare_path()
    O->>O: compute_smooth_path() → _compute_smooth_path() → _trace_navigation_grid()
    O->>A: get_point_path(start, end, true)
    A-->>O: Grid points to smooth into unit.path
    O->>O: _follow_path() → _move_toward_point() writes desired velocity
    S->>S: _apply_steering_and_push_resolution() → _nearby_collision_bodies()
    alt Two opposing move orders, valid turnout
        S->>S: _start_choke_yield() → _find_choke_berth() → _choke_turnout()
        S->>S: _follow_choke_yield() → _move_toward_point()
        S->>S: After passage, erase yield and clear path
    else Idle blocker near the mover
        S->>S: Compute separation and nudge eligible ally through _move_on_terrain()
        S->>S: _move_on_terrain() → _clamp_to_walkable() → _slide_along_static() if blocked
        S->>S: On low progress and blocked next segment, clear path
    end
    S-->>O: Next tick keeps the same move order and prepares a new path
```

</details>

## Reproduce the time series

Save this as `games/robos-rts/steering-trace.gd`. Run `godot --headless --path games/robos-rts --script res://steering-trace.gd` from the repository root. Append `-- --idle-ally` for the second run. Each post-tick row records the two positions, each cached path, the westbound unit’s yield state, and the second unit’s push timer. The movement chart takes the distance between successive positions. [Choke traffic regression](../tests/test_choke_traffic.gd), [route clearance regression](../tests/test_route_clearance.gd)

```gdscript
extends SceneTree

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	await process_frame
	var sim := root.get_node("SimEngine")
	root.get_node("RTSCommanderAI").configure_from_scenario([])
	var idle := "--idle-ally" in OS.get_cmdline_user_args()
	var half_width := 1.4 if idle else 1.7
	sim.reset_state(42, 96, 64)
	sim.paused = true
	sim.terrain_obstacles.append(Rect2(38, 0, 8, 24.0 - half_width))
	sim.terrain_obstacles.append(Rect2(38, 24.0 + half_width, 8, 40.0 - half_width))
	var east: Dictionary = sim.spawn_unit("pioneer", 1, Vector2(34, 20))
	var west: Dictionary = sim.spawn_unit("pioneer", 1, Vector2(37, 25.5) if idle else Vector2(51, 29))
	sim.issue_command([east.tag], "move", Vector2(58, 29))
	if not idle:
		sim.issue_command([west.tag], "move", Vector2(28, 20))
	while sim.tick < 330:
		sim.step_ticks(1)
		print([sim.tick, east.pos, west.pos, east.path, west.path,
			west.has("choke_yield"), west.pushed_timer])
	quit(int(not east.orders.is_empty() or not west.orders.is_empty()))
```
