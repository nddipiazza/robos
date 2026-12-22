# Inside a co-op guest move

*A source walkthrough for [Chapter 18](18-inside-co-op-networking.md)*

In a running Lantern Vault match, select one guest-owned Rifleman and right-click open ground. Follow its unit tag from the guest’s input handler to the host’s order queue, then follow the host’s snapshot number back to the guest. The host advances movement on fixed ticks. The guest blends its displayed position between the states the host sends.

![A guest sends a reliable move RPC. The host validates and queues it, simulates movement, and packs a snapshot. The guest applies the new state, interpolates toward the host position, and draws the result.](images/coop-guest-move.png)

## Guest to host — submit and validate one move

1. **Turn a click into a command.** On the guest, `RTSMain._unhandled_input()` converts the right-click into a map position with `screen_to_world()` and calls `_issue_smart_right_click()`. For a selected mobile unit and empty ground, that routes the move to `_issue_player_command()`. Because co-op is active, that function delegates to `RTSCoop.issue_order()`. `_spawn_marker()` draws the immediate input feedback locally. [Click handling](../scripts/RTSMain.gd), [camera projection](../scripts/RTSWorld3D.gd)
2. **Send the request.** The guest’s `RTSCoopSession.issue_order()` checks that the session and match are ready, then calls `_submit_order.rpc_id(1, run_id, tags, command, pos, target, extra, queued)`. This RPC uses reliable channel 1. The `accepted` value returned to the guest is the number of tags it submitted. The host’s decision happens after that return. Sending the RPC leaves the guest’s replicated order queue and unit position alone. [Guest send path](../scripts/RTSCoopSession.gd)
3. **Resolve the sender and validate the request.** The host’s `_submit_order()` gets the sender from `multiplayer.get_remote_sender_id()`, looks up the assigned seat in `_remote_seats`, checks the active run and ready state, and applies the per-peer command budget. It passes the assigned seat to `_apply_order()`. That function checks the command and destination, then filters the requested tags against the host’s units and their abilities. For the example, the Rifleman must belong to the guest’s seat and declare `move` in `RTSData`. `_apply_order()` passes the validated tags to `SimEngine.issue_command()`. [Host validation](../scripts/RTSCoopSession.gd), [unit permissions](../scripts/engine/RTSData.gd)
4. **Move on the simulation clock.** `SimEngine.issue_command()` stores the `move` order and the destination. The host’s `_process()` advances `step_ticks(1)` as frame time accumulates. Inside `_step_single_tick()`, `_update_unit_orders()` follows the route and sets a desired velocity, then `_apply_steering_and_push_resolution()` writes the resulting unit position. [Authoritative simulation](../scripts/engine/SimEngine.gd), [full move and steering trace](07-inside-a-simulation-tick.md)

## Host to guest — pack, deliver, and apply the snapshot

1. **Sample the host’s current state.** The host’s `RTSCoopSession._process(delta)` accumulates frame time toward `SNAPSHOT_INTERVAL = 0.1`. When a snapshot is due, it increments `_snapshot_number` and calls `_pack_state()`. The payload includes the authoritative tick, match and player dictionaries, unit positions and current orders, deposit amounts, and recent combat events. `_pack_state()` removes each unit’s cached `path` from its copy, serializes with `var_to_bytes()`, and compresses with Deflate. A snapshot samples whatever the simulation has reached at that point, so an order may be visible before the unit’s first displacement, or the snapshot may already include movement from several ticks. [Snapshot scheduling and packing](../scripts/RTSCoopSession.gd)
2. **Deliver the state.** During ordinary play, the host sends the compressed payload through `_snapshot_chunk()` on unreliable channel 2, in slices of up to `1,100` bytes. The guest checks the run and sequence, gathers the chunks by index, and calls `_apply_snapshot()` after it has all parts. Newer chunk sequences can replace an incomplete assembly. Periodic reliable `_keyframe()` calls, scheduled at about one-second intervals, carry complete state to the same apply function. A finished match also sends a reliable keyframe. [Snapshot and keyframe paths](../scripts/RTSCoopSession.gd)
3. **Install the replica and retain a blend target.** `_apply_snapshot()` checks the run and snapshot number, decompresses and decodes the state, and discards an older simulation tick. It updates `_last_snapshot`, `SimEngine.tick`, the match, player, and deposit state, and the unit dictionaries. For an existing unit in a playing match with a position change under `10.0` map units, it stores the incoming position in `_frame_targets[tag]` and keeps the unit at its current displayed position for now. New units and larger corrections use the incoming position directly. The function sets `_blend_remaining` to `0.1` seconds for the new blend. The unit dictionary can be replaced on each arrival, so look it up by tag when inspecting successive snapshots. [Snapshot application](../scripts/RTSCoopSession.gd)

## Draw a frame between snapshots

The guest has `SimEngine.remote_replica` set. Its `SimEngine._process()` returns before local simulation ticks, while the guest branch of `RTSCoopSession._process(delta)` calls `_interpolate_units(delta)`. That function calculates `minf(delta / _blend_remaining, 1.0)`, lerps the current position toward `_frame_targets[tag]`, and subtracts `delta` from the remaining blend time. A new snapshot starts the next blend from the position already on screen. When the blend runs out, the position stays at the received target until fresh state arrives. The guest’s received tick number can stay constant through several visible position changes. [Replica clock](../scripts/engine/SimEngine.gd), [guest interpolation](../scripts/RTSCoopSession.gd)

`RTSMain._process(delta)` passes the current replica state to `RTSWorld3D.sync_3d_entities()`. For a visible unit, the world view maps the blended 2D position into 3D and uses it for the mesh transform. This gives the guest view a position between the two network samples. [Frame update](../scripts/RTSMain.gd), [3D unit transforms](../scripts/RTSWorld3D.gd)

<details>
<summary>Editable Mermaid sequence diagram</summary>

```mermaid
sequenceDiagram
    participant I as Guest RTSMain
    participant G as Guest RTSCoopSession
    participant H as Host RTSCoopSession
    participant S as Host SimEngine
    participant V as Guest RTSWorld3D
    I->>I: _unhandled_input() → screen_to_world() → _issue_smart_right_click()
    I->>G: _issue_order() → issue_order(tags, move, position)
    G->>H: Reliable _submit_order RPC with run ID
    H->>H: _submit_order() resolves sender seat, then _apply_order() validates tags
    H->>S: issue_command() queues the move
    S->>S: _step_single_tick() updates orders and resolves steering
    H->>S: _pack_state() samples tick and unit state on snapshot cadence
    alt Ordinary snapshot
        H-->>G: _snapshot_chunk() calls for one sequence
        G->>G: Assemble payload and call _apply_snapshot()
    else Reliable keyframe
        H->>G: _keyframe() calls _apply_snapshot()
    end
    G->>G: For small changes, retain current position and set _frame_targets[tag]
    loop Guest frames while blend time remains
        G->>G: _interpolate_units(delta) lerps replica position
        I->>V: sync_3d_entities() reads the blended position
    end
```

</details>

## Lab — Match one host snapshot to one guest frame

Run the host and guest locally using the two-instance setup in [co-op runtime walkthrough](16-inside-the-coop-engine.md). Start The Lantern Vault, select a Rifleman on the guest, and issue a move. Watch the same integer tag on both sides. On the host, record the `move` entry in `SimEngine.command_history`, then the `_snapshot_number`, tick, and unit position at `_pack_state()`. On the guest, record `_last_snapshot`, the visible position, and `_frame_targets[tag]` around `_apply_snapshot()` and `_interpolate_units()`. Breakpoints pause one process, so use logs or watch values without stopping if you want to measure the normal frame timing.

The measured Godot 4.8 loopback run used a Hard match with seed `81` and guest Rifleman `1064`. The headless probe entered at `_issue_smart_right_click()` with the already projected map coordinate `(105, 102)`. Both processes ran their normal network and frame loops. The sequence numbers, ticks, and positions below are from one run and can vary with when the host receives the RPC.

| Observation | Unit state |
| --- | --- |
| Guest sends after snapshot 1, tick 7 | Position `(113.0000, 106.0000)`. Orders are empty immediately after dispatch. The click marker is visible in the input state. |
| Host records the move at tick 33 | Order `move` for tag `1064` toward `(105, 102)`. The host has begun moving it by tick 34. |
| Host sends snapshot 5, tick 37 | The authoritative position is `(112.6028, 105.7886)` and the unit carries the move order. |
| Guest applies snapshot 5 | The displayed position stays at `(113.0000, 106.0000)`. `_frame_targets[1064]` holds `(112.6028, 105.7886)`. |
| Guest advances one frame of about `16.67 ms` | With `0.1 s` remaining, the blend moves one-sixth of the way to `(112.9338, 105.9648)`. The guest still has snapshot 5 and tick 37. |
| Guest updates the view | Calling `sync_3d_entities()` in the probe places the unit node at `(112.9338, 0.0000, 105.9648)` in 3D. Its X and Z match the blended map position. |

The existing [co-op network regression test](../tests/test_coop_network.gd) uses the same session, RPC, and replication path for production orders and completed matches.
