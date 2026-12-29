# Inside the co-op engine

Follow **The Lantern Vault** from **Start mission** to the moment a guest sees their Pioneer move. The example uses one player-hosted game and one guest. They each run Godot, and the host’s copy of `SimEngine` decides what happens in the shared match. The guest loads the same map, sends orders, and draws the state it receives from the host.

![Co-op execution diagram with separate launch and play flows. The menu starts the session, the simulation initializes the map, and the host waits for the guest. During play, the host validates orders, advances the simulation, and sends snapshots to the guest. Godot supplies scene, networking, pathfinding, rendering, and audio services.](images/coop-engine-runtime.png)

## What is already running when you click Start mission?

Godot starts its native runtime, reads [`project.godot`](../project.godot), creates the configured autoloads, and opens [`RTSMain.tscn`](../scenes/RTSMain.tscn). `SimEngine` and `RTSData` own the gameplay state and definitions. `RTSCommanderAI` provides scripted commanders, `RTSCoop` is the shared instance of [`RTSCoopSession.gd`](../scripts/RTSCoopSession.gd), and `GameControlServer` provides the separate bot and test interface. In a graphical game, `RTSMain._ready()` creates `RTSWorld3D`, `RTSIcons`, `RTSHud`, and `RTSMatchMenu`. The match reuses this scene and these services when it loads The Lantern Vault. [Project entry point](../project.godot), [main scene](../scenes/RTSMain.tscn), [main script](../scripts/RTSMain.gd)

## From the lobby to the first tick

1. **Open the lobby.** **Host** and **Join** call `RTSCoop.host()` and `RTSCoop.join()`. Those methods create an `ENetMultiplayerPeer` and attach it to Godot’s multiplayer API. The guest sends `_hello()`, the host checks the protocol version and assigns seat 2, and `_joined_lobby()` records the seat on the guest. The simulation stays paused in the lobby. [Session code](../scripts/RTSCoopSession.gd), [Godot multiplayer API](https://docs.godotengine.org/en/4.8/tutorials/networking/high_level_multiplayer.html)
2. **Build the host’s initial state.** `RTSMatchMenu._start_coop()` passes the difficulty and mutator intensity to `RTSCoop.start_match()`. The session chooses a seed, reads [`lantern-vault-ravine.jsonld`](../scenarios/lantern-vault-ravine.jsonld) using Godot’s `FileAccess` and `JSON` APIs, and calls `SimEngine.load_scenario_dict()` with `paused = true`. The loader resets the tick and random generator, sets up terrain and player resources, spawns deposits and units from `RTSData`, and rebuilds the path grid and supply totals. [Menu](../scripts/RTSMatchMenu.gd), [scenario file](../scenarios/lantern-vault-ravine.jsonld), [loader and entity state](../scripts/engine/SimEngine.gd)
3. **Set up the mission and refresh the view.** The loader calls `RTSCoopMission.begin()` to initialize the temple objective, wave schedule, and match state. On Brutal+, `RTSCoopMutators` chooses the modifiers using the mission seed. The `scenario_loaded` signal tells `RTSWorld3D` to rebuild the terrain and `RTSMain` to clear selection and focus on the new base. The session assigns AI to any unfilled commander seat. [Mission rules](../scripts/engine/RTSCoopMission.gd), [mutators](../scripts/engine/RTSCoopMutators.gd), [world view](../scripts/RTSWorld3D.gd)
4. **Wait for the guest’s acknowledgment.** The host sends `_begin_match()` with the run ID and mission settings. The guest loads its local copy of the scenario and sends `_acknowledge_match()`. After the connected seats acknowledge, `_activate_playing()` unpauses the authority and sends `_room_playing()`. The guest accepts input and displays incoming state while its `remote_replica` flag keeps the local simulation clock stopped. [Start handshake](../scripts/RTSCoopSession.gd), [simulation clock](../scripts/engine/SimEngine.gd)

## From a guest’s click to an updated screen

The guest’s `RTSMain._unhandled_input()` receives a right-click. `RTSWorld3D.screen_to_world()` uses the camera to project it onto the battlefield. `RTSMain._issue_smart_right_click()` chooses the command based on what the player clicked, then sends unit tags, a command, and a destination or target through `RTSCoop.issue_order()`. The guest calls `_submit_order()` on the host. The session checks the sender’s seat and run, then filters for owned units with the requested ability. `SimEngine.issue_command()` applies the gameplay rules, including command-specific checks such as affordability for production. [Player input](../scripts/RTSMain.gd), [camera projection](../scripts/RTSWorld3D.gd), [session and order validation](../scripts/RTSCoopSession.gd), [command rules](../scripts/engine/SimEngine.gd)

### What runs inside one authoritative tick

`SimEngine._process(delta)` accumulates frame time and calls `step_ticks(1)` in fixed increments of `1/64` game second. Inside `_step_single_tick()`, the order is:

1. Increment the tick and run `RTSCoopMission.before_tick()` for timed warnings and enemy waves.
2. Rebuild navigation when the terrain or blockers have changed and refresh the spatial lookup for nearby units. Every eighth tick, run `RTSCommanderAI.step_ai()` for scripted commanders, including an AI partner when enabled.
3. Advance construction and production, then update unit timers and execute orders in sorted unit-tag order. The simulation uses Godot’s `AStarGrid2D` for grid routes and its own GDScript for path smoothing, crowd steering, and push resolution. Worker jobs, attack timings, and damage are game rules in [`SimEngine.gd`](../scripts/engine/SimEngine.gd).
4. Check the mission result through `RTSCoopMission.after_tick()`, then emit `simulation_ticked`. When the temple is destroyed or the defense timer completes, the mission records the outcome and the authority stops advancing the match. [Tick, navigation, economy, and combat code](../scripts/engine/SimEngine.gd), [commander AI](../scripts/engine/RTSCommanderAI.gd), [mission result rules](../scripts/engine/RTSCoopMission.gd)

For the complete tick order and a measured Pioneer move, see [Inside one 64 Hz simulation tick](07-inside-a-simulation-tick.md). For the mission logic inside `before_tick()` and `after_tick()`, follow [Inside a Lantern Vault wave](15-inside-a-lantern-vault-wave.md).

### How state gets back to the guest

`RTSCoopSession._process()` targets a snapshot roughly every 100 ms of frame time. `_pack_state()` collects the tick, match and player state, units, remaining deposits, and recent combat events. The session sends normal snapshots in unreliable chunks, with periodic reliable keyframes and a reliable final result. The guest’s `_apply_snapshot()` updates its local copy, and `_interpolate_units()` blends nearby position updates over subsequent frames. `RTSMain._process()` synchronizes 3D entities and requests a HUD redraw. `RTSWorld3D` presents terrain, units, and effects, while `RTSHud` shows resources and mission status. [Snapshot and interpolation code](../scripts/RTSCoopSession.gd), [3D world](../scripts/RTSWorld3D.gd), [HUD](../scripts/RTSHud.gd)

For the RPC, host validation, snapshot reassembly, and a measured interpolation frame, see [Inside a co-op guest move](16-inside-a-guest-move.md).

<details>
<summary>Editable Mermaid sequence diagram</summary>

```mermaid
sequenceDiagram
    participant M as Host RTSMatchMenu
    participant H as Host RTSCoopSession
    participant S as Host SimEngine
    participant G as Guest RTSCoopSession
    participant V as Guest world and HUD
    Note over H,G: ENet lobby connected and seats assigned
    M->>H: _start_coop() calls start_match()
    H->>S: _load_mission() calls load_scenario_dict() paused
    S->>S: Spawn map entities, rebuild navigation, run mission.begin()
    H->>G: _begin_match(run ID, difficulty, intensity, seed)
    G->>G: Load local scenario in replica mode
    G->>H: _acknowledge_match(run ID)
    H->>H: _activate_playing() unpauses host simulation
    H->>G: _room_playing(run ID)
    Note over S: The authority advances fixed ticks continuously
    Note over G,V: A right-click enters through guest RTSMain
    G->>H: _submit_order(run ID, unit tags, command, target)
    H->>S: _apply_order() calls issue_command()
    S->>S: Process queued movement on fixed ticks
    S-->>H: Match state read by _pack_state()
    H-->>G: Snapshot or reliable keyframe
    G->>G: _apply_snapshot() builds interpolation targets
    G-->>V: Present updated units, effects, and HUD
```

</details>

## Which language owns each piece?

| Layer | What runs in this match |
| --- | --- |
| **Game code in GDScript** | The menu, room and seat rules, mission loader, unit definitions, economy, combat, movement, AI, snapshot format, client view, and HUD. Search under [`games/robos-rts/scripts/`](../scripts/). |
| **Godot’s native C++ engine** | The executable provides `SceneTree` and frame callbacks, resource and file APIs, the ENet peer and RPC transport, `AStarGrid2D`, camera projection, rendering, and audio playback. Start with [Godot’s main loop](https://github.com/godotengine/godot/blob/4.8-stable/main/main.cpp), then follow [SceneTree](https://github.com/godotengine/godot/blob/4.8-stable/scene/main/scene_tree.cpp), [the ENet peer](https://github.com/godotengine/godot/blob/4.8-stable/modules/enet/enet_multiplayer_peer.cpp), or [the A* grid](https://github.com/godotengine/godot/blob/4.8-stable/core/math/a_star_grid_2d.cpp). |
| **Optional C# and C++ backends** | The current default launch uses the GDScript simulation. [`SimEngine.gd`](../scripts/engine/SimEngine.gd) can opt into C# vision with `--managed-vision` in Godot .NET, or enable C++ combat and movement with registered native backends. Start with `enable_managed_vision()`, `enable_native_combat()`, and `enable_native_movement()` to find their call sites. [Simulation](../scripts/engine/SimEngine.gd), [C# vision](../managed/VisionCoverage.cs), [native build and parity checks](../native/README.md) |

The **game engine** here has two useful meanings. Godot supplies the scene lifecycle, input, networking, navigation primitives, and presentation. Starfall Command’s **RTS simulation** supplies the clock, entity state, AI, and rules that decide the outcome. If you come from Unity, Godot’s frame callbacks fill a similar role to `MonoBehaviour.Update()` in the Player loop. If you come from Unreal, compare the authoritative mission rules and synchronized match state with the roles of `GameMode` and `GameState`. The equivalents are responsibilities you can trace in the code. [Godot engine architecture](https://docs.godotengine.org/en/4.8/engine_details/architecture/godot_architecture_diagram.html), [Unity update callbacks](https://docs.unity3d.com/6000.0/Documentation/ScriptReference/MonoBehaviour.Update.html), [Unreal Game Mode and Game State](https://dev.epicgames.com/documentation/en-us/unreal-engine/game-mode-and-game-state-in-unreal-engine)

## Other ways to start the same mission

- **AI partner.** Starting solo loads the mission and gives seat 2 to `RTSCommanderAI` without opening a network session. A player-hosted or dedicated room can also start with an AI in the unfilled seat. If the guest leaves a direct session, the host can hand that seat to AI. If the direct host drops, the remaining guest can continue locally from its replica state with an AI partner. [Session variants and disconnect handling](../scripts/RTSCoopSession.gd)
- **Dedicated room.** A headless Godot worker starts with [`RTSDedicated.gd`](../scripts/RTSDedicated.gd) as the `SceneTree` entry point. It sets `SimEngine.rts_mode` to `dedicated` and calls `RTSCoop.serve()` with room settings and seat invites. The worker runs the same mission, authority, and snapshots, while both players render on their own clients. [Dedicated entry point](../scripts/RTSDedicated.gd), [current game server](../../../packages/robos-game-server/README.md)

## Lab — Inspect a launch and track one order

1. In the Godot editor, choose **Debug → Customize Run Instances**, enable two instances, and run the project. In one window, open **F8 → Co-op → Host**. In the other, join `127.0.0.1` using port `18195`. [Godot debugging tools](https://docs.godotengine.org/en/4.8/tutorials/scripting/debug/overview_of_debugging_tools.html)
2. Set breakpoints in `_load_mission()` and `_acknowledge_match()`, then start the mission. Watch `run_id`, `ready_to_play`, `SimEngine.tick`, and `SimEngine.remote_replica`. Resume promptly after each stop so the other process can continue.
3. Select a guest-owned Pioneer and right-click open ground. Break in `_submit_order()` to follow the move on the host and in `_apply_snapshot()` to see the guest receive state. Disable the snapshot breakpoint after you inspect it once. The host should advance the unit in fixed ticks, and the guest should see its position change on a later snapshot.

The existing headless co-op network test exercises the same session path with a production order and checks that the host and guest spend their own resources. [Co-op network test](../tests/test_coop_network.gd), [mission test](../tests/test_coop_mission.gd)
