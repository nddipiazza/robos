# Inside a Pioneer harvest

*A source walkthrough for Chapter 9*

Select one Pioneer and right-click a crystal field. Follow the worker’s tag, the field’s tag, and the owner’s player ID through the first trip. At pickup the crystal leaves the field and becomes worker cargo. At delivery it leaves the worker and becomes spendable crystal. The top-right resource counter reads the player’s balance.

![A right-click queues a harvest order. In fixed ticks, the Pioneer gathers crystal, finds an owned Colony Hub, deposits the cargo and repeats. The HUD reads the resulting balance from SimEngine.players.](images/pioneer-harvest.png)

## From right-click to the harvest loop

1. **Pick the field.** In [`RTSMain.gd`](../scripts/RTSMain.gd), `_unhandled_input()` converts the right-click to a map point and calls `_issue_smart_right_click()`. The handler checks if the point is close enough to a deposit in `SimEngine.resources`. It filters the owned selection for workers and passes their tags, the `harvest` command, and the deposit tag to `_issue_order()`. [Click handling](../scripts/RTSMain.gd)
2. **Store the order.** In a local game, `_issue_order()` calls `SimEngine.issue_command()`. The `harvest` branch sets `u["harvest_target_tag"]` and appends `{ "type": "harvest", "target_tag": field_tag }` to `u["orders"]`. An ordinary right-click replaces the old orders and route. This command makes no transfer yet. In co-op the same command reaches the authority through `RTSCoop.issue_order()`. [Order queue](../scripts/engine/SimEngine.gd), [co-op command path](16-inside-the-coop-engine.md)
3. **Run the order every tick.** `SimEngine._step_single_tick()` calls `_update_unit_timers()` before `_update_unit_orders()`. The latter resets the worker’s velocity and dispatches the first queued `harvest` order to `_process_worker_harvest_order(u, order, dt)`. That function branches on `cargo_amount`. An empty Pioneer heads for the deposit. A loaded Pioneer heads for a drop-off. [Simulation order loop](../scripts/engine/SimEngine.gd), [full tick call order](07-inside-a-simulation-tick.md)

## First transfer — the field to the Pioneer

With no cargo, `_process_worker_harvest_order()` resolves `order["target_tag"]` in `SimEngine.resources`. It checks the distance to the edge of the crystal field by subtracting both radii from the center distance. Outside the `1.2`-unit gathering range it calls `_approach_target()`. On the flat fixture below, that calls `_move_toward_point()` to set the desired velocity. The shared `_apply_steering_and_push_resolution()` pass later in the tick updates the Pioneer’s position. On maps with water cells or cliff polygons, `_approach_target()` instead delegates to `_follow_order_path()`.

Inside gathering range, the worker stops, faces the crystal, and adds `TICK_DT` to `harvest_timer`. After `1.75` game seconds in range, or 112 timer increments at 64 Hz, the handler resets the timer and sets `cargo_type = "crystal"` and `cargo_amount = 5`. At a finite field, it caps that amount to the remaining stock and subtracts it from the field’s `amount`. The worker now carries the crystal, and `players[owner]["crystal"]` still holds the old balance. [Harvest and movement code](../scripts/engine/SimEngine.gd)

## Second transfer — the Pioneer to the Colony Hub

On the next tick, the cargo branch runs first. `_find_nearest_town_hall(owner, pos)` searches the town halls cached by `_rebuild_astar_grid()`. It chooses the closest by center distance among the owner’s completed, living town halls. The Colony Hub qualifies because its record has `is_town_hall`. If there is no eligible Hub, the worker keeps its cargo and waits. [Drop-off lookup](../scripts/engine/SimEngine.gd), [Colony Hub definition](../config/units.json)

While `_edge_distance(u, hub)` is above `1.6`, the handler calls `_approach_target()` again, this time with the Hub’s position. Once the Pioneer is in drop-off range, `_process_worker_harvest_order()` adds the delivered amount to both `players[owner]["crystal"]` and `players[owner]["crystal_collected"]`. The first field is the spendable balance. The second is the match’s running collection total. The handler clears `cargo_amount` and `cargo_type` and returns with the same order still in the queue. The next tick takes the empty-cargo branch and starts another trip.

If the field is empty after the last load, the worker still delivers that cargo first. Once empty, the worker removes the exhausted order and calls `issue_SmartHarvest()`. That helper uses `_find_nearest_crystal()` and issues a new harvest order if another crystal field has stock. In an unlimited-resource match, the same gather-and-deliver loop runs without deducting from the deposit. [Delivery, depletion, and reassignment](../scripts/engine/SimEngine.gd)

## How the new balance reaches the screen

`RTSMain._process(delta)` requests `hud.queue_redraw()`. On the redraw, `RTSHud._draw()` calls `_draw_resource_bar()`, which looks up `SimEngine.players.get(main.local_player, {})`, converts `p["crystal"]` to a string, and hands it to `_text()` for drawing. The selected-unit panel takes a different value from `_draw_single(u)`. While the worker carries a load, it can display `Carrying 5 crystal` while the top-right counter still reads `50`. [Redraw request](../scripts/RTSMain.gd), [resource bar and selection panel](../scripts/RTSHud.gd)

<details>
<summary>Editable Mermaid call sequence</summary>

```mermaid
sequenceDiagram
    participant I as RTSMain input
    participant S as SimEngine
    participant H as RTSHud
    I->>I: _unhandled_input() → _issue_smart_right_click() → _issue_order()
    I->>S: issue_command() stores harvest and the crystal field tag
    loop While the harvest order remains queued
        Note over S: Fixed ticks call _update_unit_orders() → _process_worker_harvest_order()
        S->>S: Empty cargo → _approach_target() toward crystal field
        S->>S: In range, add TICK_DT until harvest_timer reaches 1.75 s
        S->>S: Move crystal from field amount into cargo_amount
        S->>S: Loaded cargo → _find_nearest_town_hall() → _approach_target()
        S->>S: In drop-off range, credit player crystal and clear cargo
        Note over I,H: RTSMain._process() requests a redraw separately from the tick
        H->>S: _draw_resource_bar() reads players for main.local_player
        H->>H: _text() draws current crystal balance
    end
```

</details>

## Lab — Follow three loads from a finite field

Save the fixture as `pioneer-harvest.jsonld` and launch with `godot --path games/robos-rts -- --scenario=/absolute/path/pioneer-harvest.jsonld`. Select the Pioneer and right-click the crystal field. No other worker gathers and nothing spends crystal in this fixture, so each credit belongs to the one worker you are following.

```json
{
  "seed": 42,
  "unlimited_resources": false,
  "map": {"width": 64, "height": 40},
  "players": {"1": {"crystal": 50, "aether": 0}},
  "resources": [{"type": "crystal_field", "x": 28, "y": 16, "amount": 12}],
  "units": [
    {"type": "colony_hub", "owner": 1, "x": 12, "y": 16},
    {"type": "pioneer", "owner": 1, "x": 18, "y": 16}
  ]
}
```

For exact tick numbers, load the fixture after the first `process_frame` in a headless script. Get the Pioneer dictionary from `SimEngine.units` and the crystal field from `SimEngine.resources`. At tick 0 call `SimEngine.issue_command([pioneer.tag], "harvest", field.pos, field.tag)`, then advance with `SimEngine.step_ticks(1)`. Inspect `harvest_timer` and `cargo_amount` in `_process_worker_harvest_order()`, and compare them with `field.amount`, `players[1]["crystal"]`, and `players[1]["crystal_collected"]`. [Headless script setup](../tests/test_frontier_navigation.gd)

| Tick measured on Godot 4.8 | Worker and field | Cargo | Spendable crystal |
| --- | --- | ---: | ---: |
| 0 | Order queued. Field holds 12. | 0 | 50 |
| 58 | Reaches gathering range and starts the timer. | 0 | 50 |
| 169 | First pickup. Field falls to 7. | 5 | 50 |
| 222 | First delivery. The same order stays queued. | 0 | 55 |
| 386 / 439 | Second pickup and delivery. Field falls to 2. | 5 → 0 | 55 → 60 |
| 603 / 656 | Last pickup and delivery. Field falls to 0. | 2 → 0 | 60 → 62 |
| 657 | The order clears because no crystal field has stock. | 0 | 62 |

A headless HUD probe exercised the real `_draw_resource_bar()` and observed `50` on the redraw after the first pickup, then `55` after delivery. For a second run, change `unlimited_resources` to `true`. The first two trips deliver `5` each while the field stays at `12`.

Follow the same balance in the other direction in [Inside Provision Silo construction](09-inside-provision-silo-construction.md), which tracks the build cost and the later supply increase.
