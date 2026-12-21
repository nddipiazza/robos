# Inside the Southwest Main Ramp breach

In The Lantern Vault, Wave 1 hits the east rock first. The rock falls at **3:30.813**. One tick later A* finds a ground route to the temple while the west rock still has **2,000 HP**. At **3:36.297** the west rock falls and the mission announces that the approach is open. This trace follows the same Sunblade from its first hit to the plateau.

![Five frames from the same rendered test and fixed camera, from two intact rock piles to the Sunblade reaching the plateau. A yellow ring marks the same Sunblade in each combat frame.](images/lantern-vault-sw-ramp-gameplay.webp)

## Build the slope and gate as two separate pieces

The southwest spoke rises northeast from the wave entry at `(24, 456)` toward the temple at `(252, 226)`. The rise is already in the sampled **480 × 480** Broken Wheel asset. Take a diagonal slice through the middle of the ramp at `x + y = 480`. The vertices go from the elevation-zero spoke to the +2 plateau. The pathing cells along the rise carry the road bit, with the cliff edges on either side of the narrow section. These values come from the saved terrain bytes. [Terrain samples](../assets/terrain/lantern-vault-ravine-terrain.json), [sample decoding and interpolation](../scripts/engine/RTSTerrainGrid.gd#L20)

| Sample on the centerline | Height byte | Elevation | Pathing byte |
| --- | ---: | ---: | --- |
| `(144, 336)` | 128 | 0.0000 | 4, open road |
| `(160, 320)` | 128 | 0.0000 | 4, open road |
| `(166, 314)` | 136 | 0.5000 | 4, open road |
| `(173, 307)` | 145 | 1.0625 | 4, open road |
| `(180, 300)` | 155 | 1.6875 | 4, open road |
| `(184, 296)` | 160 | 2.0000 | 4, open road |
| `(190, 290)` | 160 | 2.0000 | 0, open plateau |

`RTSTerrainGrid.vertex_height()` decodes a vertex as `(byte − 128) / 16`. `elevation_at()` interpolates over the same triangles used by `RTSWorld3D._build_terrain_grid()`. `load_grid()` also aligns steep edge cells against the painted cliffs while preserving cells with the road bit. This is a sampled slope that the renderer and navigation both read. To make a change here, edit the terrain rows in a separate copy of the asset and update the scenario’s `map.terrain_grid` path. The rectangular **Ramp (R)** tool is for the editor’s rectangle-based terrain. It does not rewrite these sample rows. [Elevation and road flags](../scripts/engine/RTSTerrainGrid.gd#L141), [terrain mesh](../scripts/RTSWorld3D.gd#L881), [Map Editor walkthrough](13-map-maker-and-the-lantern-vault.md#6-know-which-file-owns-the-change)

The December 13 gate change added two `basalt_debris` entries to the scenario’s `units` array. Their centers sit across the slope on either side of `(173, 307)`. The centers are about **14.14 map units** apart, and each radius is **7.6**, so the two footprints overlap. The path test verifies the seal against the cliffs and actual clearance rules. The asset’s ground remains walkable where the rocks sit.

```json
[
  {"id": "sw_west_lane_rock", "type": "basalt_debris", "owner": 4,
   "x": 168.0, "y": 302.0, "hp": 2000.0, "radius": 7.6},
  {"id": "sw_east_lane_rock", "type": "basalt_debris", "owner": 4,
   "x": 178.0, "y": 312.0, "hp": 2000.0, "radius": 7.6}
]
```

`SimEngine.load_scenario_dict()` spawns the units and applies the scenario’s radius and HP overrides. `basalt_debris` is a destructible structure. The `_lane_rock` suffix makes it eligible for automatic raider targeting and the co-op breach timing rule. `RTSCoopMission.begin()` recognizes the two IDs in `MAIN_RAMP_ROCK_IDS`, records them under the same lane label, and gives them the authored shared vision while they stand. Moving these entities or changing their radii changes when the ramp becomes passable. [Gate change](https://github.com/nddipiazza/robos/commit/e526b7a3b), [placed units](../scenarios/lantern-vault-ravine.jsonld#L497), [rock type](../scripts/engine/RTSData.gd#L44), [scenario spawn overrides](../scripts/engine/SimEngine.gd#L943), [lane initialization](../scripts/engine/RTSCoopMission.gd#L382)

## Watch the two openings on the simulation clock

![Time series of both rock piles losing HP and Sunblade 1149 advancing from the lower ramp to the plateau. The ground route opens after the east rock falls, several seconds before the west rock collapses.](images/lantern-vault-sw-ramp-timeseries.webp)

| Game time | Tick | What the test observed |
| --- | ---: | --- |
| 2:59.000 | 11,456 | Both piles have **2,000 HP**. No complete ground path connects the SW entry to the temple approach. |
| 3:00.000 | 11,520 | Wave 1 spawns on the southwest spoke on Brutal. |
| 3:26.703 | 13,229 | **Sunblade 1149** uses **Light Blades** on the east pile. Its HP drops to **1,982.64**. The Sunblade is still below the gate midpoint, at approximately `(168.94, 317.53)`. |
| 3:30.813 | 13,492 | The east pile falls. The west pile is still at **2,000 HP**. |
| 3:30.828 | 13,493 | The navigation rebuild connects the ground route through the east gap. The coarse grid returns **128 points**. The smoothed route has **six waypoints**. |
| 3:31.984 | 13,567 | Raiders land the first hit on the west pile and start its own breach timer. |
| 3:36.297 | 13,843 | The west pile falls and the mission announces that the approach is open. |
| 3:36.313 | 13,844 | The rebuilt route now smooths to **five waypoints**. Sunblade 1149 is between the former footprints, still on `attack_move` to `(252, 226)`. |
| 3:39.078 | 14,021 | The same Sunblade reaches approximately `(190.77, 292.67)` at **+2 elevation**, on the plateau side of the gate. |

Both post-breach routes end about **7.06 map units** from the temple center, beside the objective’s footprint. The pre-breach smoothed query also returned five waypoints, but its endpoint was about **118.8 map units** from the temple. The test checks complete grid connectivity separately from the smoothed waypoint count. A partial route can guide a unit toward the ramp without giving it a way through.

## Follow the GDScript in order

| Phase | Functions | What to watch |
| --- | --- | --- |
| **Start Wave 1** | `SimEngine._step_single_tick()` → `RTSCoopMission.before_tick()` → `_execute_scheduled_event()` → `_spawn_archetype_force()` | The director runs before the unit order pass. At 3:00 it chooses the first SW wave and builds the force for the rolled enemy archetype. |
| **Give the temple order** | `_spawn_lane_unit()` → `_order_raider_advance()` → `SimEngine.issue_command()` → `_issue_command_inner()` | The director places each raider near the SW entry, then issues `"attack"` with a point and target tag 0. The engine stores an `attack_move` order aimed at the temple’s position. |
| **Acquire the rock on the way** | `_step_unit_order()` → `_update_unit_orders()` → `_step_regular_orders()` → `_acquire_automatic_target()` → `_find_best_attack_target()` | The Attack Move branch checks for hostile contacts. `is_hostile_contact()` treats destructible `_lane_rock` entities as hostile to raiders. If the rock is out of range, `_try_order_pursuit()` attempts to move the unit toward it. In range, `_begin_attack_on()` stops the unit and starts its weapon windup. The order’s destination remains the temple. |
| **Damage the pile** | `_update_unit_orders()` → `_finish_unit_windup()` → `_execute_weapon_hit()` → `_apply_damage_to_target()` | The damage function emits `rock_attacked` and sets `lane_rock_breach_tick` on the first raider hit when fast breaking is enabled. The deadline is **4 seconds, or 256 ticks**. A hit at or after that deadline inflicts at least the remaining HP. If the attackers leave, the deadline reaching zero by itself cannot remove the rock. |
| **Drop the footprint** | `_apply_damage_to_target()` → `_remove_destroyed_unit()` → `unit_destroyed` | The rock is erased from the live units and its death marks `nav_dirty`. `RTSWorld3D._on_unit_destroyed()` displays the destruction effect. `RTSCoopMission.after_tick()` drops that rock from the watch list and sends the lane announcement after the last rock with the same label is gone. |
| **Walk the opened ramp** | Next `_step_single_tick()` → `_rebuild_astar_grid()` → `_step_regular_orders()` → `_prepare_order_path()` → `_prepare_path()` → `_follow_path()` | The rebuild clears cached unit paths and indexes the remaining static obstructions. When there is no current attack target, the unit continues toward the original temple goal with the new route. The same Sunblade slows near the remaining west gate and then advances onto the plateau. |

The east pile took **263 ticks** from its first hit to collapse, and the west pile took **276 ticks**. In this run both survive slightly past their own 256-tick deadlines while waiting for another hit. The terrain elevation and pathing bytes do not change as the two destructible entities disappear. [Tick order](../scripts/engine/SimEngine.gd#L2754), [wave schedule](../scripts/engine/RTSCoopMission.gd#L480), [wave dispatch](../scripts/engine/RTSCoopMission.gd#L605), [attack-move dispatch](../scripts/engine/SimEngine.gd#L9301), [automatic targets](../scripts/engine/SimEngine.gd#L1337), [attack-move loop](../scripts/engine/SimEngine.gd#L4539), [damage threshold](../scripts/engine/SimEngine.gd#L7996), [footprint removal](../scripts/engine/SimEngine.gd#L8227), [lane announcement](../scripts/engine/RTSCoopMission.gd#L657), [path rebuild](../scripts/engine/SimEngine.gd#L2926), [destruction visuals](../scripts/RTSWorld3D.gd#L3712)

## Reproduce the time series

The test loads the shipping map on **Brutal**, fixes seed **81**, pauses automatic stepping, and uses `seek_clock()` to start one second before Wave 1. It advances the real simulation one tick at a time. The signal callbacks log the first hits and deaths. The test samples rock HP and the tracked raider’s signed distance along the ramp every eight ticks, with extra checkpoints at the exact events. In the gameplay sequence, the yellow ring is an annotation placed at the tracked unit’s rendered position from the test report.

From `games/robos-rts`, after importing the Godot project:

```powershell
godot --path . --script res://tests/e2e/test_lantern_vault_sw_ramp.gd
```

Find `trace.json` and the five PNGs under `tests/e2e/reports/lantern-vault-sw-ramp/`. The test fixes the camera and disables edge scrolling for the capture. Add `--headless` to run the simulation checks and write the trace without rendering screenshots. The broader co-op suite exercises the same breach behavior across the mission, including the side causeways. [Focused rendered test](../tests/e2e/test_lantern_vault_sw_ramp.gd), [mission breach checks](../tests/test_coop_mission.gd#L402)
