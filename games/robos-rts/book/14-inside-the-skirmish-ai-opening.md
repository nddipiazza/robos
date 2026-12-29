# Inside the skirmish AI opening

*A source walkthrough for [Chapter 16](16-built-in-ai.md)*

For the full comparison with the co-op raiders and the AI ally, see [How the built-in AI commands opponents and allies](14-built-in-ai.md).

Run **Frontier Hunters** on **Hard** with the **Rush** strategy and seed `6`. Leave player 1 alone and follow the built-in commander in seat 2. Its opening uses the same harvest, build, train, and attack orders available to the player. The AI picks the orders. `SimEngine` decides when they are legal, charges their costs, and advances them on fixed ticks.

![The Hard Rush AI makes decisions every 64 ticks, queues a Silo and then a Muster Hall, trains Riflemen, and issues attack-move orders when it reaches six live army units.](images/skirmish-ai-opening.png)

## How the AI gets a turn

1. **Set up the match.** `RTSMatchMenu._start()` loads the Frontier Hunters scenario with the chosen difficulty and strategy. `SimEngine.load_scenario_dict()` dispatches it to `_load_skirmish()`. The loader shuffles starting sites using the seed, gives each seat a Colony Hub, 12 Pioneers, 50 crystal and zero aether, and calls `issue_SmartHarvest()` for each worker. Then it calls `RTSCommanderAI.set_skirmish_directive(2, difficulty, strategy)`. [Match setup](../scripts/RTSMatchMenu.gd), [skirmish loader](../scripts/engine/SimEngine.gd), [AI configuration](../scripts/engine/RTSCommanderAI.gd)
2. **Dispatch the AI on the fixed clock.** `SimEngine._step_single_tick()` calls `RTSCommanderAI.step_ai()` every eighth tick, before structure production and unit orders run. The commander dispatches the skirmish directive to `RTSSkirmishAI.step_player(pid, cfg)`. `step_player()` returns early while `tick < cfg.next_tick`. Hard sets the next decision 64 ticks ahead, so it makes its first decision at tick `8`, then at `72`, `136`, and so on. One Hard decision interval is one game second. [Tick loop](../scripts/engine/SimEngine.gd), [commander dispatch](../scripts/engine/RTSCommanderAI.gd), [AI cadence](../scripts/engine/RTSSkirmishAI.gd)

## Decide what to build and issue the orders

1. **Read the state.** `step_player()` groups the AI’s units into workers, army, and Colony Hubs, and counts structures by type. It also counts a worker’s `build` order if its `structure_tag` is still `0`. Once construction spawns a structure, the structure itself is counted. That keeps later decisions from repeatedly assigning a builder to the same unmet goal. Idle workers can receive `issue_SmartHarvest()` again, while workers currently building keep their orders.
2. **Prioritize supply.** The AI starts at `12/15` supply. The supply branch runs when there are at most four slots free, the cap is below `200`, and no Silo is pending. It calls `_build(workers, "silo", base)` and returns from that decision. `_build()` checks the current balance against the cost in [`config/units.json`](../config/units.json). Starting with `50` crystal, the AI has to wait for the Pioneers to deliver enough to reach the Silo’s `100` cost. Once affordable, `_build()` probes candidate sites on rings around the base using `SimEngine.can_place_structure()`, chooses the first idle or harvesting worker, and calls `issue_command([worker.tag], "build_silo", site)`.
3. **Get a Muster Hall online.** Once the Silo is counted as pending, the AI can reach the branch for a missing Muster Hall. It calls `_build(workers, "muster_hall", base)` and may attempt that order as soon as it has `150` crystal. `SimEngine.issue_command()` calls `_can_build()`, which checks the Hall’s completed-Silo prerequisite. The first attempt in this seed fails that prerequisite. Once the Silo finishes, a later decision can queue the build. The simulation charges when it accepts the build order. The worker can walk to the site with the payment already recorded. Cancelling a pending order returns that payment. [AI priorities and site search](../scripts/engine/RTSSkirmishAI.gd), [structure prerequisites](../config/units.json), [construction walkthrough](09-inside-provision-silo-construction.md)

`command_history` records attempted commands, including rejected ones. To tell whether the Hall order was accepted, inspect the worker’s `orders` for a queued `build` entry. To observe payment, compare crystal immediately before and after the accepted command. The spawned Hall and its `build_progress` show the later construction phase. [Command history and build validation](../scripts/engine/SimEngine.gd)

## Train the Riflemen and decide when to attack

1. **Fill completed, idle production buildings.** Back in `step_player()`, Rush skips the Aether Tap branch and can aim for up to three Muster Halls. The AI also trains Pioneers from idle Colony Hubs toward its worker target. When the army production loop finds a completed Muster Hall with an empty queue, Rush always chooses `rifleman` and calls `issue_command([hall.tag], "train_rifleman")`. The simulation’s `_enqueue_unit_production()` checks the price and available supply and, on acceptance, spends `50` crystal and reserves `1` supply. `_update_structures()` advances training and eventually spawns the Rifleman with a rally move. [Production decisions](../scripts/engine/RTSSkirmishAI.gd), [queue and rally walkthrough](09-inside-rifleman-production.md)
2. **Wait for six live army units.** `step_player()` calls `_attack(pid, army, cfg, false)` after its production decisions. For Hard Rush the threshold is six live non-worker, non-structure units. Queued units reserve supply but are absent from `army`. When the threshold is met, `_attack()` sets `cfg["attacking"] = true`. It then visits each soldier whose order queue is empty, finds the nearest hostile structure to that soldier, and issues `attack_move` to the structure’s map position. Busy soldiers keep their current orders and can be sent on a later decision. With `attacking` set, the AI can send idle reinforcements without waiting to reach the opening threshold again. [Attack decisions](../scripts/engine/RTSSkirmishAI.gd)
3. **Let the unit execute the attack.** `SimEngine.issue_command()` stores the `attack_move` order. During `_update_unit_orders()`, that branch calls `_find_best_attack_target()` for nearby enemies. It can take an engagement on the way or follow the path toward the ordered destination. The destination guides movement and the local target query picks engagements. [Attack-move execution](../scripts/engine/SimEngine.gd), [Rifleman combat walkthrough](10-inside-a-rifleman-attack.md)

<details>
<summary>Editable Mermaid call sequence</summary>

```mermaid
sequenceDiagram
    participant S as SimEngine
    participant C as RTSCommanderAI
    participant A as RTSSkirmishAI
    S->>C: _load_skirmish() calls set_skirmish_directive(2, hard, rush)
    loop Every eighth simulation tick
        S->>C: _step_single_tick() calls step_ai()
        C->>A: step_player(2, cfg)
        opt Decision due at cfg.next_tick
            A->>A: Count units, pending builds, and available supply
            alt Low supply and no pending Silo
                A->>A: _build(workers, silo, base)
                A->>S: issue_command(build_silo) when affordable and a site exists
            else No Muster Hall yet
                A->>A: _build(workers, muster_hall, base)
                A->>S: issue_command(build_muster_hall) checks completed Silo
            else Later production and attack decisions
                opt Completed Hall has an empty queue
                    A->>S: issue_command(train_rifleman) → _enqueue_unit_production()
                    Note over S: Subsequent _update_structures() calls train and spawn units
                end
                A->>A: _attack() checks live army count and each soldier’s orders
                A->>S: issue_command(attack_move) toward nearest hostile structure
            end
        end
    end
```

</details>

## Lab — Replay the AI opening with seed 6

In a headless `SceneTree` script, wait for the first `process_frame`, then read [`res://scenarios/frontier-hunters.jsonld`](../scenarios/frontier-hunters.jsonld) with `FileAccess.get_file_as_string()` and `JSON.parse_string()`. Set `seed = 6`, `difficulty = "hard"`, and `strategy = "rush"` on the scenario dictionary and call `SimEngine.load_scenario_dict(data)`. Submit no commands for player 1. Advance with `SimEngine.step_ticks(1)` and follow seat 2 in the unit dictionaries, `production_queue`, and `command_history`. The production queue can already have `TICK_DT` progress by the end of its acceptance tick because AI decisions run before `_update_structures()`. [Headless script setup](../tests/test_frontier_navigation.gd), [existing unattended Hard Rush scenario](../tests/e2e/features/engine/03_frontier_hunters.feature)

The following milestones are from the earlier recording of this opening. Capture a fresh run for exact timings and balances with payment at acceptance.

| Recorded tick | What the AI or simulation did |
| ---: | --- |
| 0 | Seat 2 starts at `(220, 158)` with `50` crystal and `12/15` supply. Seat 1’s Colony Hub is at `(32, 28)`. |
| 169 | The AI’s first crystal delivery raises its balance to `55`. |
| 392 / 466 | The first Silo order is accepted, then the worker starts construction on tick 466. |
| 1160 | The AI attempts its first Muster Hall with `150` crystal. The Silo is unfinished, so the command leaves no build order. |
| 1676 / 1736 / 1873 | The Silo completes and raises capacity from `15` to `23`. The first Hall order is accepted on tick 1736, then construction starts on tick 1873. |
| 4635 / 4744 | The Hall finishes. Its first Rifleman is queued on tick 4744, paying `50` crystal and reserving `1` supply. |
| 5895 | Rifleman `1206` spawns from the first Hall. |
| 8840 | Six Riflemen are alive. Five idle Riflemen, including `1206`, receive `attack_move` toward `(32, 28)`. The sixth is still moving to its rally point. |
| 10666 | Rifleman `1212` records the first AI `weapon_fire` event, hitting a worker encountered on the way to the enemy Hub. |

For a debugger pass, break in `step_player()` on a due decision and watch `cfg.next_tick`, `p.crystal`, `p.supply_used`, and the structure counts. Step into `_build()` to see what site it tries, then stop in `_attack()` to inspect the live army count and the individual soldier orders.
