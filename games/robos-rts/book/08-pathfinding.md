# How Starfall pathfinding works

Right-click the far side of a building and a unit goes around it. Close the only crossing while a squad is on its way and the lead unit waits. Open the crossing again and the squad can pick up where it left off. Pathfinding connects the player’s destination to places the unit can actually stand. Steering handles each step of the trip, including clearance from walls and nearby units.

## Watch a Pioneer go around a building

![Three gameplay frames following one Pioneer. The first shows a selected Pioneer and a Move destination beyond the Silo. The second shows the Pioneer passing alongside the Silo. The third shows it on the far side after finishing the order.](images/pathfinding-silo-detour.png)

The green order line points to the requested destination. Watch the Pioneer’s selection ring in the middle frame to see the detour it actually takes. One click produces the whole trip. The test checks that the Pioneer clears the side of the Silo, then finishes the same move on the far side.

## Watch a Rifleman wait for a gate

![Three gameplay frames from the rendered gate test. A Rifleman approaches a lowered Silo, stops beside the raised Silo with an orange waiting marker, and crosses the reopened passage. Both move orders remain queued in all three frames.](images/pathfinding-silo-gate.png)

The Rifleman has two moves queued. The commander raises the Silo while the Rifleman is approaching. With the gap closed, the orange marker shows the last reachable point and the selected unit panel reads **Waiting for route**. When the Silo lowers, the Rifleman crosses and goes on to finish the second move. The test checks the orange marker, the order queue while the passage is blocked, and the final arrival after reopening.

## Run the two demonstrations

Both scenarios use the rendered Godot game and the same mouse and keyboard input handlers as a player. The fixture clock is paused and advanced by the test so every screenshot has a repeatable simulation tick. The fixture parks the virtual cursor inside the view before framing the shot. That keeps desktop edge scrolling from shifting the camera between projecting a map point and injecting its click. In a failing run, the projected click at (50, 16) became a move to about (50, 17.1). The Pioneer was within that order’s arrival radius at the checkpoint and missed the test’s distance check against (50, 16). With the cursor parked, the order targets (50, 16) and the original clearance and arrival checks pass. The detour check accepts either side of the Silo as long as the Pioneer clears it and reaches the destination.

From [`games/robos-rts`](..), use the [rendered test setup](19-end-to-end-tests-with-small-maps.md#run-the-feature) to activate the Python environment and set `RTS_MODE` to `human` in your shell.

```sh
godot --headless --editor --import --path .
python -m behave tests/e2e/features/ui/55_pathfinding_chapter.feature
```

The runner starts its own game instance and chooses a control port.

Find the original PNGs and JSON checkpoints in `tests/e2e/reports/pathfinding-chapter/`. Each JSON file records the tick, visible selected-unit route feedback, unit positions, and queued orders. The figures above use the six rendered checkpoints from that feature.

| Demonstration | Checkpoints | What to look for |
| --- | --- | --- |
| Pioneer detour | `detour-order`, `detour-corner`, `detour-arrival` | A single order goes from queued to finished. The Pioneer is alongside the Silo at tick 165 and has arrived by tick 415. |
| Rifleman at the gate | `gate-approach`, `gate-waiting`, `gate-crossing` | Two orders are still queued at ticks 75, 495, and 653. The waiting marker appears only while the crossing is closed. |

[Rendered scenarios](../tests/e2e/features/ui/55_pathfinding_chapter.feature), [screenshot and JSON capture step](../tests/e2e/steps/pathfinding_chapter_steps.py)

The implementation below follows the data behind those pictures. Start with the original click, then compare the waypoints, the unit’s actual position, and the order queue when the map changes. [Engine](../scripts/engine/SimEngine.gd), [runtime entity diagrams](03-runtime-entities.md#navigation-entities)

## 1. Where the routes live

The simulation runs at 64 Hz. Its ground plane is a `Vector2` map even when the battlefield is rendered in 3D. `RTSWorld3D.screen_to_world()` projects a camera ray onto terrain and returns a map point. `RTSMain._issue_smart_right_click()` interprets an empty-ground click as Move, and `_issue_player_command()` submits it to the simulation or co-op authority. The engine stores the command immediately. A unit starts following it during the order pass of a simulation tick. [Projection](../scripts/RTSWorld3D.gd), [player input](../scripts/RTSMain.gd#L1427), [fixed tick](../scripts/engine/SimEngine.gd#L2784)

| Data | What it represents | Where to look |
| --- | --- | --- |
| `orders[0].target_pos` | The player’s requested point for the active Move order. An interaction can also carry a `target_tag`. | `_issue_command_inner()` and `_step_move_order()` |
| `nav_goal` and `path` | The destination used to cache the current query and the remaining map-space waypoints. The first waypoint is where the unit is trying to move now. | `_prepare_path()` and `_follow_path()` |
| `arrival_pos` | A unit’s assigned destination slot for a group move, when the shared formation can reserve one. | `_apply_group_arrival()` and `_reserve_group_arrival()` |
| `pos`, `prev_pos`, and `vel` | The current and prior physical positions and the velocity written by the movement pass. Local avoidance and terrain can change how far the unit actually travels. | `_step_unit_order()` and `_apply_steering_and_push_resolution()` |
| `nav_dirty` and `_navigation_revision` | A pending change to navigable geometry and a version number for rebuilt navigation. Orders and shared march routes use the revision to revisit earlier results. | `_step_single_tick()`, `_rebuild_astar_grid()`, and `_update_path_reach()` |

When someone reports “the click moved,” compare `target_pos`, `path.back()`, and `arrival_pos` before looking at the camera. They record the original click, the current route’s endpoint, and the assigned group slot. A route can end short, an arrival slot can be offset, and a unit can finish within its arrival radius. For a single ordinary Move, that radius is 1.5 map units.

## 2. Turn map geometry into searchable cells

`load_scenario_dict()` and `_load_skirmish()` initialize the map alongside the initial unit and resource records. Scenarios can supply rectangles and polygons for terrain features or use `RTSTerrainGrid` for sampled terrain. That helper builds indexes such as `blocked_rows` for rasterization and supplies geometry for continuous segment checks. Ramps and elevation changes matter because a line that looks short in plan view can cross a cliff lip. [Scenario loader](../scripts/engine/SimEngine.gd#L889), [terrain grid](../scripts/engine/RTSTerrainGrid.gd)

`_rebuild_astar_grid()` rebuilds ledges, gathers present deposits and grounded non-walkable structures, spreads their footprints into spatial bins, and invalidates cached mobile paths and alternate grids. `_fill_navigation_grid()` then sets the `AStarGrid2D` region, cell size, and offset, calls `update()`, and marks solid cells. Godot initializes point data during `update()`, so marking obstacles belongs after it. [Grid rebuild](../scripts/engine/SimEngine.gd#L2956), [Godot AStarGrid2D reference](https://docs.godotengine.org/en/4.8/classes/class_astargrid2d.html#class-astargrid2d-method-update)

- The ordinary ground grid has **2-unit cells** and an offset of half a cell. Starfall uses the octile heuristic for diagonal movement and only permits a diagonal when the adjacent cells allow it.
- `_mark_footprint()` marks cell centers within the footprint radius plus the mover’s clearance and a small lattice margin. A Pioneer with radius 0.85 can fit through an opening that a larger unit cannot. The game keeps `_footprint_bins` for the separate, continuous checks that enforce clearance between cell centers.
- `_navigation_grid()` reuses the default infantry grid or caches variants by radius, cliff policy, cell size, and lattice offset. If a coarse route stops short, an eligible map can use **1-unit cells**, trying integer-centered points before half-cell offsets. A continuous opening may fit the unit yet fall between rows of the coarse grid.
- Topology changes include new buildings, destroyed blockers, and a raised or lowered Silo. A typical change sets `nav_dirty` for a rebuild on the next tick. Silo transitions can trigger a rebuild in `_update_structures()` before orders are processed that same tick. A new foundation also indexes its footprint immediately so later movement in that tick can check it. [Grid variants](../scripts/engine/SimEngine.gd#L3073), [Silo transitions](../scripts/engine/SimEngine.gd#L1839), [foundation creation](../scripts/engine/SimEngine.gd#L5102)

## 3. Resolve a request into waypoints

For an ordinary Move the call chain is `_step_unit_order()` → `_update_unit_orders()` → `_step_regular_orders()` → `_step_move_order()` → `_prepare_order_path()` → `_prepare_path()`. An empty path or a sufficiently changed destination requests a new route. For a single grounded unit, the query continues through `compute_smooth_path()` to `_compute_smooth_path()`. [Order dispatch](../scripts/engine/SimEngine.gd#L2890), [Move branch](../scripts/engine/SimEngine.gd#L4472), [path preparation](../scripts/engine/SimEngine.gd#L6187), [route query](../scripts/engine/SimEngine.gd#L3125)

| Step | Function | Decision |
| --- | --- | --- |
| Project | `_project_destination()` | Clamp the request to the map. If the goal lies inside a static blocker, search toward the unit for a clear point near the boundary. |
| Check interaction reach | `_interaction_destination()` | If an order needs to work, gather, or engage within a specified distance, look for viable positions around the target’s perimeter. Nearby candidates can be ranked by the length of the walkable route. |
| Try the direct segment | `_has_clear_line_of_walk()` | Test the move with the unit’s current radius and cliff policy. When it passes, the path can be just the destination. |
| Search the lattice | `_navigation_grid()` → `_trace_navigation_grid()` | Snap the endpoints with `_find_nearest_walkable_cell()`. Call `get_point_path(start, end, true)`. A partial result can lead toward the goal as far as the connected cells permit. Try the finer grids when a coarse path ends early and the terrain warrants them. |
| Smooth and store | `_trace_navigation_grid()` → `_prepare_path()` | Append the exact goal if the final grid point can reach it. Probe ahead along the point list and use continuous line checks to choose longer segments. Store the accepted waypoints and `nav_goal` on the unit. |

The grid search considers cell IDs and returns their world positions. The exact click may sit between those points. Smoothing has to check the continuous segment each time it skips a group of cells. In the Provision Silo lab, the default grid returns 20 points and the unit stores two waypoints. In the two-Pioneer choke lab, a 1-unit grid finds the centerline the coarse grid misses. [Godot partial paths](https://docs.godotengine.org/en/4.8/classes/class_astargrid2d.html#class-astargrid2d-method-get-point-path), [Silo detour lab](08-inside-astargrid2d.md), [local steering lab](08-inside-local-steering.md)

```mermaid
flowchart TD
    request["Move order stores target_pos"] --> prepare["_prepare_order_path() → _prepare_path()"]
    prepare --> usable{"Cached path fits this goal?"}
    usable -->|Yes| follow["_follow_path() → _move_toward_point()"]
    usable -->|No| goal["_project_destination()"]
    goal --> direct{"_has_clear_line_of_walk()"}
    direct -->|Clear| path["Store the destination as a waypoint"]
    direct -->|Blocked| trace["_navigation_grid() → _trace_navigation_grid()"]
    trace --> astar["AStarGrid2D.get_point_path()"]
    astar --> complete{"Does the coarse path reach the goal?"}
    complete -->|Yes| smooth["Keep segments that clear the footprint"]
    complete -->|No| fine["Try eligible 1-unit grids<br/>Keep the coarse partial route if neither reaches"]
    fine --> smooth
    path --> follow
    smooth --> follow
    follow --> steer["_apply_steering_and_push_resolution()"]
    geometry["Gate, building, deposit, or terrain changes"] --> rebuild["_rebuild_astar_grid() clears old mobile paths"]
    rebuild --> prepare
    steer -->|Blocked next segment and insufficient progress| prepare
```

## 4. Follow a route through other units

`_follow_path()` aims at the first waypoint. It can advance to the next waypoint once the unit is close enough to the bend and the next line is clear. `_move_toward_point()` sets the desired heading and velocity. Afterwards, `_apply_steering_and_push_resolution()` uses nearby units from ground and air collision bins to apply avoidance, yield or nudge eligible allies, resolve overlaps, and integrate movement through `_move_on_terrain()`. Near static geometry, that step can clamp or slide the motion against the wall. [Waypoint following](../scripts/engine/SimEngine.gd#L6434), [steering](../scripts/engine/SimEngine.gd#L6783), [terrain movement](../scripts/engine/SimEngine.gd#L7082)

A Pioneer can have a valid A* route, positive velocity, and very little measured movement. In the idle-ally lab, its heading runs against a wall after avoidance changes the approach to the corner. The sampled low-progress check notices that the line to its next waypoint is blocked and clears the path. On the next tick `_prepare_path()` queries from the Pioneer’s current position. A head-on yield also clears a stale path when it releases the yielding unit, which then resumes its original order. [Measured steering time series and gameplay frame](08-inside-local-steering.md)

### Group moves have two distinct layout decisions

1. **Where each unit stops.** A group Move creates one `MoveFormation` with candidate rings and reservations. `_find_group_arrival()` tries mutually separated slots around the reachable anchor, checking the ground segment from the anchor to the slot. `_reserve_group_arrival()` records the slot; `_apply_group_arrival()` uses it to replace or append the final waypoint. Different endpoints are expected even when the selected units share the same click.
2. **How a large column gets there.** At least 24 eligible ground movers at least 40 units from the target can receive marching lane offsets. `_shared_march_path()` can reuse a route tail within that formation if a new unit has a clear line to join it. The cache key uses a 16-unit origin bucket, radius, and cliff policy. A changed navigation revision invalidates those tails. `_spread_march_route()` only shifts a bend if both of the new adjacent segments are walkable. Some march work is staggered across ticks to limit spikes on a large group click.

[Formation allocation](../scripts/engine/SimEngine.gd#L8378), [shared route cache](../scripts/engine/SimEngine.gd#L6285), [arrival slots](../scripts/engine/SimEngine.gd#L6359), [group-arrival regression](../tests/test_group_arrival.gd)

### Ground movement, air routes, and interaction goals

| Situation | How to follow it |
| --- | --- |
| **Harvest or return cargo** | In `_follow_order_path()`, inspect the requested interaction reach and `prefer_crystal_gap`. `_interaction_destination()` can seek a point near the deposit or drop-off, and `_prefer_crystal_gap()` can choose a checked crossing between crystal patches. Mineral walking changes which moving bodies participate in the contact pass. |
| **Build or resume construction** | The build handler approaches the site, checks legality again, and clears the footprint. Friendly units asked to yield from a building site use `_step_build_site_yield()`; choke yielding is a separate behavior. |
| **Attack-move** | The unit can pursue a visible enemy off the original route. The combat branch probes the path to attack range and can reject a speculative pursuit that cannot reach or requires a long detour. The existing attack-move remains available after contact. |
| **Rally and production exit** | `_rally_spawn_position()` searches for room to place the newly produced unit and can check that its exit leads to the rally direction. After it spawns, its rally movement follows the ordinary order path. |
| **Flying or cliff walking** | A flying unit’s Move uses a map-clamped direct destination. Ground units with cliff walking can ask for a different grid policy through `ignore_cliffs`. Water and solid footprints still go through the rules that apply to that unit. |
| **AI route choice** | The built-in AI uses `compute_smooth_path()` as a reachability and distance probe before some scouting, pursuit, and attack choices. Once it submits a move, the engine runs the same order and steering code used for player moves. |

[Harvest](09-inside-a-pioneer-harvest.md), [construction](09-inside-provision-silo-construction.md), [production](09-inside-rifleman-production.md), [navigation and combat](../scripts/engine/SimEngine.gd), [AI route decisions](../scripts/engine/RTSSkirmishAI.gd)

## 5. Keep orders alive when the map changes

A route can end short because the request projected onto a reachable edge, because only a partial path exists, or because a previously open route closed. `_update_path_reach()` checks the endpoint against the projected destination and records `waiting_for_route` for an order that had a valid route and then lost it. `_can_finish_path_order()` keeps that ground order from being consumed while the unit waits. It may still walk toward the last reachable waypoint. The revision after reopening makes it reconsider the **original** destination. In a rendered game, `order_path_resolved` feeds `RTSMain._on_order_path_resolved()`, which tracks feedback for shortened or waiting routes. [Reachability state](../scripts/engine/SimEngine.gd#L6239), [view feedback](../scripts/RTSMain.gd#L1345)

### Lab — Close and reopen a Silo gate with a queued move

The rendered scenario at the start of the chapter drives the mouse, command hotkey, and visible waiting marker. The headless `_test_gate()` fixture uses the same wall, Silo, and orders, which lets you inspect the path itself with a breakpoint. The Rifleman starts at `(25, 24)`, moves to `(76, 24)`, and has a queued Move to `(85, 36)`. The Silo at `(50, 24)` starts retracted.

```sh
godot --headless --path games/robos-rts --script res://tests/test_route_changes.gd
```

| Tick in the Godot 4.8 capture | Gate | Current path endpoint | Orders | What to inspect |
| ---: | --- | --- | ---: | --- |
| 75 | Retracted | `(76, 24)` | 2 | Issue `extend_silo` after this tick. |
| 139 | Raised | `(47, 25)` | 2 | The completed transition rebuilds navigation. `waiting_for_route` becomes true before the Rifleman reaches the blocked gap. |
| 495 | Raised | `(47, 25)` | 2 | The Rifleman is waiting at about `(45.528, 24.773)`. Issue `retract_silo` after this tick. |
| 543 | Retracted | `(76, 24)` | 2 | The rebuild clears `waiting_for_route` and movement resumes. |
| 653 | Retracted | `(76, 24)` | 2 | The Rifleman is now on the far bank. It still has the current leg and the queued follow-up. |
| 1153 | Retracted | Empty path | 0 | Both orders have completed. The Rifleman is within its arrival radius of `(85, 36)`. |

Set breakpoints in `_rebuild_astar_grid()` and `_update_path_reach()`. Compare `target_pos`, `path.back()`, and `waiting_for_route` at ticks 139 and 543. Then trace `_test_destroyed_barrier()` in the same suite. Its alternate crossing makes the first route detour. Destroying the barrier opens a shorter route and the Rifleman switches to it with both orders still queued. [Gate, foundation, barrier, and shared-march tests](../tests/test_route_changes.gd)

### Case study — An AI recovery order that arrived after the crossing

The [AI route-recovery regression](../tests/test_ai_route_recovery.gd) runs the normal paid Gnarl Brood opening from both banks. In the east-bank run, seed 42 gives the AI the east start. A rock closes the northern bridge, a stranded Pioneer is visible on the island, and the southern bridge remains open. The test counts a troop only if it receives an attack-move with `stay_on_route`, reaches the southern bridge with that recovery recorded, and then gets within 18 units of the opposing start. It also checks that mining continues and the northern rock remains undamaged.

![Before and after time series. The lead Skitterling follows almost the same map-X trajectory in both runs. With the fix it receives a recovery order at the 139-second sample on the bridge. Before the fix it first receives recovery at the 143-second sample, after crossing. The lower panel counts troops sampled on the southern bridge after receiving recovery orders.](images/ai-east-bank-recovery-time-series.svg)

The route itself was available before the fix. The lead Skitterling’s original attack-move was already going south around the rock. The failed handoff was between the movement tick and the AI’s slower decision loop.

1. During an attack-move, `_step_regular_orders()` calls `_try_order_pursuit()` for a target outside weapon range. If the pursuit route falls short, the simulation restores the unit’s prior `path` and `nav_goal` and sets `skirmish_route.blocked_pursuit`. In the baseline probe the lead Skitterling set that flag at tick 8832 while still east of the river.
2. The old attack-move branch erased `blocked_pursuit` every unit tick before checking for a target. The cached failed pursuit did not necessarily retry on the next tick. The flag had already disappeared by the hard AI’s next attack decision at tick 8840. The Skitterling was still making progress on its ordinary route, so a low-movement check did not request recovery either.
3. With the fix, the recovery request persists across unit ticks. `RTSSkirmishAI._attack()` can read it through `_route_has_stalled()`, compute a reachable destination in `_recovery_destination()`, and submit an attack-move with `stay_on_route = true`. If the camera needs time to pan, the current route record still holds the request. A successful order replaces that record. During the recovery move, automatic engagements are restricted to targets already in range.

[Baseline simulation](https://github.com/nddipiazza/robos/blob/7fd02a9adc9d91d64ca54c0e9b9f35888d8f969c/games/robos-rts/scripts/engine/SimEngine.gd#L4539), [current pursuit handler](../scripts/engine/SimEngine.gd#L6151), [skirmish recovery policy](../scripts/engine/RTSSkirmishAI.gd#L1775), [fix commit](https://github.com/nddipiazza/robos/commit/71353a386fe35b399e7f8ad534153479264e88fd)

| Sample | Before | After |
| --- | --- | --- |
| 139 s | Lead Skitterling at `(67.117, 68.520)` on the southern bridge, still on its original attack-move. | Lead Skitterling at `(66.926, 68.621)` on the same bridge with a recovery order. |
| 143 s | The first recovery order is observed at `(33.446, 55.266)`, already on the west bank. The test has no qualifying crossing. | The lead Skitterling at `(33.624, 54.649)` reaches the opposing start’s 18-unit radius after a qualifying crossing. The opening passes with 2,470 crystal collected, up from 2,405 at the first recovery sample. |
| 240 s | No troop was sampled on the bridge after receiving a recovery order. Ordinary attack-move troops did cross. | Nine troops were sampled on the bridge after receiving recovery orders. The northern rock stayed intact. |

![Two frames captured in the game viewport using the same camera. Before the fix the first Skitterling with a recovery order is already on the west bank at 143 seconds. After the fix the selected Skitterling has its recovery order while still on the southern bridge at 139 seconds.](images/ai-east-bank-recovery-gameplay.png)

*The green ring identifies the first Skitterling with a recovery order. The northern bridge remains blocked in both captures. The two frames compare the first observed recovery order in each run, so their game times differ.*

Run `godot --headless --path games/robos-rts --script res://tests/test_ai_route_recovery.gd` to verify both banks. The figure uses the original east-bank setup and takes a snapshot after each `step_ticks(64)`. For the upper panel, record `pos.x` and `orders[0].get("stay_on_route", false)` for Skitterling tag 1055. For the lower panel, count each recovered tag once when its position falls in the test’s southern bridge band, `52 < x < 68` and `y >= 68`. The capture runs continue beyond the regression’s early exit at the first qualifying arrival.

## 6. Diagnose a route before tuning it

| Symptom | Inspect first | Focused regression |
| --- | --- | --- |
| A path crosses a water strip or cliff | Sampled terrain and ledge geometry, the unit’s cliff policy, and the continuous line check | [Frontier navigation](../tests/test_frontier_navigation.gd) |
| A narrow opening only works for some units | Footprint radius, solid points on the coarse grid, and the 1-unit variant selected for that clearance | [Route clearance](../tests/test_route_clearance.gd) |
| A unit has a waypoint and velocity but stops at a corner | Actual displacement from `prev_pos`, collision neighbors, and the segment from the current position to `path.front()` | [Choke traffic](../tests/test_choke_traffic.gd) |
| A second queued command runs too soon | `waiting_for_route`, the current revision, and `_can_finish_path_order()` | [Route changes](../tests/test_route_changes.gd) |
| The army clumps around the click | Assigned arrival slots, formation reservations, and the path’s reachable anchor | [Group arrival](../tests/test_group_arrival.gd) |
| A completed unit cannot get out of its producer | Legal spawn positions, path out toward rally, and the production exit retry | [Production exits](../tests/test_production_exits.gd) |

For performance, inspect navigation, orders, and steering separately. `compute_smooth_path()` adds path query time to `profile_usec.navigation`, and the game control service exposes the counters through `/performance`. Path calls made inside the order pass also count toward order time. Use the same map, unit mix, and command sequence when comparing changes. A coarser lattice can reduce search work while missing a narrow route. Faster queries can still leave local steering as the frame bottleneck. [Simulation profiling](../scripts/engine/SimEngine.gd), [performance endpoint](../scripts/GameControlServer.gd)

**Exercise.** Author a crossing with two wall segments and test it with a Pioneer and a larger ground unit, each on its own Move order. Record the requested target, actual endpoint, grid variant, and whether it crossed. Adjust the opening by half a map unit and rerun. The [route-clearance tests](../tests/test_route_clearance.gd) show how to assert that a physically narrow opening is available to a small unit and unavailable to a wider one. Use the [AStarGrid2D lab](08-inside-astargrid2d.md) to print grid points and the [steering lab](08-inside-local-steering.md) to tell a clearance failure from congestion.
