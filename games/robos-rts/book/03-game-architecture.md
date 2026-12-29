# Chapter 3 — How Starfall Command fits together

When a Pioneer refuses to move, where do you look first? The mouse click starts in the player controls, the movement rules live in the simulation, and the 3D world draws the unit at the resulting position. A bug at any of those points can look like the same stuck worker on screen. This chapter gives you a map of the systems so you can pick a starting point before you open the debugger.

## How a match runs

![Architecture diagram showing player orders entering the simulation, match state feeding the 3D world and HUD, and the roles of scenario data, AI, the bot API, and co-op.](images/game-architecture.png)

Start with the middle row. In a local match, [`RTSMain.gd`](../scripts/RTSMain.gd) turns a selection and a right-click into an order. [`SimEngine.gd`](../scripts/engine/SimEngine.gd) owns the match state and advances it at 64 fixed ticks per game second. [`RTSWorld3D.gd`](../scripts/RTSWorld3D.gd) draws terrain, units, and effects, while [`RTSHud.gd`](../scripts/RTSHud.gd) shows resources, selection, commands, and the minimap. A frame can show the result of several simulation ticks.

The surrounding systems provide the starting conditions and the other ways to drive a match.

- **Unit definitions and scenarios.** The KGraph catalog at [`config/units.json`](../config/units.json) defines unit and structure types. [`RTSData.gd`](../scripts/engine/RTSData.gd) loads the definitions. A JSON-LD scenario supplies terrain, starting positions, resources, and other match settings. The map editor saves the scenario format that the simulation loads for playtesting.
- **AI and mission rules.** The skirmish AI spends resources and issues orders through the simulation’s command interface. Co-op mission rules handle objectives and waves such as the defense of the Lantern Temple.
- **Bots and tests.** [`GameControlServer.gd`](../scripts/GameControlServer.gd) exposes actions and observations over HTTP. In headless backend tests, the harness can advance the clock in explicit steps. Live end-to-end tests use the normal frame clock.
- **Co-op.** A guest sends orders through [`RTSCoopSession.gd`](../scripts/RTSCoopSession.gd). The host or dedicated server checks player ownership and runs the match. Guests receive snapshots of the resulting state for display.

<details>
<summary>Editable Mermaid diagram</summary>

```mermaid
flowchart LR
    controls["Player controls"] -->|Orders| sim["Simulation · 64 fixed ticks per game second"]
    sim -->|Match state| view["3D world and HUD"]
    data["Unit and map data"] --> sim
    ai["Skirmish AI and mission rules"] --> sim
    api["Bot API and tests"] -->|Actions and headless steps| sim
    sim -->|Observations| api
    coop["Authoritative co-op session"] -->|Validated orders| sim
    sim -->|State for snapshots| coop
```

</details>

## How the runtime entities relate

The [runtime entity diagrams](03-runtime-entities.md) show how player seats, units, orders, and production jobs relate by tag. The navigation diagram follows terrain and structure footprints into Godot’s `AStarGrid2D`, then traces the resulting waypoints into the unit record and steering.

## Where the files live

| [`games/robos-rts/`](../) | What lives there |
| --- | --- |
| [`project.godot`](../project.godot) | Project settings and autoloads |
| [`scenes/`](../scenes) | Game and map editor scenes |
| [`scripts/`](../scripts) | Input, 3D view, HUD, and multiplayer sessions |
| ↳ [`engine/`](../scripts/engine) | Simulation, catalog loading, and AI |
| ↳ [`editor/`](../scripts/editor) | Map editor tools and the map document model |
| **[`config/`](../config)** | **JSON-LD catalogs** for units, abilities, balance, and co-op waves, plus the **SHACL schema** that checks the catalog data |
| [`scenarios/`](../scenarios) | Map layouts, starting positions, and match setups |
| [`assets/`](../assets) | Models, textures, sound, and UI art |
| [`tests/`](../tests) | Headless and end-to-end tests |
| [`robos_rts_bot_sdk.py`](../robos_rts_bot_sdk.py), [`run_cucumber_tests.py`](../run_cucumber_tests.py) | Python bot client and end-to-end test runner |

To change the base Pioneer definition, edit [`config/units.json`](../config/units.json). The checks for that catalog live in [`config/starfall.shacl.ttl`](../config/starfall.shacl.ttl). To change where a Pioneer starts on one map, edit that map’s file in [`scenarios/`](../scenarios/). [Chapter 9A — KGraph configuration from schema to spawn](09a-kgraph-config.md)

## Follow Play from the title screen to a battle

Run the Frontier Hunters skirmish from [Chapter 1](01-your-first-match.md#step-3-start-a-skirmish) again. This time watch what happens when **F5** brings up the title screen and when **Start new match** puts the Colony Hub and its twelve Pioneers on the battlefield. The paths in the directory table explain where each moment happens.

1. **Press F5 and the main menu appears.** Godot reads `run/main_scene` in [`project.godot`](../project.godot#L10) to choose the first scene. The value is [`scenes/RTSStart.tscn`](../scenes/RTSStart.tscn). Its attached script, [`RTSStart.gd`](../scripts/RTSStart.gd#L170), builds the title screen, including the **Versus** button. Start here to change what appears on the title screen.
2. **Choose Versus and start Frontier Hunters.** [`RTSMatchMenu._start_match()`](../scripts/RTSMatchMenu.gd#L647) passes the chosen map, factions and AI settings to [`SimEngine.start_skirmish()`](../scripts/engine/SimEngine.gd#L1068). The simulation reads the [Frontier Hunters scenario](../scenarios/frontier-hunters.jsonld) for the map and starting sites. It uses [`RTSData`](../scripts/engine/RTSData.gd#L25) for unit definitions when it creates the bases and workers. If you want to change where the base starts, open the scenario. To see how the game chooses and creates the starting units, open `_load_skirmish()`.
3. **The camera shows the Colony Hub and the HUD appears.** The simulation emits `scenario_loaded` once the match state is ready. [`RTSStart._on_scenario_loaded()`](../scripts/RTSStart.gd#L2026) switches to [`scenes/RTSMain.tscn`](../scenes/RTSMain.tscn). [`RTSMain._ready()`](../scripts/RTSMain.gd#L132) creates the 3D world view and HUD. They read the match state the simulation just prepared. At this point, the input → simulation → view loop from the architecture diagram takes over.

Why can the menu start the simulation before the battle scene opens? The [`[autoload]` section of `project.godot`](../project.godot#L14) tells Godot which nodes to add under the project’s root before the first scene. They stay there when the current scene changes. `RTSData` holds the catalog and `SimEngine` owns the match state, so both the title and battle can talk to them. `RTSCoop` handles session setup when you choose co-op. `GameControlServer` gives bots and end-to-end tests a way to interact with the running game. [Godot’s autoload documentation](https://docs.godotengine.org/en/4.8/tutorials/scripting/singletons_autoload.html)

**Watch the handoff in Godot.** With the title screen running, select **Remote** in the Scene dock of the Godot editor. Look for `RTSData`, `SimEngine`, and `RTSStart` under the root. Start the match and look again. `RTSStart` has given way to `RTSMain`, whose children include `RTSWorld3D` and `RTSHud`. The same `SimEngine` is still under the root. [Chapter 1’s Remote scene tree screenshot](01-your-first-match.md#run-the-game-and-read-its-output)

**If setup stops at the menu**, put a breakpoint inside `SimEngine.start_skirmish()` and check which map and options the button supplied. Then follow the return value back to `RTSMatchMenu._start_match()`. **If the battle opens but the starting units are missing**, inspect `SimEngine.units` in the debugger. Empty records point you toward match setup. Existing unit records point you toward the view that draws them. [Chapter 10 — Follow a right-click through Starfall](10-follow-a-right-click.md)

**Map Editor takes a different route to the same battle view.** Choose **Map Editor** from the title screen to open [`MapEditor.tscn`](../scenes/MapEditor.tscn). When you click **Playtest** inside the map editor, [`MapEditor._playtest()`](../scripts/editor/MapEditor.gd#L779) validates the map document, hands its current contents to the simulation, and opens [`RTSMain.tscn`](../scenes/RTSMain.tscn). You can see your edits in a battle before you save the map. [Chapter 15 — Build a battlefield in the Map Editor](15-build-a-map.md)

## Pick the file that owns the behavior

| If you want to change… | Start here |
| --- | --- |
| A Pioneer’s base speed or a structure’s cost | [`config/units.json`](../config/units.json) |
| What clicking or selecting a unit does | [`scripts/RTSMain.gd`](../scripts/RTSMain.gd) |
| Whether an order is valid or how a unit moves | [`scripts/engine/SimEngine.gd`](../scripts/engine/SimEngine.gd) |
| What the battlefield or command card looks like | [`scripts/RTSWorld3D.gd`](../scripts/RTSWorld3D.gd) or [`scripts/RTSHud.gd`](../scripts/RTSHud.gd) |
| Where a Frontier Hunters starting site is placed | [`scenarios/frontier-hunters.jsonld`](../scenarios/frontier-hunters.jsonld) |
| How the map editor saves and validates its data | [`scripts/editor/RTSMapDocument.gd`](../scripts/editor/RTSMapDocument.gd) |
| Which building the skirmish AI puts up next | [`scripts/engine/RTSSkirmishAI.gd`](../scripts/engine/RTSSkirmishAI.gd) |
| How co-op orders and snapshots move between peers | [`scripts/RTSCoopSession.gd`](../scripts/RTSCoopSession.gd) |
| How a bot issues orders and reads the result | [`scripts/GameControlServer.gd`](../scripts/GameControlServer.gd) and [`robos_rts_bot_sdk.py`](../robos_rts_bot_sdk.py) |

<details>
<summary>Editable Mermaid repository tree</summary>

```mermaid
flowchart LR
    root["games/robos-rts/"] --- project["project.godot"]
    root --- scenes["scenes/"]
    root --- scripts["scripts/"]
    scripts --- engine["engine/"]
    scripts --- editor["editor/"]
    root --- config["config/"]
    config --- catalog["JSON-LD catalogs"]
    config --- schema["starfall.shacl.ttl"]
    root --- scenarios["scenarios/"]
    root --- assets["assets/"]
    root --- tests["tests/"]
    root --- sdk["robos_rts_bot_sdk.py"]
    root --- runner["run_cucumber_tests.py"]
```

</details>

## Practice choosing a starting point

Open the project and find the three files you would inspect if a Pioneer moves correctly, its selection highlight is visible, but the command card shows the wrong action. Start in [`RTSHud.gd`](../scripts/RTSHud.gd) and trace where it gets the selected unit and its abilities. Your check is to identify the file that stores the selection, the file that defines the unit’s commands, and the file that displays them. In the next chapter, you’ll follow an order across those boundaries with the Godot debugger.

For the call-by-call path through a real match, see [Chapter 16 — Inside the engine during a co-op mission](16-inside-the-coop-engine.md).
