# Starfall Command runtime entities

*A reference for Chapter 3 and the pathfinding walkthrough*

A selected Pioneer is a record in `SimEngine.units`. Its `orders` list contains the player’s intent and its `path` list contains the waypoints the engine is currently following. `AStarGrid2D` is the shared Godot pathfinding object used for obstructed ground routes. `RTSWorld3D` reads the Pioneer’s tag and position to display it in the 3D world. [Simulation](../scripts/engine/SimEngine.gd), [3D world](../scripts/RTSWorld3D.gd), [Godot’s AStarGrid2D reference](https://docs.godotengine.org/en/4.3/classes/class_astargrid2d.html)

![Overview of Starfall Command’s runtime entities, showing unit definitions and orders, the AStarGrid2D navigation chain, and simulation state feeding the Godot visual nodes.](images/runtime-entities.png)

## Match data and tag relationships

This ER diagram describes live records. `MATCH` denotes the active simulation and its `match_state`. The other boxes map to dictionaries, or to records inside arrays of dictionaries. **UnitRecord** includes workers, combat units, buildings, and destructible rocks. The `is_structure` field identifies structures. A neutral record can have owner `0`, so its link to a player seat is optional. [State and spawning](../scripts/engine/SimEngine.gd), [type definitions](../scripts/engine/RTSData.gd)

```mermaid
erDiagram
    MATCH ||--o{ PLAYER_SEAT : holds
    MATCH ||--o{ UNIT_RECORD : indexes
    MATCH ||--o{ RESOURCE_DEPOSIT : indexes
    PLAYER_SEAT o|..o{ UNIT_RECORD : owns
    UNIT_TYPE ||..o{ UNIT_RECORD : defines
    UNIT_RECORD ||--o{ UNIT_ORDER : queues
    UNIT_RECORD ||--o{ PRODUCTION_JOB : queues_jobs
    UNIT_ORDER }o..o| UNIT_RECORD : targets
    UNIT_ORDER }o..o| RESOURCE_DEPOSIT : harvests
    UNIT_ORDER }o..o| UNIT_RECORD : references_foundation
    PRODUCTION_JOB }o..o| UNIT_TYPE : trains

    MATCH {
        string status
        int winner
        string reason
    }
    PLAYER_SEAT {
        int id "also the players dictionary key"
        string faction
        int crystal
        int aether
        float supply_used
        float supply_cap
    }
    UNIT_TYPE {
        string id
        string faction
        float radius
        int crystal_cost
        int aether_cost
        Dictionary weapon "when present"
    }
    UNIT_RECORD {
        int tag
        string unit_type
        int owner
        bool is_structure
        Vector2 pos
        float hp
        float build_progress
    }
    UNIT_ORDER {
        string type
        Vector2 target_pos "when present"
        int target_tag "unit or deposit"
        int structure_tag "set when construction starts"
    }
    PRODUCTION_JOB {
        string unit_type "training"
        string upgrade "research"
        float progress
        float total_time
        float supply_cost "training"
    }
    RESOURCE_DEPOSIT {
        int tag
        string resource_type
        Vector2 pos
        int amount
        float radius
    }
```

- **Identity and targeting.** `units` and `resources` are indexed by tag and share the same tag allocator. An order’s `target_tag` can resolve to a unit record or a deposit, depending on the command. A move can carry only a position. An unstarted build has a `structure_tag` of `0`. After the foundation spawns, the tag points back into `units`.
- **Two queues.** A worker’s `orders` run actions such as Move, Harvest, and Build. A Muster Hall’s `production_queue` tracks paid training and research jobs. The completed building or trained unit is itself a unit record.
- **Economy.** A worker’s cargo lives on its unit record until `_deliver_worker_cargo()` credits the owning seat. The HUD reads the seat’s balance and supply from `players`.

[Order and queue implementation](../scripts/engine/SimEngine.gd), [harvest walkthrough](09-inside-a-pioneer-harvest.md), [construction walkthrough](09-inside-provision-silo-construction.md), [production walkthrough](09-inside-rifleman-production.md)

## Navigation entities

```mermaid
flowchart LR
    Terrain["RTSTerrainGrid<br/>Cells, elevations, blocked rows"]
    Map["Scenario geometry<br/>Bounds, water, ledges, obstacles"]
    Static["Static footprints<br/>Grounded structures and present deposits"]
    Fill["_fill_navigation_grid()"]
    Grid["AStarGrid2D<br/>Default grid and clearance variants"]
    Trace["_trace_navigation_grid()<br/>Snap, query, smooth"]
    Order["Unit order<br/>Destination or target"]
    Prepare["_prepare_path()<br/>Uses the existing path when valid"]
    Path["Unit record<br/>path and nav_goal"]
    Neighbors["Ground and air collision bins<br/>Nearby moving bodies"]
    Steering["_apply_steering_and_push_resolution()"]
    Pose["Unit record<br/>pos and prev_pos"]

    Terrain --> Fill
    Map --> Fill
    Static --> Fill
    Fill -->|marks solid cells| Grid
    Order --> Prepare
    Prepare -->|obstructed ground route| Trace
    Grid -->|get_point_path| Trace
    Trace -->|checked waypoints| Path
    Prepare -->|direct route| Path
    Path -->|waypoint sets desired velocity| Steering
    Neighbors -->|local contacts| Steering
    Steering -->|updates position| Pose

    classDef godot fill:#e9f2ff,stroke:#315986,color:#14263b
    class Grid godot
```

| Entity or field | What to inspect |
| --- | --- |
| `RTSTerrainGrid` | Read `blocked_rows`, `bounds`, and `elevation_at()` for scenarios that use the sampled terrain grid. The simulation also accepts authored water, cliffs, ledges, and obstacle regions. |
| `astar_grid` and `_clearance_grids` | `_navigation_grid(radius, ignore_cliffs, cell_size, lattice_offset)` reuses the default infantry grid or looks up a cached variant. `_fill_navigation_grid()` sets the region, cell size, offset, diagonal mode, and octile heuristic, then marks solid terrain and footprints. `_rebuild_astar_grid()` clears the variants when navigation is dirty. |
| `AStarGrid2D` | Godot’s reference-counted 2D lattice pathfinder. The game calls `get_point_path(start, end, true)` so the search can return a partial route. `_trace_navigation_grid()` then checks and smooths those waypoints using the unit’s clearance. |
| `path` and `nav_goal` | The current route and requested destination on each unit. `_prepare_path()` can give flying units a direct destination. `compute_smooth_path()` can also take a clear ground segment directly or try a finer grid when a coarse path ends short. |
| Ground and air collision bins | The GDScript steering pass builds moving-body bins for separation and contact correction. The simulation’s `spatial_grid` and `_spatial_by_owner` support other spatial queries, including choke-yield ally searches and combat target selection. |

[Terrain implementation](../scripts/engine/RTSTerrainGrid.gd), [pathfinding and steering](../scripts/engine/SimEngine.gd), [Godot API](https://docs.godotengine.org/en/4.3/classes/class_astargrid2d.html), [measured grid rebuild and Pioneer detour](08-inside-astargrid2d.md), [two-Pioneer steering trace](08-inside-local-steering.md)

## Scripts and Godot objects around the simulation

Solid arrows show inputs, owned scene objects, or the direction state travels. Dotted arrows show optional backends. Labels such as `Node` and `Node3D` identify Godot base types. The host and guest boxes represent the same co-op script running in different roles.

```mermaid
flowchart LR
    subgraph Inputs["Scenarios and commands"]
        Document["RTSMapDocument<br/>RefCounted"]
        Scenario["Scenario JSON-LD"]
        Definitions["RTSData<br/>Node autoload"]
        Start["RTSStart<br/>Control"]
        Main["RTSMain<br/>Node2D"]
        Commander["RTSCommanderAI<br/>RTSSkirmishAI"]
        Bot["GameControlServer<br/>Node autoload"]
    end

    subgraph Core["Authoritative simulation"]
        Sim["SimEngine<br/>Node autoload"]
        Mission["RTSCoopMission or RTSCampaign"]
        Vision["RTSVision<br/>PlayerSight per seat"]
        Nav["AStarGrid2D<br/>RefCounted"]
        Native["Optional C++ movement and combat<br/>GDExtension backends"]
        ManagedVision["Optional C# VisionCoverage"]
    end

    subgraph Net["Co-op and replay"]
        Host["RTSCoopSession<br/>authority"]
        Peer["ENetMultiplayerPeer"]
        Guest["RTSCoopSession<br/>guest replica"]
        Replay["RTSReplay<br/>Node autoload"]
    end

    subgraph View["Local presentation"]
        World["RTSWorld3D<br/>Node3D"]
        Hud["RTSHud<br/>Node2D"]
        Camera["Camera3D"]
        Models["Units and deposits<br/>Node3D instances by tag"]
        Meshes["MeshInstance3D<br/>MultiMeshInstance3D for batches"]
        Audio["RTSAudio<br/>Node autoload"]
    end

    Document -->|exports| Scenario
    Scenario -->|seeds| Sim
    Definitions -->|defines types| Sim
    Start -->|opens battle scene| Main
    Main -->|local orders| Sim
    Main -->|host's own co-op orders| Host
    Main -->|guest's co-op orders| Guest
    Commander -->|issues orders| Sim
    Bot -->|submits actions| Sim
    Mission -->|objectives and scripted events| Sim
    Sim -->|builds and queries| Nav
    Sim -->|updates coverage| Vision
    Sim -.-> Native
    Vision -.-> ManagedVision
    Host -->|validates orders| Sim
    Sim -->|match state| Host
    Host -->|snapshots| Peer
    Peer -->|delivers| Guest
    Guest -->|remote orders| Peer
    Peer -->|delivers remote orders| Host
    Sim -->|commands and checkpoints| Replay
    Main -->|creates| World
    Main -->|creates| Hud
    Sim -->|positions and events| World
    Sim -->|player balances and unit data| Hud
    Vision -->|fog and remembered buildings| World
    Guest -->|interpolated replica state| World
    Guest -->|replicated player state| Hud
    World -->|owns| Camera
    World -->|syncs| Models
    World -->|draws geometry with| Meshes
    Sim -->|combat signals| Audio

    classDef godot fill:#e9f2ff,stroke:#315986,color:#14263b
    class Nav,Peer,Camera,Models,Meshes godot
```

`RTSWorld3D.sync_3d_entities()` matches simulation tags to visual instances and projects map `Vector2` coordinates into 3D ground positions using elevation and flight height. It can render repeated meshes in batches. Guests update a replica before the same view reads it. A snapshot contains match state, player records, unit records, deposit amounts, and recent events. The authority omits each unit’s cached `path` from that payload. [3D sync and batching](../scripts/RTSWorld3D.gd), [co-op snapshots](../scripts/RTSCoopSession.gd), [replay](../scripts/RTSReplay.gd), [Godot MultiMeshInstance3D](https://docs.godotengine.org/en/4.3/classes/class_multimeshinstance3d.html)

For a route you can step through, see [Inside a simulation tick](07-inside-a-simulation-tick.md). For the runtime boundary when a guest clicks the map, see [Inside a co-op guest move](16-inside-a-guest-move.md).
