# Chapter 18 — Send a co-op order and draw the reply

Start The Lantern Vault with a second game window. Select a Rifleman in the guest window and right-click the ground. The move marker appears immediately. A moment later the unit walks smoothly. Those events have separate paths. The marker acknowledges your input. The movement follows a reply from the machine running the match.

![Co-op startup and gameplay diagram showing the lobby, authoritative simulation and guest presentation.](images/coop-engine-runtime.png)

## What you’ll learn

- Start a local host and guest and identify when each is ready.
- Trace a guest’s click through the host’s validation into the next state update.
- Compare the host’s unit position, the guest’s blend target and the position on screen.

## Start the mission

Use **Debug → Customize Run Instances** in Godot to open two game windows. In one, open **F8 → Co-op → Host**. In the other, join `127.0.0.1` on port `18195`. Start the mission after the guest joins. When debugging which process does what, name the two output streams before you set breakpoints.

In [RTSCoopSession.gd](../scripts/RTSCoopSession.gd), `start_match()` starts the authority’s run and `_load_mission()` loads The Lantern Vault with the settings and seed. The guest handles `_begin_match()` and loads the same starting map. `_acknowledge_match()` tells the host it is ready. The guest’s `SimEngine.remote_replica` flag is true. The host advances the 64 Hz simulation, and the guest receives state from that authority.

The same arrangement also works with a dedicated worker. [RTSDedicated.gd](../scripts/RTSDedicated.gd) starts a headless Godot match, and both human players connect as clients. With a local AI partner the game can start on a single machine. The [runtime source walkthrough](16-inside-the-coop-engine.md) shows both launch paths.

## Follow one click

![Sequence diagram from guest input to host-side move and the guest’s blended 3D transform.](images/coop-guest-move.png)

1. **Guest input.** In [RTSMain.gd](../scripts/RTSMain.gd), `_unhandled_input()` projects the mouse with `screen_to_world()`. `_issue_smart_right_click()` interprets the ground click as a move and passes it to `_issue_player_command()`. Co-op delegates to `RTSCoop.issue_order()`. The marker is local display feedback.
2. **Reliable request.** `RTSCoopSession.issue_order()` checks that the session is playing and calls `_submit_order.rpc_id()` for the host. It supplies the run ID, unit tags, command, destination and queue flag. The guest’s immediate return tells you what it submitted. Inspect the host for the acceptance decision.
3. **Authority validates.** `_submit_order()` finds the sender’s assigned seat and checks the active run and readiness. `_apply_order()` checks the command and position, and filters the tags to units the sender owns that can perform that command. `SimEngine.issue_command()` records the validated move. Subsequent simulation ticks advance path following and steering.
4. **Host samples a result.** About every 0.1 seconds, the host’s session `_process()` calls `_pack_state()`. This snapshot includes the simulation tick and current position and orders. Snapshots sample the current state on their own cadence. You might catch an accepted order before any displacement, or the unit might already be several ticks into its move. Ordinary snapshots travel in unreliable chunks. Periodic reliable full keyframes let the guest get a complete update even if ordinary chunks fail to arrive.
5. **Guest installs and blends.** `_snapshot_chunk()` assembles a complete sequence. `_apply_snapshot()` checks the run and sequence and installs the decoded state. For a small correction it records the authoritative position in `_frame_targets[tag]` while preserving the current displayed position. New units and large jumps can appear directly at their incoming position.
6. **Guest draws movement.** `_interpolate_units()` moves the displayed position toward the target across the snapshot interval. `RTSMain._process()` calls `RTSWorld3D.sync_3d_entities()` to place the model, mapping map X/Y to world X/Z. The displayed position can change several times while the received tick number stays constant.

```mermaid
sequenceDiagram
    participant G as Guest
    participant H as Host
    participant S as Host SimEngine
    G->>H: _submit_order (reliable)
    H->>S: _apply_order → issue_command
    S->>S: Tick moves the unit
    H-->>G: _pack_state → _snapshot_chunk
    G->>G: _apply_snapshot → _interpolate_units
    G->>G: sync_3d_entities draws a frame
```

## Match a snapshot to two frames

Pick one guest-owned Rifleman and write down its tag. Send it across open ground so the first displacement is small and predictable. On the host, log the run ID, tag, `SimEngine.tick` and position before packing. On the guest, watch the snapshot number, current displayed position and target for that tag before and after one `_interpolate_units()` call. Use logs instead of pausing both processes if you want to measure normal timing.

For example, if a snapshot moves a Rifleman one map unit and the first guest frame spends about one sixth of the blend window, the visible model should advance roughly one sixth of that unit on that frame. The tick ID still belongs to the snapshot. If another packet arrives early, the blend starts from wherever the unit is currently drawn. Use the [recorded guest move trace](16-inside-a-guest-move.md) to compare the actual host and guest events.

Run the existing headless network test from the game directory.

```sh
# Run these in two terminals, host first.
godot --headless --path . --script res://tests/test_coop_network.gd -- --host 18197
godot --headless --path . --script res://tests/test_coop_network.gd -- --guest 18197
```

The [co-op network test](../tests/test_coop_network.gd) exercises the session protocol and authoritative production orders. Use the two-window experiment to see movement smoothing.

## See the gap between receipt and display

On the host, stop once in `_apply_order()`. The owner came from the session’s seat assignment rather than a seat number in the guest’s request. A valid ground move needs a position inside the map and at least one owned unit that can move. If two unit tags arrived, check what remains in the `owned` dictionary just before `issue_command()`. The host passes only those tags into the simulation. The same production and movement validation used in a local match still happens there.

On the guest, compare the following two lines in `_apply_snapshot()` for a moving unit that already existed in the previous frame:

```gdscript
_frame_targets[tag] = unit.pos
unit.pos = previous.pos
```

The first line saves where the host says the unit is. The second starts the new blend from where the guest already drew it. On the next frame:

```gdscript
var fraction := minf(delta / _blend_remaining, 1.0)
# In the loop for that unit:
unit.pos = unit.pos.lerp(_frame_targets[tag], fraction)
```

The session subtracts the elapsed time from `_blend_remaining` after the loop. For a sequence of short display frames the fraction changes with the remaining time. This reaches the sampled position by the end of the blend window. If a new snapshot arrives first, the next blend begins from the current display position. An unfinished snapshot can be skipped without predicting a command or adding a simulation tick on the guest.

Record these observations in a local pair of game windows.

| Entry | Record for the same tag | If it’s missing |
| --- | --- | --- |
| Guest click | Projected map point and whether the move marker appears. | Check selection, mouse projection and whether the session is playing. |
| Host order | Assigned seat, accepted command and host tick. | Inspect the run ID and unit ownership before checking pathfinding. |
| Host snapshot | Snapshot number, simulation tick and position at packing. | Make sure you’re following the host process and the unit has started moving. |
| Guest replica | Same sequence number, previous display position and blend target. | Check whether all chunks arrived or a newer snapshot superseded them. |
| Guest frame | Display position after a frame and the received tick. | Check for a large snap correction or an expired blend. |

Try the same move twice, once across open ground and once toward an obstructed point. The guest still sends the requested point. The host can choose a different route or a partial endpoint. Compare the snapshot positions rather than judging success by whether the guest drew a marker. The marker shows which point the player asked for. The received orders and positions show what happened.

## What the languages own

GDScript owns the lobby, mission and gameplay rules, the snapshot contents and the guest’s interpolation. Godot’s native engine provides the scene lifecycle, ENet transport, RPC dispatch, navigation primitives, rendering and audio. Optional managed vision or native movement and combat backends can run on the authority if the launcher enables them. They still feed the same simulation and networking code. Chapters 21 and 22 show where those optional language boundaries belong.

## When it goes wrong

- The marker appears but the unit stays still. Compare the sender’s assigned seat, the unit owner, run ID and command on the host.
- The host advances and the guest is stuck. Check the last complete snapshot and the run IDs on both processes. Watch for an incomplete chunk sequence being superseded.
- The guest snaps rather than glides. Check whether the unit is new, the displacement exceeded the small-correction limit, or the match state stopped blending.

Try selecting two guest Riflemen and Shift-queueing two moves. Follow one tag through the `queued` flag, the authoritative order list and the snapshot. Then watch which positions interpolate and which fields update immediately.

## Recap

A guest sends intent reliably. The host owns the result, and the guest turns samples of that result into continuous presentation. In Chapter 19 you’ll drive the same game input surfaces with small end-to-end scenarios so you can repeat a check on demand.
