# Chapter 14 — How the built-in AI commands opponents and allies

Starfall Command’s built-in AI is GDScript that reads match state and follows rules on the simulation clock. A Frontier Hunters opponent has a base and pays to build an army. The Lantern Vault’s raiders arrive on a mission schedule. A co-op AI ally commands a player seat, runs that seat’s economy, and helps defend the temple. All three depend on `SimEngine` to execute unit movement and resolve combat.

![Three paths into the shared simulation. The skirmish opponent builds and attacks through step_player, co-op raiders spawn from before_tick, and the co-op ally uses step_coop_partner plus ranged micro.](images/built-in-ai.png)

## Where decisions run

`SimEngine._step_single_tick()` advances the 64 Hz game clock. In co-op it calls `RTSCoopMission.before_tick()` first, which can spawn a scheduled wave. After refreshing navigation as needed and rebuilding the nearby-unit lookup, it calls `RTSCommanderAI.step_ai()` every eighth tick. The commander dispatches enabled entries from `player_directives`. Then the simulation advances production, processes unit orders, resolves movement, and checks the match result. Only the game authority runs these decisions during networked co-op. [Tick order](../scripts/engine/SimEngine.gd), [commander dispatch](../scripts/engine/RTSCommanderAI.gd), [authority and snapshots](16-inside-a-guest-move.md)

| Controller | What it reads | What it produces |
| --- | --- | --- |
| **Skirmish opponent** — `step_ai()` → `step_player()` | Its units, pending builds, economy, strategy, and enemy structures | Harvest and `attack_move` orders, plus resource-funded construction and training. |
| **Co-op raiders** — `before_tick()` → `_execute_scheduled_event()` | Time, authored waves, lane geometry, difficulty, and mutators | Mission-spawned units with temple-advance, breach, or siege orders. |
| **Co-op AI ally** — `step_ai()` → `step_coop_partner()` and `_run_stutter_step_kite()` | Its seat’s economy, available units, temple position, nearby enemies, and weapon state | Reinforcements paid for by its seat, defensive positions, interceptions, and ranged micro. |

<details>
<summary>Editable Mermaid architecture diagram</summary>

```mermaid
flowchart TD
    tick["SimEngine._step_single_tick() · 64 Hz"]
    tick -->|Co-op, every tick| before["RTSCoopMission.before_tick()"]
    tick -->|Every eighth tick| director["RTSCommanderAI.step_ai()"]
    before --> raid["_execute_scheduled_event() · spawn and direct raiders"]
    director -->|skirmish directive| rival["RTSSkirmishAI.step_player()"]
    director -->|Co-op micro when due and on camera| micro["_run_stutter_step_kite()"]
    micro --> ally["RTSSkirmishAI.step_coop_partner()"]
    director -->|Other co-op decision ticks| ally
    rival --> cmd["SimEngine.issue_command()"]
    ally --> cmd
    micro --> cmd
    cmd --> shared["Production, unit orders, steering, and combat"]
    raid --> shared
    shared --> result["_check_match_result() · co-op after_tick()"]
```

</details>

## The skirmish opponent builds a base and sends an army

`SimEngine._load_skirmish()` starts both seats with a Colony Hub, 12 Pioneers, and 50 crystal. It enables seat 2 with `set_skirmish_directive()`. In `step_player()`, the `next_tick` field limits how often the AI makes decisions. On a due tick it groups its workers, army, and buildings, counts unstarted build orders alongside existing structures, and checks what it can afford. `_build()` searches legal sites with `can_place_structure()` and picks an idle or harvesting worker. `SimEngine.issue_command()` and the build handler enforce prerequisites and charge when a worker build order is accepted. [Skirmish setup](../scripts/engine/SimEngine.gd), [build decisions](../scripts/engine/RTSSkirmishAI.gd)

The opening checks supply, then whether a Muster Hall exists or is pending. Later choices depend on the strategy. **Rush** skips the Aether Tap branch and trains Riflemen. **Balanced** adds gas and can mix in Breachers. **Siege** pursues a Workshop and Howitzers. **Economy** trains more workers and can save for an expansion. The absence of a Colony Hub makes `step_player()` send remaining troops through `_attack()` in desperate mode. [Strategy branches](../scripts/engine/RTSSkirmishAI.gd)

| Difficulty | Ticks between skirmish decisions | Base worker target | Effect on opening attack threshold |
| --- | ---: | ---: | --- |
| Easy | 256 | 14 | Adds 6 live army units to the strategy threshold. |
| Normal | 128 | 20 | Uses the strategy threshold. |
| Hard | 64 | 24 | Uses the strategy threshold and can prioritize more production. |

The strategy thresholds are **6** for Rush, **10** for Balanced, **12** for Siege, and **18** for Economy. `_attack()` counts live army units, then sends idle soldiers with `attack_move` toward each soldier’s nearest hostile structure. Once it sets `cfg.attacking`, idle reinforcements can keep advancing even if casualties bring the army below the opening threshold. Build and training costs, combat stats, and starting assets come from the same rules and definitions used by the player. [Attack policy](../scripts/engine/RTSSkirmishAI.gd), [measured Hard Rush opening](14-inside-the-skirmish-ai-opening.md)

## The Lantern Vault spawns and directs raiders

`RTSCoopMission` builds its schedule from the selected difficulty and lane definitions. `before_tick()` updates the warnings and calls `_execute_scheduled_event()` when an event is due. That function sends the authored forces through `_spawn_archetype_force()` and creates stationary Borers through `_spawn_vault_borer()`. `_spawn_raider()` creates units for seat 3 and applies difficulty scaling. Ground raiders can be directed to breach rocks or advance on the temple. `after_tick()` records temple HP and resolves victory or defeat. [Wave controller](../scripts/engine/RTSCoopMission.gd), [mutators](../scripts/engine/RTSCoopMutators.gd), [earlier Wave 1 trace](15-inside-a-lantern-vault-wave.md)

There is another layer of behavior inside the units. `_step_unit_order()` can call `_find_best_attack_target()` when a unit is idle, holding position, or executing an attack-move. The target query uses nearby hostile units from the spatial grid, checks range as applicable, and scores targets by type, proximity, and health. `_begin_attack_on()` starts the windup once the unit can fire. These rules also apply to human-controlled units. A raider with a temple destination may therefore engage a defender on the way, and an idle human-owned Rifleman can fire before its player gives an attack order. [Target selection and attack state](../scripts/engine/SimEngine.gd), [Rifleman combat trace](10-inside-a-rifleman-attack.md)

## The AI ally takes a seat and defends the objective

### Activation and handoff

`RTSCoopSession.start_match()` enables seat 2 with `RTSCommanderAI.set_coop_partner()` when starting solo. In a networked or dedicated game, `_configure_authority_ai()` enables AI for any unfilled commander seat. `set_coop_partner()` installs a `coop_partner` directive, updates the commander name and `match_state.ai_seats`, and gives idle workers a harvest order. It uses the existing seat, units, and resources. [Session setup](../scripts/RTSCoopSession.gd), [seat configuration](../scripts/engine/RTSCommanderAI.gd)

| Situation | What the session does |
| --- | --- |
| A guest leaves a direct game | Host `_on_peer_disconnected()` assigns the AI to seat 2 and continues the match on the host. |
| One player leaves a dedicated room | The dedicated authority assigns the departed seat to AI while the other player remains. When both seats leave, the worker records `all_players_disconnected`. |
| The host drops from a direct game | On the remaining guest, `_continue_after_host_drop()` adopts the most recent snapshot positions, restores empty path caches where needed, clears replica mode, and marks navigation dirty. The remaining commander stays in seat 2. The guest process resumes local simulation with AI in seat 1. |

### Macro, tactics, and micro

`RTSCommanderAI.step_ai()` dispatches the co-op seat. On every 16th tick with no camera order pending, it runs `_run_coop_howitzer_breach_escape()` and `_run_stutter_step_kite()` before calling `step_coop_partner()`. `step_coop_partner()` uses `next_tick` to pace decisions. The default decision intervals are 48 ticks for Easy, 24 for Normal, and 16 for Hard. A pending camera order can change the schedule.

On a due cycle, the AI gathers its roster, reads fog-limited contacts, and alternates whether `_step_coop_macro_sc2()` or `_step_coop_tactical_sc2()` goes first. The macro pass assigns workers and buys buildings and reinforcements from its own bank. The tactical pass balances temple defense, a visible or remembered Vault Borer, expansion rock clearance, and guard positions. Micro handles individual ranged units using their local contacts and weapon state. [Ally policy](../scripts/engine/RTSSkirmishAI.gd), [micro dispatch](../scripts/engine/RTSCommanderAI.gd)

Follow the exact calls, measured targeting and retreat orders, and the rules for a second Colony Hub in [Inside the Lantern Vault ally’s Borer response](14-inside-the-coop-ally.md).

## Exercise one behavior with a scenario directive

Mechanics scenarios can declare `directives` with a player and mode. `RTSCommanderAI.configure_from_scenario()` loads those entries and `step_ai()` dispatches the selected routines. This makes small encounters useful for inspecting a single AI rule with a known starting position and roster. The skirmish loader and co-op session set their own commander directives for full matches. [Directive routing](../scripts/engine/RTSCommanderAI.gd), [scenario loading](../scripts/engine/SimEngine.gd)

| Scenario | Behaviors you can trace |
| --- | --- |
| [Stutter-step micro](../scenarios/stutter-step-micro.jsonld) | `stutter_step_kite` adjusts ranged attacks during recovery. `swarm_rush` sends the idle opposing army on `attack_move`. |
| [Phase-step and cliff-walker encounter](../scenarios/phase-step-spire-walker-vs-monsters.jsonld) | `phase_skirmisher_micro` can use Charge on Sunblades and move low-shield Skirmishers back with Phase Step. |
| [Howitzer canyon defense](../scenarios/howitzer-canyon-defense.jsonld) | `emplace_defend` orders the owning side’s mobile Howitzers to emplace when that directive runs. |
