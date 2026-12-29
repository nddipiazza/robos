# Inside Provision Silo construction

*A source walkthrough for Chapter 9*

Select a Pioneer, choose **Build Provision Silo**, and click a site. **The simulation spends 100 crystal as soon as it accepts the order.** A queued order can wait or travel before the foundation appears. The Silo adds **8 supply** when construction completes.

![Accepting a Silo order spends 100 crystal. The Pioneer clears the footprint, then creates the foundation. A finished Silo adds 8 supply, and canceling before the foundation refunds 100 crystal.](images/provision-silo-construction-v2.png)

## From the command card to a paid order

1. `RTSMain.get_card_buttons()` exposes the Pioneer’s Silo command from [`RTSData.gd`](../scripts/engine/RTSData.gd). `_block_reason()` checks the command’s requirements and `_trigger_card_button()` sets the pending placement ability.
2. `_draw_build_ghost()` calls `placement_for()` to preview the footprint. On click, `_execute_pending_ability_at()` rechecks placement, selects an eligible builder, and calls `_issue_player_command()`.
3. For a local game, `SimEngine.issue_command()` calls `_issue_command_inner()`. Its build branch calls `_can_build()` and `can_place_structure()` to check faction, tech, terrain, footprints, and resources on the map. Then it checks the price against the player’s available funds. If replacing an existing paid order, it includes the refund in the affordability check and preserves the current order if the replacement fails.
4. The engine subtracts the costs from the player and appends a `build` order with `structure_type = "silo"`, `target_pos`, `structure_tag = 0`, and a `construction_cost` of `Vector2i(100, 0)`. The HUD reads the new balance on redraw.

[Command card and placement](../scripts/RTSMain.gd), [simulation and cost checks](../scripts/engine/SimEngine.gd), [Silo definition](../config/units.json)

## From paid order to finished building

1. `SimEngine._step_single_tick()` calls `_step_unit_order()`. The `build` branch calls `_process_worker_build_order()`, which rechecks site legality with `_can_build()`. While the Pioneer is out of range it calls `_approach_target()`.
2. When the Pioneer arrives, `_clear_build_footprint()` checks for ground units in the footprint. It uses `_build_site_berth()` to find room for movable allies and `_step_build_site_yield()` moves them temporarily. A blocked footprint times out after four game seconds. That path removes the order and calls `_refund_pending_build()`.
3. With the site clear, `spawn_unit()` creates the foundation at 0% work progress and 40 HP in this fixture. The engine indexes the new footprint and stores the original paid cost on the Silo. It sets the worker order’s `structure_tag` to the new tag. The player’s balance stays at the amount after order acceptance.
4. On following ticks, `_process_worker_build_order()` looks up the site by tag and calls `_advance_construction()` when the Pioneer is within 1.8 map units of its edge. The Silo takes 30 seconds of work in this fixture. At completion, `_recompute_supplies()` adds eight capacity, the simulation emits the completion notice, and the worker’s order is removed. `RTSHud._draw_resource_bar()` reads the new capacity on redraw.

Removing an unstarted placement refunds 100% of both resources. That includes explicit cancellation, order replacement, a lost builder, and a site becoming invalid. Once the foundation exists, `_cancel_construction()` refunds 75% when the player cancels it. A destroyed foundation gives no refund. Vale’s orbital Silo is a separate case that completes when it lands.

[Construction and cancellation functions](../scripts/engine/SimEngine.gd), [site clearance test](../tests/e2e/test_build_site_clearance.gd), [builder queue and refunds test](../tests/e2e/test_builder_command_queue.gd), [HUD](../scripts/RTSHud.gd)

<details>
<summary>Editable Mermaid call sequence</summary>

```mermaid
sequenceDiagram
    participant I as RTSMain
    participant S as SimEngine
    participant H as RTSHud
    I->>I: _trigger_card_button() → placement_for() → _execute_pending_ability_at()
    I->>S: _issue_player_command() → issue_command() → _can_build()
    S->>S: Check funds, debit 100 crystal, and append paid order
    H->>S: _draw_resource_bar() reads the lower crystal balance
    loop Fixed ticks before the foundation
        S->>S: _step_unit_order() → _process_worker_build_order()
        S->>S: _can_build() → approach or clear footprint
    end
    alt Placement canceled or invalidated
        S->>S: _refund_pending_build()
    else Footprint ready
        S->>S: spawn_unit() → store construction cost and foundation tag
        S->>S: _advance_construction() → _recompute_supplies() at completion
        H->>S: _draw_resource_bar() reads the higher supply cap
    end
```

</details>

## Lab — Payment, foundation, and supply on three different ticks

Save this as `silo-trace.jsonld` and launch with `godot --path games/robos-rts -- --scenario=/absolute/path/silo-trace.jsonld`. Select the Pioneer and place the Silo at `(30, 16)`.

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

To reproduce exact ticks, load the fixture in a headless script after the first `process_frame` and set `sim.paused = true`. Call `SimEngine.issue_command([pioneer.tag], "build_silo", Vector2(30, 16))` at tick 0, then advance one tick at a time with `step_ticks(1)`.

| Tick measured on Godot 4.8 | State change | Crystal | Supply |
| ---: | --- | ---: | ---: |
| 0 | Accept the order and pay. The worker’s `structure_tag` is still 0. | 50 | 1/15 |
| 73 | Spawn the foundation at `(30, 16)` with 0% work progress and 40 HP. Save its tag on the order. | 50 | 1/15 |
| 1993 | Finish the Silo and release the worker’s order. | 50 | 1/23 |

Repeat with `issue_command([pioneer.tag], "cancel_construction")` before tick 73. The balance should return to 150 and the capacity should stay at 15. See [Inside Rifleman production](09-inside-rifleman-production.md) for how the Muster Hall reserves some of the available supply when it accepts a training order.
