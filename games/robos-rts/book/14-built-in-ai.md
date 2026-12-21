# Chapter 14 — How the built-in AI commands opponents and allies

Starfall Command’s built-in AI is GDScript that reads match state and follows rules on the simulation clock. A Frontier Hunters opponent has a base and pays to build an army. The Lantern Vault’s raiders arrive on a mission schedule. A co-op AI ally commands a player seat, runs that seat’s economy, and helps defend the temple. All three depend on `SimEngine` to execute unit movement and resolve combat.

![Three paths into the shared simulation. The skirmish opponent builds and attacks through step_player, co-op raiders spawn from before_tick, and the co-op ally uses step_coop_partner plus ranged micro.](images/built-in-ai.png)

## Where decisions run

`SimEngine._step_single_tick()` advances the 64 Hz game clock. In co-op it calls `RTSCoopMission.before_tick()` first, which can spawn a scheduled wave. After refreshing navigation as needed and rebuilding the nearby-unit lookup, it calls `RTSCommanderAI.step_ai()` every eighth tick. The commander dispatches enabled entries from `player_directives`. Then the simulation advances production, processes unit orders, resolves movement, and checks the match result. Only the game authority runs these decisions during networked co-op. [Tick order](../scripts/engine/SimEngine.gd), [commander dispatch](../scripts/engine/RTSCommanderAI.gd), [authority and snapshots](16-inside-a-guest-move.md)

| Controller | What it reads | What it produces |
| --- | --- | --- |
| **Skirmish opponent** — `step_ai()` → `step_player()` | Its units, pending builds, economy, strategy, and enemy structures | Harvest and `attack_move` orders, plus resource-funded construction and training. |
| **Co-op raiders** — `before_tick()` → `_spawn_wave()` | Time, authored waves, lane geometry, difficulty, and mutators | Mission-spawned units with temple-advance, breach, or siege orders. |
| **Co-op AI ally** — `step_ai()` → `step_coop_partner()` and `_run_stutter_step_kite()` | Its seat’s economy, available units, temple position, nearby enemies, and weapon state | Reinforcements paid for by its seat, defensive positions, interceptions, and ranged micro. |

<details>
<summary>Editable Mermaid architecture diagram</summary>

```mermaid
flowchart TD
    tick["SimEngine._step_single_tick() · 64 Hz"]
    tick -->|Co-op, every tick| before["RTSCoopMission.before_tick()"]
    tick -->|Every eighth tick| director["RTSCommanderAI.step_ai()"]
    before --> raid["_spawn_wave() · assign raider orders"]
    director -->|skirmish directive| rival["RTSSkirmishAI.step_player()"]
    director -->|coop_partner directive| ally["RTSSkirmishAI.step_coop_partner()"]
    director -->|After ally macro call| micro["_run_stutter_step_kite()"]
    rival --> cmd["SimEngine.issue_command()"]
    ally --> cmd
    micro --> cmd
    cmd --> shared["Production, unit orders, steering, and combat"]
    raid --> shared
    shared --> result["_check_match_result() · co-op after_tick()"]
```

</details>

## The skirmish opponent builds a base and sends an army

`SimEngine._load_skirmish()` starts both seats with a Colony Hub, 12 Pioneers, and 50 crystal. It enables seat 2 with `set_skirmish_directive()`. In `step_player()`, the `next_tick` field limits how often the AI makes decisions. On a due tick it groups its workers, army, and buildings, counts unstarted build orders alongside existing structures, and checks what it can afford. `_build()` searches legal sites with `can_place_structure()` and picks an idle or harvesting worker. `SimEngine.issue_command()` and the build handler enforce prerequisites and charge for construction when it starts. [Skirmish setup](../scripts/engine/SimEngine.gd), [build decisions](../scripts/engine/RTSSkirmishAI.gd)

The opening checks supply, then whether a Muster Hall exists or is pending. Later choices depend on the strategy. **Rush** skips the Aether Tap branch and trains Riflemen. **Balanced** adds gas and can mix in Breachers. **Siege** pursues a Workshop and Howitzers. **Economy** trains more workers and can save for an expansion. The absence of a Colony Hub makes `step_player()` send remaining troops through `_attack()` in desperate mode. [Strategy branches](../scripts/engine/RTSSkirmishAI.gd)

| Difficulty | Ticks between skirmish decisions | Base worker target | Effect on opening attack threshold |
| --- | ---: | ---: | --- |
| Easy | 256 | 14 | Adds 6 live army units to the strategy threshold. |
| Normal | 128 | 20 | Uses the strategy threshold. |
| Hard | 64 | 24 | Uses the strategy threshold and can prioritize more production. |

The strategy thresholds are **6** for Rush, **10** for Balanced, **12** for Siege, and **18** for Economy. `_attack()` counts live army units, then sends idle soldiers with `attack_move` toward each soldier’s nearest hostile structure. Once it sets `cfg.attacking`, idle reinforcements can keep advancing even if casualties bring the army below the opening threshold. Build and training costs, combat stats, and starting assets come from the same rules and definitions used by the player. [Attack policy](../scripts/engine/RTSSkirmishAI.gd), [measured Hard Rush opening](14-inside-the-skirmish-ai-opening.md)

## The Lantern Vault spawns and directs raiders

`RTSCoopMission.begin()` combines the authored `WAVES` roster with the map’s `raid_lanes`. `before_tick()` issues forecasts and warnings, then `_spawn_wave()` distributes the roster across the configured ground and air lanes. `_spawn_raider()` creates the raiders for seat 3 and applies difficulty and mutator parameters such as health, damage, or attack speed. `_spawn_lane_unit()` gives them `attack_move` toward the temple and can prepend a rock-breach order. `_spawn_battery()` gives a Vault Borer an explicit temple target. Later, `after_tick()` records temple HP and resolves victory or defeat. [Wave controller](../scripts/engine/RTSCoopMission.gd), [mutator definitions](../scripts/engine/RTSCoopMutators.gd), [measured Wave 1 trace](15-inside-a-lantern-vault-wave.md)

There is another layer of behavior inside the units. `_update_unit_orders()` can call `_find_best_attack_target()` when a unit is idle, holding position, or executing an attack-move. The target query uses nearby hostile units from the spatial grid, checks range as applicable, and scores targets by type, proximity, and health. `_begin_attack_on()` starts the windup once the unit can fire. These rules also apply to human-controlled units. A raider with a temple destination may therefore engage a defender on the way, and an idle human-owned Rifleman can fire before its player gives an attack order. [Target selection and attack state](../scripts/engine/SimEngine.gd), [Rifleman combat trace](10-inside-a-rifleman-attack.md)

## The AI ally takes a seat and defends the objective

### Activation and handoff

`RTSCoopSession.start_match()` enables seat 2 with `RTSCommanderAI.set_coop_partner()` when starting solo. In a networked or dedicated game, `_configure_authority_ai()` enables AI for any unfilled commander seat. `set_coop_partner()` installs a `coop_partner` directive, updates the commander name and `match_state.ai_seats`, and gives idle workers a harvest order. It uses the existing seat, units, and resources. [Session setup](../scripts/RTSCoopSession.gd), [seat configuration](../scripts/engine/RTSCommanderAI.gd)

| Situation | What the session does |
| --- | --- |
| A guest leaves a direct game | Host `_on_peer_disconnected()` assigns the AI to seat 2 and continues the match on the host. |
| One player leaves a dedicated room | The dedicated authority assigns the departed seat to AI while the other player remains. When both seats leave, the worker records `all_players_disconnected`. |
| The host drops from a direct game | On the remaining guest, `_continue_after_host_drop()` adopts the most recent snapshot positions, restores empty path caches where needed, clears replica mode, and marks navigation dirty. The remaining commander stays in seat 2. The guest process resumes local simulation with AI in seat 1. |

### Macro — guard, harvest, and reinforce

`RTSCommanderAI.step_ai()` calls `step_coop_partner()` for the allied seat. The ally’s difficulty maps Easy to its Easy profile, Medium to Normal, and Hard, Brutal, or Brutal+ to Hard. Its macro decisions are spaced **96, 64, or 32 ticks** apart on those profiles. On a due tick `step_coop_partner()` gathers the seat’s army and economic state, calls `_defend_coop_temple()` first, then manages workers, construction, and production. It can still defend with a surviving army if its Colony Hub has fallen. [Ally policy and cadence](../scripts/engine/RTSSkirmishAI.gd)

The ally starts idle workers harvesting, can assign workers to a completed Aether Tap, and orders Silos as supply runs low. It can add a Muster Hall or Workshop and pursue a second Colony Hub. It queues Pioneers toward a worker target of **11, 14, or 16** by profile, with a higher target after a second Hub. Its Muster Halls train Riflemen and Breachers, while idle Workshops can train Howitzers if the army has fewer than four and the ally can afford them. The same `issue_command()` and `_enqueue_unit_production()` functions check and charge the ally’s orders against its seat’s resources. [Ally economy and reinforcement rules](../scripts/engine/RTSSkirmishAI.gd), [production walkthrough](09-inside-rifleman-production.md)

### Defense — choose a threat or a guard position

`_defend_coop_temple()` looks for living enemies within **56 map units of the temple**. It picks the nearest Vault Borer if there is one, then gives eligible soldiers a direct `attack_target` against it. Otherwise it uses the nearest raider and can issue `attack_move` to intercept. An emplaced Howitzer has its own branch for when to mobilize. [Temple defense priorities](../scripts/engine/RTSSkirmishAI.gd)

With no local threat, idle ground troops can receive a guard move near the temple, and idle mobile Howitzers in a useful distance band can emplace. The guard position is offset from the temple by `(-10, -4)` for seat 1 or `(8, 10)` for seat 2. At or after 120 game seconds, an army with at least ten units can send idle troops to break a surviving rock at its natural expansion during a lull. [Guard and expansion behavior](../scripts/engine/RTSSkirmishAI.gd)

### Micro — make ranged decisions between macro updates

For `coop_partner`, `step_ai()` calls `_run_stutter_step_kite()` after `step_coop_partner()`. This call arrives every eighth simulation tick even if the macro function returned early because `next_tick` was in the future. It looks for the closest hostile mobile unit to each owned Rifleman or Breacher. The policy can use Surge when an enemy is close and the unit has enough HP, move away from a close enemy during backswing or cooldown, or issue a new `attack_target` when the weapon is ready. The Easy ally profile disables Surge in this routine. [Micro dispatch and rules](../scripts/engine/RTSCommanderAI.gd)

If a ranged ally leaves its guard position, inspect both parts of that decision. The macro policy can assign a temple guard or a Vault Borer target, while the micro policy can issue a fresh target or retreat order for an individual unit. Both use the same order queue. The micro target scan can find hostile mobile units beyond the temple defender’s 56-unit scan area because it searches the match’s living hostile mobiles. [Macro priorities](../scripts/engine/RTSSkirmishAI.gd), [ranged target scan](../scripts/engine/RTSCommanderAI.gd)

## Exercise one behavior with a scenario directive

Mechanics scenarios can declare `directives` with a player and mode. `RTSCommanderAI.configure_from_scenario()` loads those entries and `step_ai()` dispatches the selected routines. This makes small encounters useful for inspecting a single AI rule with a known starting position and roster. The skirmish loader and co-op session set their own commander directives for full matches. [Directive routing](../scripts/engine/RTSCommanderAI.gd), [scenario loading](../scripts/engine/SimEngine.gd)

| Scenario | Behaviors you can trace |
| --- | --- |
| [Stutter-step micro](../scenarios/stutter-step-micro.jsonld) | `stutter_step_kite` adjusts ranged attacks during recovery. `swarm_rush` sends the idle opposing army on `attack_move`. |
| [Phase-step and cliff-walker encounter](../scenarios/phase-step-spire-walker-vs-monsters.jsonld) | `phase_skirmisher_micro` can use Charge on Sunblades and move low-shield Skirmishers back with Phase Step. |
| [Howitzer canyon defense](../scenarios/howitzer-canyon-defense.jsonld) | `emplace_defend` orders the owning side’s mobile Howitzers to emplace when that directive runs. |

## Lab — Observe an ally through the first Vault Borer

Use a headless `SceneTree` script and wait for the first `process_frame`. Get the `RTSCoop`, `RTSCommanderAI`, and `SimEngine` autoloads from `root`. Call `RTSCoop.start_match("medium", 0, 512)` with no networking session. Verify that `match_state.ai_seats` is `[2]` and `is_coop_partner(2)` is true. Step the simulation with `step_ticks(1)` and issue no orders for seat 1. Inspect seat 2’s `player_directives`, queued builds, training queues, and `command_history`. For precise purchase and spawn checks, also read the seat’s balance and listen to `unit_spawned`. [Headless co-op test setup](../tests/test_coop_mission.gd)

| Tick measured on Godot 4.8 | What seat 2 did |
| ---: | --- |
| 8 | The ally queued an Aether Tap, a Pioneer, and a Breacher. The two training orders moved its balance from `425` crystal / `100` aether to `275` / `75`, with supply used rising from `18` to `21`. The Aether Tap was still a build order. The separate ranged routine also issued an attack order against a Skirmisher. |
| 70 | The Aether Tap spawned at 10% progress and charged its construction cost. |
| 712 | An allied unit received a guard `attack_move` to `(116, 102)`, the seat 2 offset from the temple at `(108, 92)`. |
| 6535 | A Rifleman emerged from paid production. |
| 9984 | Wave 4 spawned the first Vault Borer. Allied Rifleman `1152` received `attack_target` for Borer `1181` while the temple remained at `1900` HP. |

To change the opponent’s build preferences or army threshold, start in `step_player()` or `_attack()`. To change the raid schedule or lane mix, edit `RTSCoopMission.gd` or the scenario’s lane data. To change what an ally guards or when it retreats, start in `_defend_coop_temple()` or `_run_stutter_step_kite()`. Verify the selected behavior through accepted commands, queue or unit state, and the resulting in-game action. The co-op regression tests cover solo ally startup and reinforcements, guest disconnect takeover, and the surviving guest continuing with AI after a direct host drops. [Mission and ally test](../tests/test_coop_mission.gd), [network handoff test](../tests/test_coop_network.gd)
