# Inside a Rifleman attack

*A source walkthrough for Chapter 10*

This fixture describes the renderer at the [original walkthrough revision](https://github.com/nddipiazza/robos/tree/3ef5d6015fdf3e4e70da2b2583cd4248498fcb85/games/robos-rts). For the current renderer’s muzzle socket, recoil, and tracer timing, see [Animate troop weapons](10-troop-weapon-animations.md).

Order one Rifleman to attack an enemy Provision Silo. Follow the same attacker and target tags through the command, the fixed simulation ticks, and the effect on screen. **The simulation applies damage when the windup expires.** The tracer you see is a short-lived mesh created after that hit has already been resolved.

![A Rifleman attack starts with target selection and a queued order. Fixed ticks advance the windup and resolve damage. The projectile_fired signal then creates a tracer and bursts that fade over rendered frames.](images/rifleman-combat.png)

## From right-click to windup

1. **Store the target.** In [`RTSMain.gd`](../scripts/RTSMain.gd), `_unhandled_input()` converts the right-click to map coordinates and calls `_issue_smart_right_click()`. It uses `_unit_at_screen()` or a nearby-unit fallback to pick a target, then calls `SimEngine.is_attackable()`. `_issue_order()` dispatches `attack_target` with the selected Rifleman’s tag and the Silo’s tag. `SimEngine.issue_command()` stores `{ "type": "attack_target", "target_tag": … }` in the Rifleman’s `orders`. An ordinary right-click replaces the previous order and path. [Input and target selection](../scripts/RTSMain.gd), [command queue](../scripts/engine/SimEngine.gd)
2. **Check the target and range each time the order is evaluated.** `_step_single_tick()` calls `_update_unit_timers()` before `_update_unit_orders()`. The `attack_target` branch looks up the queued tag and removes the order if the target is gone. Otherwise it gets the weapon range with `_get_weapon_range()` and compares it to `_edge_distance()`, which subtracts both unit radii from the center-to-center distance. If the target is out of range, a mobile Rifleman calls `_approach_target()` and can try the same order again on a later tick. An explicit target comes from the order. An idle unit or an attack-moving unit instead uses `_find_best_attack_target()` to score nearby candidates. [Order processing and range](../scripts/engine/SimEngine.gd), [movement walkthrough](07-inside-a-simulation-tick.md)
3. **Start the windup.** Once the target is in range, `_update_unit_orders()` calls `_begin_attack_on()`. It zeros velocity, turns the Rifleman toward the Silo, and checks `weapon_cooldown`. With the weapon ready, it sets `attack_state = "windup"`, copies the target tag into `attack_target_tag`, and starts `attack_state_timer` from the weapon’s `damage_point`. The Rifleman’s R-9 Carbine has a base range of `12.5`, a `0.05 s` windup, a `0.30 s` backswing, and a cooldown period of `0.61 s`. These are game seconds. Surge modifies the windup and the rate at which cooldown counts down. [Rifleman weapon data](../config/units.json), [attack state and timers](../scripts/engine/SimEngine.gd)

## From windup to damage and recovery

1. **Finish the windup on a later tick.** `_update_unit_orders()` checks the `windup` state before reading the order queue. If the locked target is still alive, it updates `facing` and subtracts `TICK_DT` from the timer. When the timer reaches zero or below, it calls `_execute_weapon_hit()`. The range check happens when starting the windup. This branch follows the locked target by tag and checks that it still exists. A new `move` order can cancel the windup before it fires. [Windup and cancellation](../scripts/engine/SimEngine.gd)
2. **Apply the hit.** `_execute_weapon_hit()` reads the weapon data and calls `_apply_damage_to_target()`. That helper applies attribute bonuses and damage multipliers, emits `unit_damaged`, then subtracts shields first and armor from damage that reaches HP. In this fixture the Carbine deals `6` base damage, the Silo has no shields and `1` armor, so the hit removes `5` HP. On a lethal hit the helper removes the target from `units`, marks navigation dirty for a destroyed structure, recomputes supply, and emits `unit_destroyed`. [Hit resolution and death](../scripts/engine/SimEngine.gd)
3. **Publish the shot.** `_execute_weapon_hit()` records a `weapon_fire` event with the tick, tags, shot endpoints, and weapon name in `recent_events`. It then emits `projectile_fired` with the map positions and effect information. After `_execute_weapon_hit()` returns, `_update_unit_orders()` sets the weapon cooldown and moves the Rifleman into `backswing`. Later ticks can clear backswing while cooldown is still positive. The next shot starts once the remaining attack order is eligible again and cooldown has elapsed. [Event and recovery code](../scripts/engine/SimEngine.gd)

You can see the write order in the first shot’s signals. At `unit_damaged`, the Silo still has `10` HP. At `projectile_fired` on that same tick, it has `5` HP. Listen to the first signal for the damage notification and inspect the second to see the resolved shot.

## The projectile on screen

`RTSWorld3D._ready()` connects the simulation’s `projectile_fired` signal to `_on_projectile_fired()`. The handler has an effect cap and skips shots with both endpoints outside the view margin. For the Rifleman it lifts the start point `1.3` units and the end point `1.0` unit above terrain, makes a thin `BoxMesh` spanning the two 3D points, and calls `_spawn_burst()` at each end. The mesh covers the whole shot immediately. The simulation has already handled whether the target survived. [Projectile effect](../scripts/RTSWorld3D.gd)

On graphical frames, `RTSMain._process(delta)` calls `RTSWorld3D.sync_3d_entities()`, which calls `_update_fx(delta)`. During ordinary play that function fades the tracer’s alpha and frees the effect after its `0.16 s` lifetime. A local headless test can receive the same shot signal without building the view. In co-op, the host resolves the hit and includes recent events in its snapshots. On the guest, `_apply_snapshot()` updates the replicated state and re-emits `projectile_fired` for new event IDs so the same view code can draw them. [Frame update](../scripts/RTSMain.gd), [effect lifetime](../scripts/RTSWorld3D.gd), [co-op event replay](../scripts/RTSCoopSession.gd)

<details>
<summary>Editable Mermaid call sequence</summary>

```mermaid
sequenceDiagram
    participant I as RTSMain input
    participant S as SimEngine
    participant V as RTSWorld3D effects
    I->>I: _unhandled_input() → _issue_smart_right_click() → _issue_order()
    I->>S: issue_command() queues attack_target with target tag
    Note over S: Tick 1 through _step_single_tick()
    S->>S: _update_unit_timers() → _update_unit_orders()
    S->>S: _get_weapon_range() and _edge_distance()
    S->>S: _begin_attack_on() sets windup and locks target tag
    Note over S: Ticks 2–5 subtract TICK_DT in _update_unit_orders()
    S->>S: _execute_weapon_hit() → _apply_damage_to_target()
    S->>S: Emit unit_damaged, update shield and HP, remove target if lethal
    S->>S: Append weapon_fire to recent_events
    S->>V: projectile_fired → _on_projectile_fired()
    V->>V: Place tracer mesh and call _spawn_burst() at both ends
    S->>S: After hit returns, set weapon_cooldown and enter backswing
    Note over V: On rendered frames, sync_3d_entities() calls _update_fx()
    V->>V: Fade and remove tracer
```

</details>

## Lab — Verify exactly when the Rifleman fires

Save the following as `rifleman-trace.jsonld` and launch with `godot --path games/robos-rts -- --scenario=/absolute/path/rifleman-trace.jsonld`. Select the Rifleman and right-click the Silo. The Silo starts with `10` HP so the example finishes in two hits. It begins `5.35` map units away by `_edge_distance()`, within the Carbine’s `12.5` range.

```json
{
  "seed": 42,
  "map": {"width": 64, "height": 40},
  "units": [
    {"type": "rifleman", "owner": 1, "x": 12, "y": 16},
    {"type": "silo", "owner": 2, "x": 20, "y": 16, "hp": 10}
  ]
}
```

For exact tick numbers, load the fixture in a headless script after the first `process_frame`. Capture the `rifleman` and `silo` dictionaries from `SimEngine.units`. Call `SimEngine.issue_command([rifleman.tag], "attack_target", silo.pos, silo.tag)` at tick 0 and advance with `SimEngine.step_ticks(1)`. Watch `attack_state`, `attack_state_timer`, `weapon_cooldown`, and the target’s HP. Set a breakpoint in `_execute_weapon_hit()` to inspect the boundary between damage and the shot signal. [Headless script setup](../tests/test_frontier_navigation.gd)

| Tick measured on Godot 4.8 | Rifleman state | Silo and effect |
| --- | --- | --- |
| 0 | Order queued | `10` HP. No shot. |
| 1 | Windup starts with `0.050000 s` left | `10` HP. |
| 4 | Windup has `0.003125 s` left | `10` HP. No tracer. |
| 5 | First hit, then `0.30 s` backswing and `0.61 s` cooldown | `5` HP. One tracer and two bursts. |
| 25 | Back to `idle` with `0.2975 s` of cooldown left | Still `5` HP. The target order remains queued. |
| 45 | Cooldown reaches zero and the second windup starts | Still `5` HP. |
| 49 | Second hit resolves | `0` HP. `unit_destroyed` fires before the second `projectile_fired`. |
| 70 | The old target order is removed after recovery | The target tag is absent from `units`. |

To see the two clocks separately, pause between simulation steps in the debugger and inspect the shot event’s `tick`. In the view, track the tracer in `active_fx`. Its lifetime runs from the frame delta during ordinary play, while the weapon’s state advances from `TICK_DT`. The headless view probe for this trace confirmed that `0.08 s` of view updates faded the beam to half alpha and a further `0.081 s` removed it.
