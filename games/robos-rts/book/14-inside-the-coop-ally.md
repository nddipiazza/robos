# Inside the Lantern Vault ally’s Borer response

*A source walkthrough for [Chapter 17](17-a-co-op-defense-mission.md)*

A Vault Borer forces the ally to choose between covering the Lantern Temple and hunting a stationary siege unit. The tactical pass chooses the squad’s objective. A faster ranged micro pass can give one Rifleman a different immediate order based on its nearest visible threat and weapon cooldown.

![Two Lantern Vault ally decisions. The combat pass responds to a stationary Borer using visible contacts and temple-defense priorities. The economy pass clears an expansion rock and pays on accepting the build order.](images/coop-ally-response-and-expansion-v2.png)

## From a scheduled Borer to a squad order

| Order | GDScript function | What it does |
| --- | --- | --- |
| 1 | `SimEngine._step_single_tick()` → `RTSCoopMission.before_tick()` → `_execute_scheduled_event()` | On the scheduled tick, the director reads the boss entry’s lane and tier. The AI seat gets its turn after the mission director has run. |
| 2 | `_spawn_vault_borer()` → `_spawn_raider()` → `SimEngine.spawn_unit()` | The director picks a vacant battery position, creates the unit for the raider seat, scales HP and shields, makes it stationary, and tracks its tag as an active boss. |
| 3 | `RTSCommanderAI.step_ai()` → `_run_stutter_step_kite()` | The simulation calls `step_ai()` every eight ticks. In the `coop_partner` branch, micro runs first on multiples of 16 if no camera order is pending. A Rifleman already on screen can engage when the Borer is close enough. |
| 4 | `RTSSkirmishAI.step_coop_partner()` → `RTSCommanderAI.update_sc2_intel()` | When the decision is due, the AI gathers its army and economy and refreshes visible contacts and remembered positions. An on-camera inspection sets `is_borer`. A new off-camera contact can initially be recorded as unknown. |
| 5 | `_step_coop_tactical_sc2()` | It compares the known Borers by distance from this seat’s guard position. If a non-Borer raider is within 68 units of the temple, it prioritizes the sanctuary fight. Otherwise the closest known Borer takes priority. If the HUD reports an active boss and the seat has no identified Borer, the AI can send a search squad down a battery spoke. |
| 6 | `_coop_dispatch_human_order()` → `RTSCommanderAI.issue_order()` → `SimEngine.issue_command()` | The tactical pass sends eligible troops that are still on another assignment an `attack_target` with the live visible Borer’s tag. A remembered position can get an `attack_move`. A command needing a camera pan becomes `pending_order` for a retry. |
| 7 | `SimEngine._step_unit_order()` → `_begin_attack_on()` → `_execute_weapon_hit()` | The engine executes the resulting order. In range, the Rifleman winds up, resolves the hit, and enters recovery. See the [Rifleman combat trace](10-inside-a-rifleman-attack.md) for the weapon and tracer. |

[Mission director](../scripts/engine/RTSCoopMission.gd), [commander and camera](../scripts/engine/RTSCommanderAI.gd), [ally macro and tactics](../scripts/engine/RTSSkirmishAI.gd), [simulation](../scripts/engine/SimEngine.gd)

### Follow one Rifleman through a later micro pass

`_run_stutter_step_kite()` collects the seat’s on-camera Riflemen and Breachers and gathers visible hostile mobile units within 25 map units of at least one of them. The simulation represents the stationary Borer as a non-structure unit, so it can appear in that scan. Each Rifleman considers its closest eligible enemy within 24 units.

- **Recovering and closer than 9.5 units.** If the Rifleman is in backswing or has more than 0.08 seconds of weapon cooldown, micro calls `issue_order()` with a move five units away from the closest enemy.
- **Ready and idle.** At 0.05 seconds of cooldown or less, micro can issue `attack_target` to the closest enemy if this Rifleman is targeting something else. A closer raider can draw the Rifleman’s attention away from the Borer.
- **Surge.** The co-op branch asks micro to use Surge at 15 units or closer if the soldier has over 20 HP and no active Surge. The engine checks whether that unit can use the ability before accepting it.

Each pass reads the unit’s actual attack state. A squad order can survive a pass when none of the individual conditions applies. Since micro runs before tactics on ticks where both run, the final order also depends on whether tactics issues a fresh command for that unit afterward. [Micro routine and order checks](../scripts/engine/RTSCommanderAI.gd), [tick order](../scripts/engine/SimEngine.gd)

## How does it know to expand?

1. **Choose a natural.** `_coop_target_expansion()` checks authored candidates. Seat 1 prefers north at `(246, 152)` and seat 2 prefers east at `(328, 234)`. Each can fall back to the other candidate. The function filters out known occupied sites, checks for the site’s destructible rock, and checks visible placement geometry.
2. **Clear the blocker between fights.** `_step_coop_tactical_sc2()` reaches its expansion branch after the immediate defense and alert branches. From 115 game seconds, with no second hall and an army of at least four for the Meridian ally, it can order eligible troops to `attack_target` the visible expansion rock.
3. **Schedule the Hub.** For Meridian, `_step_coop_macro_sc2()` checks again for a second hall. From 135 game seconds, it can pursue a rock-free site with a completed Muster Hall. The supply branch can win this decision first. The ally earmarks 400 crystal while preparing the expansion and avoids commissioning a second builder when one is already assigned.
4. **Send a Pioneer and pay.** `_coop_build_human()` can first send a Pioneer to reveal the site. For a visible legal site it chooses the nearest available or harvesting worker and routes `build_colony_hub` through `_coop_dispatch_human_order()`. Acceptance debits 400 crystal. `_has_funded_expansion()` then lets the macro policy compute its training budget from the remaining bank. The pending build refunds its payment if canceled before a foundation appears.

Vaelis and Neral use the same site-selection and order-dispatch pattern through `_step_coop_macro_vaelis()` and `_step_coop_macro_neral()`. Their faction-specific thresholds are 125 game seconds and a completed Hatchling Pool for Vaelis’s 300-crystal Brood Nest, and 130 seconds and a completed Waystone or Transit Waystone for Neral’s 400-crystal Heartstone. [Expansion policy](../scripts/engine/RTSSkirmishAI.gd), [immediate construction payment and cancellation](09-inside-provision-silo-construction.md)

<details>
<summary>Editable Mermaid sequence</summary>

```mermaid
sequenceDiagram
    participant D as RTSCoopMission
    participant A as RTSCommanderAI
    participant T as RTSSkirmishAI
    participant S as SimEngine
    S->>D: before_tick() → _execute_scheduled_event() → _spawn_vault_borer()
    D->>S: _spawn_raider() → spawn_unit()
    S->>A: step_ai() on every eighth tick
    opt Tick divisible by 16 and camera clear
        A->>S: _run_stutter_step_kite() → issue_order() → issue_command()
    end
    A->>T: step_coop_partner() when due
    T->>A: update_sc2_intel()
    alt Visible Borer has tactical priority
        T->>A: _step_coop_tactical_sc2() → _coop_dispatch_human_order() → issue_order(attack_target)
        A->>S: issue_command() → _step_unit_order()
    else Quiet expansion window
        T->>A: _step_coop_tactical_sc2() → issue_order(attack_target rock)
        T->>A: Later macro pass → _coop_target_expansion() → _coop_build_human()
        A->>S: issue_command(build_colony_hub) → debit crystal and queue
    end
```

</details>

## Lab — Observe the tactical order and one micro decision

The focused headless fixture loads [`lantern-vault-ravine.jsonld`](../scenarios/lantern-vault-ravine.jsonld) on Medium with seed 82 and pauses the clock. It calls the production `_spawn_vault_borer()` for a tier-1 SW Borer. To isolate the decision, it places two seat-2 Riflemen 9 and 15 units along the line from the Borer toward the temple, rebuilds vision with `_refresh_vision()`, and points the AI camera at the Borer with `RTSCommanderAI._view(2).center = borer.pos`. Set `record_orders = true` to inspect the commands accepted through the AI interface.

| Step measured on Godot 4.8 | Result |
| --- | --- |
| `update_sc2_intel(2)` | The seat identifies Borer `1140` at `(146, 334)`, about 151.33 units from the temple. |
| `_step_coop_tactical_sc2(2, {}, [close, second], [], intel)` | Riflemen `1141` and `1142` receive `attack_target` for `1140`. |
| Later micro decision isolated with `close.attack_state = "backswing"` and `close.weapon_cooldown = 0.2` | Calling `_run_stutter_step_kite(2, false, true)` redirects `1141` five units away to approximately `(155.81, 324.01)`. The second Rifleman keeps its Borer order. |

For a full match trace, watch the same functions from `RTSCoop.start_match()` and compare their actual call ticks with the focused fixture. The fixture invokes the tactical and micro routines separately to inspect their decisions. [Mission test setup](../tests/test_coop_mission.gd), [camera and fog regression](../tests/test_replay_system.gd)
