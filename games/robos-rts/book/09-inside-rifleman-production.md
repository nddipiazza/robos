# Inside Rifleman production

*A source walkthrough for Chapter 9*

Select a completed Muster Hall, right-click a rally point on open ground, and click **Train Rifleman**. The Hall spends 50 crystal and reserves 1 supply as soon as it accepts the order. After training, the Rifleman appears beside the Hall and walks to the rally point. Follow the Hall’s queue entry until it becomes a unit with its own tag and move order.

![The Train command chooses a completed Muster Hall, charges crystal and reserves supply, advances the training queue, and spawns a Rifleman beside the Hall with a move order to its rally point.](images/rifleman-production.png)

## From the command card to a paid queue entry

1. **Set the rally point.** With the Hall selected, `RTSMain._issue_smart_right_click()` takes the all-structures branch and passes `rally` to `_issue_order()`. In a local game, `SimEngine.issue_command()` writes the point to the Hall’s `rally_pos`. This is a property of the Hall. The queue entry does not capture a copy, so changing the rally point during training changes the destination of the next unit to finish. [Rally input](../scripts/RTSMain.gd), [rally command and production](../scripts/engine/SimEngine.gd)
2. **Click Train Rifleman.** `RTSMain.get_card_buttons()` reads the Hall’s abilities from [`RTSData.gd`](../scripts/engine/RTSData.gd) and uses `_block_reason()` to mark unavailable commands. `_hud_hit()` identifies the button rectangle and calls `_trigger_card_button()`. The `train_` branch calls `_train_on_best()`, which takes the completed eligible Hall with the shortest queue among the selected owned structures. With one Hall selected, `_issue_order()` sends `train_rifleman` for that Hall. [Command card and training dispatch](../scripts/RTSMain.gd), [Muster Hall and Train Rifleman definitions](../scripts/engine/RTSData.gd)
3. **Validate, spend, and append.** In `SimEngine.issue_command()`, the `train_` branch removes the prefix and calls `_enqueue_unit_production(hall, "rifleman")`. The helper checks that the structure is finished, that its `trains` list includes the unit, and that its owner can afford the crystal, aether, and supply costs. It also caps the queue at five entries. A Rifleman costs `50` crystal, `0` aether, and `1` supply. Once those checks pass, the helper subtracts the resource costs and appends the training entry below. [Queue admission](../scripts/engine/SimEngine.gd), [Rifleman costs and training time](../scripts/engine/RTSData.gd)

```gdscript
{
	"unit_type": "rifleman",
	"progress": 0.0,
	"total_time": 18.0,
}
```

`_enqueue_unit_production()` immediately calls `_recompute_supplies()`. That function counts every queued unit’s supply cost as used, alongside the supply of units already in `SimEngine.units`. The reservation lives in the queue entry. For example, with a Pioneer using 1 of 23 supply, clicking Train changes the HUD to `2/23` even before a Rifleman exists. [Supply accounting](../scripts/engine/SimEngine.gd), [supply from completed structures](09-inside-provision-silo-construction.md)

## From the queue head to a spawned unit

`_step_single_tick()` calls `_update_structures(TICK_DT)` before it collects unit tags for the per-unit order loop. For a completed Hall with a nonempty `production_queue`, `_update_structures()` adds `TICK_DT` to `production_queue[0]["progress"]`. Later entries wait for the head to finish. The duration is `max(2.5, build_time * _build_time_scale())`. The lab uses the normal match scale of `1.0`, so the Rifleman’s `18` game seconds take `1,152` increments at 64 Hz. [Structure update and time scale](../scripts/engine/SimEngine.gd), [full tick call order](07-inside-a-simulation-tick.md)

When the head reaches `total_time`, `_update_structures()` runs the following steps in order. [Spawn, rally order, and supply accounting](../scripts/engine/SimEngine.gd)

1. **Remove the completed entry.** `queue.pop_front()` removes the reservation from the Hall’s queue.
2. **Compute the exit position.** `spawn_dir` points from the Hall toward its current `rally_pos`. The spawn position is `hall.pos + spawn_dir * (hall.radius + 1.8)`. If the direction has negligible length, the code uses right for player 1 and left for other owners. The Hall radius is `2.8`, so the lab’s Rifleman spawns `4.6` map units from the Hall in the direction of the rally point.
3. **Create the unit.** `spawn_unit()` gives the Rifleman a tag, inserts it into `SimEngine.units`, calls `_recompute_supplies()`, and emits `unit_spawned`. Dropping the queue entry and spawning the live unit keeps supply at `2/23`. Crystal stays at `50` because the cost was paid when training was queued.
4. **Issue the rally move.** `_update_structures()` calls `issue_command([new_unit.tag], "move", hall.rally_pos)` if the point is more than `hall.radius + 1.5` from the Hall. The Rifleman can start processing that move in the spawn tick because `_update_unit_orders()` and the steering pass run after `_update_structures()`. Later ticks finish the move when the unit comes within its arrival radius. [Move order and steering walkthrough](07-inside-a-simulation-tick.md)

On redraw, `RTSHud._draw_single()` shows the selected Hall’s production queue and the head entry’s progress. `_draw_resource_bar()` reads the player’s crystal and supply totals. `RTSWorld3D.sync_3d_entities()` picks up the new tag and draws the Rifleman as it moves. [Production panel and resource bar](../scripts/RTSHud.gd), [3D unit synchronization](../scripts/RTSWorld3D.gd)

<details>
<summary>Editable Mermaid call sequence</summary>

```mermaid
sequenceDiagram
    participant I as RTSMain input
    participant S as SimEngine
    participant H as RTSHud
    I->>S: Right-click rally → issue_command() sets hall.rally_pos
    I->>I: _hud_hit() → _trigger_card_button() → _train_on_best() → _issue_order()
    I->>S: issue_command(train_rifleman)
    S->>S: _enqueue_unit_production() validates, deducts crystal, appends entry
    S->>S: _recompute_supplies() counts the queue reservation
    H->>S: _draw_resource_bar() reads crystal and used supply on redraw
    loop Fixed ticks while the queue head trains
        S->>S: _step_single_tick() → _update_structures() increments progress
    end
    S->>S: queue.pop_front(), compute spawn position toward rally
    S->>S: spawn_unit() inserts Rifleman, recomputes supply, emits unit_spawned
    S->>S: issue_command(move, hall.rally_pos) queues rally move
    S->>S: _update_unit_orders() and steering move the Rifleman
```

</details>

## Lab — Track a single order through the HUD, queue, and rally move

Save this as `rifleman-production.jsonld` and launch with `godot --path games/robos-rts -- --scenario=/absolute/path/rifleman-production.jsonld`. Select the Muster Hall at `(24, 16)`, set a rally to its east, and click **Train Rifleman**. The completed Colony Hub and Silo provide 23 supply. The enemy Hub keeps the fixture active at the normal training time scale.

```json
{
  "seed": 42,
  "victory": "all_structures",
  "map": {"width": 80, "height": 48},
  "players": {"1": {"crystal": 100, "aether": 0}},
  "units": [
    {"type": "colony_hub", "owner": 1, "x": 10, "y": 16},
    {"type": "silo", "owner": 1, "x": 16, "y": 24},
    {"type": "muster_hall", "owner": 1, "x": 24, "y": 16},
    {"type": "pioneer", "owner": 1, "x": 12, "y": 23},
    {"type": "colony_hub", "owner": 2, "x": 68, "y": 36}
  ]
}
```

For the exact trace, load the fixture in a headless script after the first `process_frame`. Find the Hall by `unit_type == "muster_hall"`. At tick 0, call `SimEngine.issue_command([hall.tag], "rally", Vector2(38, 16))` and then `SimEngine.issue_command([hall.tag], "train_rifleman")`. Advance with `SimEngine.step_ticks(1)`. Read the queue before stepping and capture `unit_spawned` to see the spawn coordinates before the rally movement. [Headless script setup](../tests/test_frontier_navigation.gd)

| Tick measured on Godot 4.8 | What changes | Crystal | HUD supply |
| --- | --- | ---: | ---: |
| 0, before Train | Queue is empty. | 100 | 1/23 |
| 0, after Train | One queue entry at `0 / 18 s`. The reservation is already counted. | 50 | 2/23 |
| 576 | The queue head is at `9 / 18 s`. | 50 | 2/23 |
| 1152, spawn signal | The entry is gone. The Rifleman appears at `(28.600, 16)` before receiving the move order. | 50 | 2/23 |
| 1152, end of tick | The Rifleman has a move order to `(38, 16)` and has advanced to `(28.713, 16)`. | 50 | 2/23 |
| 1223 | The move order clears at `(36.587, 16)`, within the `1.5`-unit arrival radius. | 50 | 2/23 |

For a queue check, click **Train Rifleman** twice with the fixture’s starting 100 crystal. At tick 576 the first entry has `9 s` progress and the second still has `0 s`. A third training request has no funds, so it leaves both entries and their supply reservations intact.
