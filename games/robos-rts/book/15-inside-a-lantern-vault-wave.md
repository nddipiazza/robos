# Inside a Lantern Vault wave

*A source walkthrough for Chapter 15*

This trace uses the earlier defensive-basin layout. Chapter 13 follows the map’s revisions and documents the current 480 × 480 Broken Wheel, including its new approach coordinates and opening wave times. [How The Lantern Vault was built](13-map-maker-and-the-lantern-vault.md)

Follow **Wave 1 on Hard**, with seed `81` and no mutators. The first warning names **Southwest Split**. Eight seconds later, ten raiders spawn near that lane’s entry. Follow one of the Bile Crawlers by tag to see how its initial order turns into a hit on the Lantern Temple, even after the next waves have started.

![Wave 1 uses the authored West lane. The mission warns both commanders, spawns raiders in formation at 30 seconds, and gives them attack-move orders. The simulation resolves hits and the mission updates temple HP.](images/lantern-vault-wave.png)

## Set the timer and forecast the lane

1. **Load the mission.** `RTSCoopSession._load_mission()` reads [`lantern-vault-ravine.jsonld`](../scenarios/lantern-vault-ravine.jsonld) and passes the scenario and match settings to `SimEngine.load_scenario_dict()`. The loader sets up the map and starting entities, then calls `RTSCoopMission.begin()`. See Chapter 16 for the host and guest launch sequence. [Mission loader](../scripts/RTSCoopSession.gd), [simulation setup](../scripts/engine/SimEngine.gd), [co-op launch walkthrough](16-inside-the-coop-engine.md)
2. **Resolve the authored lane.** `begin()` copies `LANES` and applies the scenario’s `raid_lanes` overrides. `WAVES[0]` contains `lanes = ["West"]`. The scenario maps `West` to the display name **Southwest Split** and the entry `(38, 164)`. It supplies the formation direction, too. `_warning_text(WAVES[0], 0)` turns the configured lane IDs into the forecast stored in `match_state.next_wave_lanes`. `begin()` also sets `wave = 0`, `next_wave_at = 30`, and the Hard temple health of `1650`. The wave definition chooses the lane. The scenario supplies that lane’s geometry. [Schedule and forecast](../scripts/engine/RTSCoopMission.gd), [Lantern Vault lane data](../scenarios/lantern-vault-ravine.jsonld)
3. **Warn eight seconds before the wave.** At the start of each authoritative `_step_single_tick()`, `SimEngine` increments `tick`, computes `sim_time`, and calls `coop_mission.before_tick(self)`. While `sim_time < next_wave_at`, `before_tick()` waits until `sim_time >= next_wave_at - 8`. At 22 game seconds it sets `warned = true` and calls `_alert()`. That emits `notice` with `Raid incoming · Southwest Split` for both commander seats. The flag prevents duplicate warnings on subsequent ticks. [Fixed tick](../scripts/engine/SimEngine.gd), [warning functions](../scripts/engine/RTSCoopMission.gd)

`RTSHud._draw_coop_objective()` reads `next_wave_lanes` and computes a visible countdown from `next_wave_at - SimEngine.sim_time`. In a networked match, `RTSCoopSession._on_notice()` forwards the warning to the remote seat, where `_notice()` re-emits it for the local UI. The countdown and temple health come from `match_state` in the snapshots. [Objective display](../scripts/RTSHud.gd), [co-op notices and snapshots](../scripts/RTSCoopSession.gd)

## Spawn the raiders and give them their orders

1. **Select the wave and distribute its roster.** At 30 seconds, `before_tick()` reads `WAVES[match_state.wave]` and calls `_spawn_wave(sim, wave, temple)`. `_spawn_wave()` separates the wave’s lane IDs into ground and air-only lanes. `_scaled_total()` adjusts the authored counts for difficulty and active mutators. Hard uses a count multiplier of `1.0`. Wave 1 has one ground lane, so all **8 Skitterlings and 2 Bile Crawlers** go to `West`. When a wave lists several ground lanes, the assignment cycles through them with `g_idx % ground_lanes.size()`. [Wave roster and lane assignment](../scripts/engine/RTSCoopMission.gd)
2. **Place and tune each unit.** `_spawn_lane_unit()` offsets the lane entry using `formation` as the row direction. The seven slots per row are `2.15` map units apart, and the depth advances by `2.5` units per row toward the temple side. It calls `_spawn_raider()`, which calls `SimEngine.spawn_unit()` for seat 3 and applies the mission’s health, damage, and other difficulty or mutator parameters to the returned unit. [Formation and spawn helpers](../scripts/engine/RTSCoopMission.gd), [entity creation](../scripts/engine/SimEngine.gd)
3. **Point the group at the temple.** `_spawn_lane_unit()` sets `raider.orders` directly. In this wave each raider gets one `attack_move` order with `target_pos = temple.pos`, which is `(108, 92)`, and `arrival_radius = 1.5`. Wave 1 does not have a breach order. A later breach wave can use `_find_rock_tag()` to prepend `attack_target` against a live rock, followed by the temple move. Siege waves can use `_siege_lanes()` and `_spawn_battery()` to give a Vault Borer a direct `attack_target` order against the temple. [Raid, breach, and siege orders](../scripts/engine/RTSCoopMission.gd)
4. **Schedule the next warning.** After spawning, `before_tick()` calls `_alert()` with `Wave 1 · Southwest Split`, increments `match_state.wave`, and computes the next forecast. On Hard the interval is 39 seconds, so the next spawn is at `30 + 39 = 69` seconds and its forecast is **Northwest Causeway**. `warned` resets for that next wave. `match_state.wave` counts waves already spawned, so a unit’s wave of origin is best identified by its spawn tick and tag. [Wave clock](../scripts/engine/RTSCoopMission.gd)

## From attack-move to temple damage

The raiders spawn early enough in `_step_single_tick()` to be included when it rebuilds the spatial lookup and processes unit orders. `_update_unit_orders()` handles `attack_move` by calling `_find_best_attack_target()`. If it finds a target, it may approach that enemy or start an attack. With no enemy selected, `_follow_order_path()` guides the raider toward the order’s temple coordinates. The spawn lane sets the starting approach. Normal pathfinding and targeting determine the route and engagements after spawn. [Unit orders and target search](../scripts/engine/SimEngine.gd), [movement walkthrough](07-inside-a-simulation-tick.md)

When the Bile Crawler selects the temple in range, `_begin_attack_on()` stores the temple’s tag and starts the Caustic Spit windup. Later ticks in `_update_unit_orders()` count down to `_execute_weapon_hit()`, which calls `_apply_damage_to_target()` and publishes a `weapon_fire` event with attacker and target tags. On Hard, the Crawler’s `16` base damage minus the temple’s `2` armor removes `14` HP per hit. At the end of the tick, `_check_match_result()` calls `RTSCoopMission.after_tick()`. It copies the temple unit’s current HP into `match_state.temple_hp` and calls `_finish_match()` if the temple fell or the activation timer completed. [Combat and match result](../scripts/engine/SimEngine.gd), [weapon and temple data](../scripts/engine/RTSData.gd), [mission result rules](../scripts/engine/RTSCoopMission.gd)

<details>
<summary>Editable Mermaid call sequence</summary>

```mermaid
sequenceDiagram
    participant S as SimEngine
    participant M as RTSCoopMission
    participant H as RTSHud
    S->>M: load_scenario_dict() calls begin()
    M->>M: Resolve West from WAVES[0] and raid_lanes, call _warning_text()
    S->>M: _step_single_tick() calls before_tick() at 22 s
    M->>S: _alert() emits notice for both commanders
    S->>M: _step_single_tick() calls before_tick() at 30 s
    M->>M: _spawn_wave() → _scaled_total() → _spawn_lane_unit()
    M->>S: _spawn_raider() calls spawn_unit() for seat 3
    M->>M: Apply tuning, assign attack_move, forecast next wave
    S->>S: _update_unit_orders() searches for targets and follows the route
    S->>S: _begin_attack_on() locks the temple tag and starts windup
    S->>S: _execute_weapon_hit() → _apply_damage_to_target()
    S->>M: _check_match_result() calls after_tick()
    M->>M: Publish temple HP and check victory or defeat
    H->>S: _draw_coop_objective() reads match_state
```

</details>

## Lab — Follow a raider from the first wave to the temple

In a headless `SceneTree` script, wait for the first `process_frame`, then read [`res://scenarios/lantern-vault-ravine.jsonld`](../scenarios/lantern-vault-ravine.jsonld) with `FileAccess.get_file_as_string()` and `JSON.parse_string()`. Set `difficulty = "hard"`, `intensity = 0`, and `seed = 81`. Pass the dictionary to `SimEngine.load_scenario_dict()` and advance with `SimEngine.step_ticks(1)`. This trace loads the scenario directly with no AI partner and no player commands. Starting defenders can still use their ordinary unit targeting. [Headless mission test setup](../tests/test_coop_mission.gd)

Connect `SimEngine.notice` to log the warning and `unit_spawned` to capture the tags of seat 3 units born on the first wave’s spawn tick. After that tick, inspect those units’ `orders`. Find a `weapon_fire` event in `recent_events` whose `attacker_tag` came from that list and whose `target_tag` matches `match_state.temple_tag`. Compare the temple unit’s `hp` with `match_state.temple_hp` after the hit tick.

| Tick measured on Godot 4.8 | Game time | What happened |
| ---: | ---: | --- |
| 0 | 0 s | Temple tag `1033` starts with `1650` HP. The forecast is Southwest Split at `30 s`. |
| 1408 | 22 s | `_alert()` emits the Southwest Split warning for both commanders. |
| 1920 | 30 s | Eight Skitterlings and two Bile Crawlers spawn. Bile Crawler `1125` starts at approximately `(34.712, 163.753)` with `attack_move` toward the temple. |
| 4416 / 6912 | 69 / 108 s | Waves 2 and 3 spawn while the first wave’s units continue their orders. |
| 7824 | 122.25 s | Bile Crawler `1125` locks onto the temple and starts its `0.12 s` windup. |
| 7832 | 122.375 s | Crawler `1125` and another Crawler, `1134`, each deal `14` damage on the same tick. `after_tick()` publishes the drop from `1650` to `1622` HP. |
