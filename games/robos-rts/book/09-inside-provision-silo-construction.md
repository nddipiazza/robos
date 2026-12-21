# Inside Provision Silo construction

*A source walkthrough for Chapter 9*

Select one Pioneer, choose **Build Provision Silo**, and click a site. Follow the worker’s order until it acquires a `structure_tag`, then follow that Silo until it reaches `build_progress = 1.0`. **The game spends 100 crystal when construction starts. The 8 supply becomes available when construction finishes.** Those changes appear on separate HUD redraws.

![A Silo placement is previewed and queued, the simulation rechecks the site and clears ground blockers before paying for and spawning the Silo, and the supply bar updates after construction completes.](images/provision-silo-construction.png)

## From the command card to the build order

1. **Enter placement mode.** `RTSMain.get_card_buttons()` builds the selected Pioneer’s command card from `RTSData.gd`, including `build_silo`. `_block_reason()` checks whether the command can be selected, including the player’s current resources. Pressing **B** or choosing the card action reaches `_trigger_card_button()`, which sets `pending_ability` for this point-targeted command. [Command card](../scripts/RTSMain.gd), [Pioneer and Silo data](../scripts/engine/RTSData.gd)
2. **Preview and click the site.** `_draw_build_ghost()` converts the mouse position with `screen_to_world()`, calls `placement_for()`, and draws a green or red outline. On a left-click, `_unhandled_input()` calls `_execute_pending_ability_at()`, which runs `placement_for()` again. If the preview check passes, it chooses the nearest eligible worker from the selection and calls `_issue_order()` with the site’s map coordinates. [Preview and input handlers](../scripts/RTSMain.gd)
3. **Validate and queue.** For a local game, `_issue_order()` reaches `SimEngine.issue_command()`. That calls `_can_build()`, which checks that the unit is a worker of the correct faction and that any required structures are complete. `_can_build()` calls `can_place_structure()` to check the map bounds, water, cliffs, obstacles, other structures, and resource deposits. If accepted, the command appends a `build` order with `structure_type = "silo"`, `target_pos`, and `structure_tag = 0`. Nothing has been spawned or paid for. [Authoritative placement and command queue](../scripts/engine/SimEngine.gd)

The two placement checks have different margins. For example, the preview allows a Silo near an existing structure at distances of at least `silo_radius + other_radius - 0.4`. `can_place_structure()` requires at least `silo_radius + other_radius + 1.0`. The lab includes a point that passes `placement_for()` and fails `issue_command()`.

## From an empty site to a paid foundation

`SimEngine._step_single_tick()` rebuilds the spatial lookup and runs `_update_unit_timers()` before `_update_unit_orders()`. The `build` branch calls `_process_worker_build_order(u, order, dt)`. While `structure_tag` is `0`, it runs the following steps in order. [Fixed tick walkthrough](07-inside-a-simulation-tick.md), [build handler](../scripts/engine/SimEngine.gd)

1. **Recheck and approach.** `_can_build()` runs again because the map may have changed since the command was queued. For a new site, a worker farther than `structure_radius + worker_radius + 1.5` map units from the center calls `_approach_target()` and tries again on a later tick.
2. **Check the current balance.** Once the handler reaches the affordability check, it reads `crystal_cost` and `aether_cost` from `RTSData`. A Provision Silo costs `100` crystal and `0` aether. If another action spent the needed crystal while the worker walked, the handler emits a notice and removes the order without spawning anything.
3. **Clear the footprint.** `_clear_build_site()` uses `query_units_in_radius()` to find living ground mobiles in the footprint, including the builder. It can call `_build_clear_destination()` to find space for movable allies and give them temporary move orders. If the builder itself is in the footprint, it can step aside with `_move_toward_point()`. Air units do not block the site. If the footprint stays blocked for four game seconds from the start of clearance, the order is removed and the player receives `BUILD_SITE_BLOCKED` with the message `Could not build there.` Crystal has not been spent at that point. [Site clearance](../scripts/engine/SimEngine.gd), [clearance regression test](../tests/test_build_site_clearance.gd)
4. **Pay, then spawn.** After the footprint clears and the Pioneer is in range, `_process_worker_build_order()` subtracts the costs from `SimEngine.players[owner]` and calls `spawn_unit("silo", owner, build_pos, "", 0.1)`. The Silo begins at `10%` progress with `40` of `400` HP. `spawn_unit()` puts the structure in `units`, marks navigation dirty, calls `_recompute_supplies()`, and emits `unit_spawned`. Supply capacity stays the same because the Silo is unfinished. Back in the build handler, `order["structure_tag"]` receives the new tag. Later ticks follow that tag instead of repeating the payment path. [Spawn and supply accounting](../scripts/engine/SimEngine.gd)

## From work in progress to eight more supply

On following ticks, `_process_worker_build_order()` looks up the Silo by tag. If `_edge_distance(u, silo)` is greater than `1.8`, the Pioneer approaches it again. Within range, the Pioneer stops and faces the Silo. The handler advances progress by `dt / max(1.0, build_total_time * _build_time_scale())` and increases HP, clamping both to their limits. The definition gives the Silo a `21 s` base build time. The lab uses the normal match scale of `1.0`, and the work after spawn starts from the initial `0.1` progress. The graphical view’s `sync_3d_entities()` scales the unfinished structure and the HUD can show its `build_progress`. [Work per tick](../scripts/engine/SimEngine.gd), [3D structure view](../scripts/RTSWorld3D.gd), [construction progress display](../scripts/RTSHud.gd)

When progress reaches `1.0`, the handler increments `structures_built`, calls `_recompute_supplies()`, emits `Provision Silo complete.`, and removes the worker’s order. `_recompute_supplies()` rebuilds the totals from match state. Completed structures contribute their `supply_provided`, units and production queues contribute used supply, and capacity is capped at `200`. `RTSMain._process()` requests a redraw, and `RTSHud._draw_resource_bar()` reads the viewed player’s `supply_used` and `supply_cap`. In this fixture the Colony Hub provides `15`, the completed Silo adds `8`, and the one Pioneer uses `1`. The HUD changes from `1/15` to `1/23`. [Supply accounting](../scripts/engine/SimEngine.gd), [HUD resource bar](../scripts/RTSHud.gd)

<details>
<summary>Editable Mermaid call sequence</summary>

```mermaid
sequenceDiagram
    participant I as RTSMain placement
    participant S as SimEngine
    participant H as RTSHud
    I->>I: _trigger_card_button() → _draw_build_ghost() → placement_for()
    I->>I: Click → _execute_pending_ability_at() → placement_for() → _issue_order()
    I->>S: issue_command() → _can_build() → can_place_structure()
    S->>S: Queue build order with structure_tag = 0
    loop Fixed ticks before construction starts
        S->>S: _update_unit_orders() → _process_worker_build_order() → _can_build()
        S->>S: Approach if needed, check crystal and aether, call _clear_build_site()
    end
    S->>S: Deduct 100 crystal → spawn_unit() at progress 0.1
    S->>S: _recompute_supplies() skips unfinished Silo capacity
    S->>S: Store spawned tag in the worker order
    loop Fixed ticks while working in range
        S->>S: _process_worker_build_order() advances build_progress and HP
    end
    S->>S: Progress reaches 1.0 → _recompute_supplies() → notice → remove order
    H->>S: _draw_resource_bar() reads supply_used and supply_cap on redraw
```

</details>

## Lab — Watch payment and supply happen on different ticks

Save this as `silo-trace.jsonld` and launch with `godot --path games/robos-rts -- --scenario=/absolute/path/silo-trace.jsonld`. Select the Pioneer, press **B**, and place the Silo near `(30, 16)`. The two Hubs keep the `all_structures` fixture active so it uses the normal build time scale. No AI or other construction spends resources in this fixture.

```json
{
  "seed": 42,
  "victory": "all_structures",
  "map": {"width": 64, "height": 40},
  "players": {"1": {"crystal": 150, "aether": 0}},
  "units": [
    {"type": "colony_hub", "owner": 1, "x": 12, "y": 16},
    {"type": "pioneer", "owner": 1, "x": 18, "y": 16},
    {"type": "colony_hub", "owner": 2, "x": 52, "y": 30}
  ]
}
```

For exact ticks, load the fixture in a headless script after the first `process_frame`, enqueue `SimEngine.issue_command([pioneer.tag], "build_silo", Vector2(30, 16))` at tick 0, and advance with `SimEngine.step_ticks(1)`. Inspect the worker’s `structure_tag` and the Silo’s `build_progress` separately from the player’s balance and capacity. [Example headless build test](../tests/test_build_site_clearance.gd)

| Tick measured on Godot 4.8 | What changes | Crystal | HUD supply |
| --- | --- | ---: | ---: |
| 0 | Build order queued. `structure_tag` is `0`. | 150 | 1/15 |
| 72 | Pioneer has walked to `(25.875, 16)`. The site is still empty. | 150 | 1/15 |
| 73 | Foundation spawns at `(30, 16)`, with `0.1` progress and `40` HP. The order now has the Silo’s tag. | 50 | 1/15 |
| 700 | The Silo is about `56.7%` complete. | 50 | 1/15 |
| 1283 | Progress reaches `1.0`, HP reaches `400`, and the completion notice fires. The Pioneer’s order is gone. | 50 | 1/23 |

Try `placement_for("silo", Vector2(18.3, 16))` before queuing the lab’s build. That point is `6.3` map units from the Hub. The preview accepts it, but `issue_command()` rejects it because the simulation requires `7.0` units between those centers. To trace a different failure after a valid order, the site-clearance regression test holds the footprint with an immobile unit and checks that the timeout leaves crystal untouched.

See [Inside Rifleman production](09-inside-rifleman-production.md) for how a Muster Hall reserves newly available supply when it accepts a training order.
