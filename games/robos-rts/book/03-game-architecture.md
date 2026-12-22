# Chapter 3 — How Starfall Command fits together

When a Pioneer refuses to move, where do you look first? The mouse click starts in the player controls, the movement rules live in the simulation, and the 3D world draws the unit at the resulting position. A bug at any of those points can look like the same stuck worker on screen. This chapter gives you a map of the systems so you can pick a starting point before you open the debugger.

## How a match runs

![Architecture diagram showing player orders entering the simulation, match state feeding the 3D world and HUD, and the roles of scenario data, AI, the bot API, and co-op.](images/game-architecture.png)

Start with the middle row. In a local match, `RTSMain.gd` turns a selection and a right-click into an order. `SimEngine.gd` owns the match state and advances it at 64 fixed ticks per game second. `RTSWorld3D.gd` draws terrain, units, and effects, while `RTSHud.gd` shows resources, selection, commands, and the minimap. A frame can show the result of several simulation ticks.

The surrounding systems provide the starting conditions and the other ways to drive a match.

- **Unit definitions and scenarios.** The KGraph catalog at `config/units.json` defines unit and structure types. `RTSData.gd` loads the definitions. A JSON-LD scenario supplies terrain, starting positions, resources, and other match settings. The map editor saves the scenario format that the simulation loads for playtesting.
- **AI and mission rules.** The skirmish AI spends resources and issues orders through the simulation’s command interface. Co-op mission rules handle objectives and waves such as the defense of the Lantern Temple.
- **Bots and tests.** `GameControlServer.gd` exposes actions and observations over HTTP. In headless backend tests, the harness can advance the clock in explicit steps. Live end-to-end tests use the normal frame clock.
- **Co-op.** A guest sends orders through `RTSCoopSession.gd`. The host or dedicated server checks player ownership and runs the match. Guests receive snapshots of the resulting state for display.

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

![Repository tree rooted at games/robos-rts with project settings, scenes, scripts and their engine and editor subdirectories, scenarios, assets, tests, and Python tools.](images/repository-layout.png)

Open [`project.godot`](../project.godot) first. The `run/main_scene` setting points to [`scenes/RTSStart.tscn`](../scenes/RTSStart.tscn), which opens [`scenes/RTSMain.tscn`](../scenes/RTSMain.tscn) for a battle. The `[autoload]` section identifies services Godot loads at startup, including `RTSData`, `SimEngine`, `RTSCoop`, and `GameControlServer`. For the map editor, start at [`scenes/MapEditor.tscn`](../scenes/MapEditor.tscn).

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
    root --- scenarios["scenarios/"]
    root --- assets["assets/"]
    root --- tests["tests/"]
    root --- sdk["robos_rts_bot_sdk.py"]
    root --- runner["run_cucumber_tests.py"]
```

</details>

## Practice choosing a starting point

Open the project and find the three files you would inspect if a Pioneer moves correctly, its selection highlight is visible, but the command card shows the wrong action. Start in `RTSHud.gd` and trace where it gets the selected unit and its abilities. Your check is to identify the file that stores the selection, the file that defines the unit’s commands, and the file that displays them. In the next chapter, you’ll follow an order across those boundaries with the Godot debugger.

For the call-by-call path through a real match, see [Chapter 16 — Inside the engine during a co-op mission](16-inside-the-coop-engine.md).
