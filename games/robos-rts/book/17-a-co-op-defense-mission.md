# Chapter 17 — Build a co-op defense objective

An **Incoming assault** warning appears while your Pioneers are still mining. You can meet the attackers below the southwest ramp or let the two rock piles buy you time. Either way, you and your partner are defending the same Lantern Temple. In Chapter 16 the skirmish AI built an army for itself. Here a director schedules the enemy assault while an allied AI spends its own resources and fights beside you.

![Fixed-camera gameplay sequence showing the first raiders taking down the southwest gates and climbing the plateau.](images/lantern-vault-sw-ramp-gameplay.webp)

Follow the ringed Sunblade. Its final destination stays near the temple even while it stops at the rocks.

## What you’ll learn

- Find the wave’s warning time, enemy composition and lane in the schedule.
- Follow one raider from its spawn to a normal combat order.
- See when a computer ally defends, pursues a Vault Borer or commits to a second base.

## Keep the mission and unit rules separate

The scenario you opened in Chapter 15 defines a starting battlefield. [RTSCoopMission.gd](../scripts/engine/RTSCoopMission.gd) adds an objective and timers. `begin()` records the temple and constructs the schedule from the scenario and selected settings. It identifies a wave by game time, lane and force specification. That record describes an event for the director. A raider’s attack, movement, target selection and damage use the same simulation as a skirmish unit.

In a solo Co-op game the second seat belongs to the computer. That AI has an economy and normal build and train commands. The director can create scripted enemies at a specified time and place. It has no need to run a competing build order for the scripted force.

## Follow the first southwest assault

```mermaid
flowchart TD
    A["begin → _build_wave_schedule"] --> B["before_tick reads next event"]
    B --> C["14 seconds before: _alert"]
    B --> D["Scheduled time: _execute_scheduled_event"]
    D --> E["_spawn_archetype_force → _spawn_lane_unit"]
    E --> F["_order_raider_advance: attack-move at temple"]
    F --> G["SimEngine: attack blockers and continue"]
    G --> H["after_tick: temple HP and mission outcome"]
```

1. **Read the schedule.** The first `WAVE_SCHEDULE` entry in [`config/lantern-vault-waves.json`](../config/lantern-vault-waves.json) sets `at` to 180 game seconds and names lane `SW`. `_build_wave_schedule()` applies the difficulty shift and resolves alternate patterns. Later events can select lanes from the seeded pattern or split a force across multiple lanes. The [wave schema](../config/starfall.shacl.ttl#L72) checks the authored event fields before you launch.
2. **Warn the commanders.** During `SimEngine._step_single_tick()`, the mission’s `before_tick()` reads the upcoming event. Fourteen game seconds before a major wave it calls `_describe_event()` and `_alert()`, then sets `warned_next`. That flag keeps the same message from appearing every tick.
3. **Place the force.** At the event time `_execute_scheduled_event()` dispatches the spawn entries. `_spawn_archetype_force()` chooses the units for the enemy archetype. `_spawn_lane_unit()` computes rows across the lane entry facing the temple and calls `_spawn_raider()`. The created unit has an integer tag, just as your Rifleman does.
4. **Give it a destination.** `_order_raider_advance()` calls `SimEngine.issue_command()` with command `"attack"`, the temple position and target tag 0. A point with no target tag becomes attack-move. A live target tag would instead ask to attack one specific entity.
5. **Resolve the fight.** `_step_unit_order()` advances the attack-move and looks for enemies in range. A southwest gate rock can interrupt it, then the raider continues after clearing the obstruction. If a raider reaches and hits the temple, the usual combat functions change HP. The director’s `after_tick()` copies that HP to mission state and handles alerts and outcomes.

Read the [southwest breach](13-inside-the-southwest-ramp.md) for the early part of the route, including the time series and the two rocks’ different collapse times. The [earlier West-lane walkthrough](15-inside-a-lantern-vault-wave.md) follows a shot all the way into temple HP on the earlier defensive-basin layout.

## Run only the seconds around the warning

Replaying the entire opening is useful when judging difficulty. For a new warning or spawn rule, jump directly to the clock window where the behavior changes. From the Starfall game folder run the [first-wave probe](labs/chapter-17/trace_first_wave.gd).

```sh
godot --headless --path . --script res://book/labs/chapter-17/trace_first_wave.gd
```

The probe loads the shipping map on Brutal with seed 81. It reads the first scheduled event, seeks to just before the warning, then advances through the event one simulation tick at a time. Seeking starts the fixture at the chosen clock time. It does not simulate three minutes of harvesting, construction or combat.

| Event | Time in this fixture | Evidence |
| --- | --- | --- |
| Schedule read | 3:00 assault scheduled | The first spawn entry names `SW`. |
| Warning arrives | 2:46, tick 10624 | One `notice` for each commander. No troops from Wave 1 yet. |
| Wave arrives | 3:00, tick 11520 | `match_state.wave` advances and a raider’s first `attack_move` points at the temple. |

The warning condition lives in `before_tick()`. The fixture listens to the existing `notice` signal and counts one warning per seat. It looks up a raider by its wave tag and verifies that the command points to the temple’s position. It stops at spawn. Use the ramp test to add the next interval to your trace, when that unit attacks a gate and advances to the plateau.

On a practice branch, change `WARNING_LEAD_SECONDS` in [`config/lantern-vault.json`](../config/lantern-vault.json) from 14.0 to 18.0. Rerun the probe with the original expectation and read the reported warning tick. It should fail specifically because the notice came earlier. Then pass the new expectation as a user argument:

```sh
godot --headless --path . --script res://book/labs/chapter-17/trace_first_wave.gd -- --warning-lead=18
```

Check that the wave and attack-move still occur on the same tick. You’ve separated a change to the player’s warning time from a change to the simulation’s spawn time.

## Watch the ally decide

A Vault Borer is a stationary siege threat. A small force close to the temple can still take priority because it is already in position to damage the objective. When the computer ally sees a Borer and immediate sanctuary defense is clear, it can retarget its eligible troops. Give the ally vision if you want to watch the identified-target branch.

![Diagram showing the allied commander choosing a Borer target or an expansion job, then using normal unit orders.](images/coop-ally-response-and-expansion-v2.png)

1. The scheduled boss entry calls `_spawn_vault_borer()`. The director places the Borer and adds its tag to the active boss list.
2. [RTSCommanderAI.gd](../scripts/engine/RTSCommanderAI.gd) runs `step_ai()`. Its co-op branch calls the allied decision loop. `update_sc2_intel()` makes the contacts the ally can identify available to the next decision.
3. [RTSSkirmishAI.gd](../scripts/engine/RTSSkirmishAI.gd) uses `_step_coop_tactical_sc2()` to weigh a temple fight against the Borer. A visible Borer can get an `attack_target` against its tag. A remembered position can get attack-move. The order still passes through the ally’s camera and normal command checks.
4. The ranged micro pass `_run_stutter_step_kite()` can give an individual Rifleman a different action. Watch its cooldown after a shot. Very close to a threat, the unit can step back while recovering. When the weapon is ready, the same unit can take a new shot. The micro pass can run before a tactical dispatch on the same tick, so inspect the final unit order after both passes.

### How it decides to expand

Read `_coop_target_expansion()` to see which authored site the seat prefers and what can invalidate it. The ally may use an idle stretch to attack the site’s blocking rock. Later its economy checks time, workers, tech, available resources and a place it can build. An acceptable Colony Hub order commits crystal immediately, including when the worker still has to walk there. Cancelling before construction refunds the reserved cost. This keeps the accepted build from losing its funds to a subsequent training command. The [ally source walkthrough](14-inside-the-coop-ally.md) gives the full Borer and expansion order chains.

## Try a one-change mission lab

Start from your Chapter 15 map copy. To study warning and spawn timing, run the southwest test in a debugger and stop after `seek_clock()`. Observe `schedule[event_cursor]` and `match_state.next_wave_lanes`. Keep the full run for the automated check. For a separate manual experiment, change the early warning lead time in a practice edit, play the mission, and compare when the banner appears with when the first unit spawns. Only the warning time should move. If the new warning time is before the time at which you seek, it will fire on the first simulated tick you advance.

```sh
godot --path . --script res://tests/e2e/test_lantern_vault_sw_ramp.gd
godot --headless --path . --script res://tests/test_coop_mission.gd
```

The [southwest ramp test](../tests/e2e/test_lantern_vault_sw_ramp.gd) renders the gate breach. The [co-op mission tests](../tests/test_coop_mission.gd) check wave and objective rules.

## When it goes wrong

- A wave spawns with no warning. Verify the event kind, the lead time and `warned_next` on the last tick before the event. Check whether the fixture jumped across the warning window.
- A raider appears and never arrives. Compare a full route against the partial path toward a still-blocked gate. Check the unit’s acquired target and then its original attack-move goal.
- The temple holds but you lose. Inspect the commander structures as well as `temple_hp`. In this mission losing all of a commander’s qualifying structures can end the match early. Holding to `hold_until` wins if the mission is still playing.

Try delaying the first wave on a practice branch. Predict the warning tick, the spawn tick and the first moment the lead unit can hit a rock. Check the prediction with the focused test’s report.

## Recap

The mission director schedules events and monitors the shared objective. The simulated units still take normal orders, and the ally makes its own tactical and economic decisions. In Chapter 18 you’ll follow a human partner’s order into that same simulation.
