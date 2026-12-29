# Chapter 9A — KGraph configuration from schema to spawn

The selected Pioneer is the first worker spawned for player one in a seeded Frontier Hunters skirmish. At tick 0 it has **45 HP**, **7.0 speed**, and a harvest order. We’ll follow the definition that supplied those stats all the way to the match record that the HUD reads.

[![Frontier Hunters paused at tick 0. The selected Pioneer beside the Colony Hub shows 45 of 45 health and speed 7.0 in the HUD.](images/kgraph-pioneer-tick-0.png)](images/kgraph-pioneer-tick-0.png)

*Actual Godot capture from the chapter lab. The green selection ring marks `pioneer_1182` in the seed-81 run.*

## Schema and data

| Layer | Where to find it | What it says about the Pioneer |
| --- | --- | --- |
| **Schema** | [`config/starfall.shacl.ttl`](../config/starfall.shacl.ttl#L21) | An `RTSUnitDefinition` may have at most one `speed` value, and the value must be at least zero. |
| **Authored data** | [`config/units.json`](../config/units.json#L535) | The `pioneer` record supplies `speed: 7.0`, `max_hp: 45.0`, and `crystal_cost: 50`. |
| **Live match state** | [`SimEngine.units[tag]`](../scripts/engine/SimEngine.gd#L2625) | This particular worker has an owner, a position, current health, and orders that change as the match advances. |

[![The schema supplies rules and the catalog supplies values to the offline SHACL check. Godot loads the same catalog at startup and the match creates a live Pioneer.](images/kgraph-schema-and-data.png)](images/kgraph-schema-and-data.png)

In [Chapter 1](01-your-first-match.md#read-the-json-ld-catalog) you read the Pioneer’s JSON object and changed its speed. When a JSON-LD processor reads the same file, it uses the context to expand `speed` to `https://robos.dev/schema#speed`. The shape’s path `robos:speed` expands to that same identifier. That’s how the schema finds the value to check, even though the file and the shape write the property name differently. [JSON-LD 1.1](https://www.w3.org/TR/json-ld11/), [SHACL](https://www.w3.org/TR/shacl/)

Keep the three identifiers straight as you follow the code. `@id` names the record in the graph, `@type` classifies it for SHACL, and the short `id` is the key used by the game. The faction’s `"worker": "pioneer"` is a string that the game resolves by short ID. The validator checks that reference separately. Changing the Pioneer’s speed is a data edit. Changing the permitted speed range for unit definitions is a schema edit.

[`starfall.shacl.ttl`](../config/starfall.shacl.ttl) uses **Turtle**, a text syntax for RDF. SHACL provides the vocabulary for the constraints. In VS Code, open Extensions, search for **Stardog RDF Grammars**, and install it for Turtle highlighting. If VS Code shows Plain Text for the file, select **Turtle** as its language mode. [Stardog RDF Grammars](https://marketplace.visualstudio.com/items?itemName=stardog-union.stardog-rdf-grammars)

The schema contains this property constraint inside `RTSUnitDefinitionShape`.

```turtle
sh:property [ sh:path robos:speed ; sh:maxCount 1 ; sh:minInclusive 0 ] ;
```

Here are the identifying fields and the tuning values we’ll follow, excerpted from the Pioneer record.

```json
{
  "@id": "urn:robos:starfall:units:pioneer",
  "@type": "robos:RTSUnitDefinition",
  "id": "pioneer",
  "name": "Pioneer",
  "faction": "humans",
  "is_worker": true,
  "crystal_cost": 50,
  "build_time": 17.0,
  "max_hp": 45.0,
  "radius": 0.85,
  "speed": 7.0
}
```

The Meridian Guard record in [`factions.json`](../config/factions.json#L10) has `"worker": "pioneer"`. That reference tells the skirmish setup *which* worker to create. The [Frontier Hunters scenario](../scenarios/frontier-hunters.jsonld) supplies the battlefield and available starts.

## Check the data before launching

From the repository root, use a Python environment with `pyshacl` installed. Use `python3` if that is the name of your Python command.

```sh
python -m pip install pyshacl
python games/robos-rts/tools/validate_config_graph.py
```

1. **Read the catalog.** `main()` loads each configuration file as JSON. The `checked_object()` hook rejects duplicate object keys, and `main()` checks record IDs and graph identities for duplicates.
2. **Evaluate the schema.** RDFLib parses the JSON-LD into a graph. The call to `pyshacl.validate()` takes that data graph and the separate Turtle shapes graph. `sh:targetClass robos:RTSUnitDefinition` selects the Pioneer. The speed rule uses `sh:maxCount 1` and `sh:minInclusive 0`. Inherited shapes also require a nonempty `id` and `name`, and the unit shape checks the allowed faction values.
3. **Resolve gameplay references.** If SHACL passes, the Python tool uses `check_reference()` for the fields that use short IDs. In this trace it verifies that the Meridian Guard’s worker reference resolves to a record in [`units.json`](../config/units.json). [Validator source](../tools/validate_config_graph.py#L28), [unit definition shape](../config/starfall.shacl.ttl#L21)

On a practice branch, set the Pioneer’s `speed` to `-1.0` and run the validator again. The observed report showed `Conforms: False`, with the focus node `urn:robos:starfall:units:pioneer`, result path `robos:speed`, and constraint `MinInclusiveConstraintComponent`. The file parsed as JSON, so the violation came from the schema. Restore `7.0` and verify the pass before you run the game.

Run the Python command separately during authoring. When Godot starts, the GDScript loader checks and decodes the compact files directly.

The schema checks each record according to its class. An `RTSConfigTable` with a `value` declared as `@json` gets an identity and payload check. For the Lantern Vault timeline, `RTSCoopWaveSchedule` exposes the individual events to SHACL. Its wave shape catches a missing `at`, and its shared lane and budget shapes catch a bad lane or an out-of-range tech level inside a spawn group. Use a domain shape when a field-level check can prevent a runtime error. [Generic table and wave shapes](../config/starfall.shacl.ttl#L66), [Lantern Vault wave data](../config/lantern-vault-waves.json)

Research offers use the same idea for prices. The research shape reuses the purchase shape’s nonnegative crystal and aether constraints, and the regression test proves that a negative Burrow price fails the check. The validator also cross-checks a mercenary’s unit ID against the runtime roster and a campaign mission ID against its scenario file. [Purchase and research shapes](../config/starfall.shacl.ttl), [Regression cases](../tools/test_validate_config_graph.py)

## Tune rules shared by many units

Use [`simulation-tuning.json`](../config/simulation-tuning.json) for a rule that applies across unit definitions. For example, `economy.crystal_yield` is **5** for a normal field, and `economy.rich_crystal_yield` is **7** for a rich field. [`SimEngine.gd`](../scripts/engine/SimEngine.gd) loads those values at startup. During a match, `_process_worker_harvest_order()` calls `deposit_yield()` to choose the amount. The worker carries that amount until it reaches a drop-off, where the engine credits the player. You can change the yield without editing either function. [Simulation tuning data](../config/simulation-tuning.json#L10), [startup load](../scripts/engine/SimEngine.gd#L56), [harvest rule](../scripts/engine/SimEngine.gd#L4964), [yield rule](../scripts/engine/SimEngine.gd#L2417)

In the same catalog, `construction.cancellation_refund` sets the **75%** refund for an active construction site, and the schema requires a fraction between 0 and 1. The simulation charges for a build order when it accepts the order. It refunds the full reserved cost if you cancel before construction starts, then uses the authored fraction once a site exists. Timed rules such as lowering a Silo use game seconds in the catalog and convert to ticks once using the engine’s fixed 64 Hz clock. [Construction values](../config/simulation-tuning.json#L23), [simulation shape](../config/starfall.shacl.ttl#L340), [site refund](../scripts/engine/SimEngine.gd#L5461)

## Godot’s actual call order

```mermaid
flowchart TB
    schema["Schema · starfall.shacl.ttl"]
    data["Data · units.json · pioneer · speed 7.0"]
    check["Offline validation · validate_config_graph.py"]
    schema -. shape rules .-> check
    data -. graph data .-> check

    subgraph Boot["GODOT STARTUP"]
        init["RTSData · units property initializer"]
        records["RTSConfigGraph.load_records()"]
        read["_read_graph() · parse the @graph array"]
        decode["_decode() · recover native values"]
        index["RTSData.units indexed by pioneer"]
        init --> records --> read --> decode --> index
    end
    data --> init

    subgraph Match["FRONTIER HUNTERS SKIRMISH"]
        menuStart["RTSMatchMenu._start() → _start_match()"]
        start["SimEngine.start_skirmish() → skirmish_map_config()"]
        map["_load_skirmish() · slot and faction → roster.worker"]
        spawn["spawn_unit()"]
        get["RTSData.get_unit_def()"]
        live["SimEngine.units[tag] → unit_spawned"]
        order["issue_SmartHarvest() → issue_command()"]
        menuStart --> start --> map --> spawn --> get
        get --> live --> order
    end
    index --> get
```

### Startup loads the definition

1. Godot instantiates the **RTSData autoload** from [`project.godot`](../project.godot). The `units` property initializer calls `ConfigGraph.load_records()`. The same loader indexes the faction file by gameplay ID. Both initializers run before `RTSData._ready()` adds derived definitions and voice data. [Autoload order](../project.godot#L14), [property initializers and `_ready()`](../scripts/engine/RTSData.gd#L28), [Godot autoloads](https://docs.godotengine.org/en/4.8/tutorials/scripting/singletons_autoload.html)
2. `load_records()` calls **`_read_graph()`**. It reads the file at the preloaded asset’s resource path, tags integer tokens in the in-memory text, and calls `JSON.parse()`. Quoted IDs and descriptions pass through unchanged. The parser returns the `@graph` array to `load_records()`. The tagging lets `50` become a Godot `int` while `7.0` stays a `float`. [`_read_graph()`](../scripts/engine/RTSConfigGraph.gd#L37)
3. Back in **`load_records()`**, the loader checks the exact `@type` and the short ID, then strips the graph metadata. **`_decode()`** walks the record, restoring integer tokens and any tagged Godot types. For instance, a building’s `RTSGridSize` becomes `Vector2i`. The Pioneer gets stored at `RTSData.units["pioneer"]`. [`load_records()`](../scripts/engine/RTSConfigGraph.gd#L7), [`_decode()`](../scripts/engine/RTSConfigGraph.gd#L62)

```gdscript
# RTSData.gd
var units: Dictionary = ConfigGraph.load_records(preload("res://config/units.json"), "RTSUnitDefinition")
```

### Skirmish spawns the worker

| Order | GDScript call | What it does for this Pioneer |
| --- | --- | --- |
| 1 | [`RTSMatchMenu._start()` → `_start_match()`](../scripts/RTSMatchMenu.gd#L638) | **Start new match** reads the selected map. `_start_match()` passes the faction and other lobby settings to the simulation. |
| 2 | [`SimEngine.start_skirmish()`](../scripts/engine/SimEngine.gd#L1068) → [`skirmish_map_config()`](../scripts/engine/SimEngine.gd#L1089) | Loads the scenario and applies the chosen options, then hands the result to `_load_skirmish()`. |
| 3 | [`_load_skirmish()`](../scripts/engine/SimEngine.gd#L1097) → `reset_state()` → `resolve_factions()` | Resets the match, assigns starting sites from the seed, and resolves the seats’ faction choices. For seat one, `RTSData.faction_info["humans"].worker` yields `"pioneer"`. The loop calls `spawn_unit()` twelve times, placing the workers around the Colony Hub. [Worker loop](../scripts/engine/SimEngine.gd#L1171) |
| 4 | [`spawn_unit()`](../scripts/engine/SimEngine.gd#L2470) → [`RTSData.get_unit_def()`](../scripts/engine/RTSData.gd#L77) | Looks up the definition by lowercase ID. This local skirmish uses the base definition. Modes that activate ladder balance can get an overlay from [`ladder-balance.json`](../config/ladder-balance.json). |
| 5 | [`spawn_unit()` resumes](../scripts/engine/SimEngine.gd#L2479) → `unit_footprint_radius()` → `_recompute_supplies()` → `unit_spawned` | Allocates a tag, copies base speed and health, and derives the live radius using the mobile scale. It adds match fields such as position, owner and empty orders, stores the record in `units[tag]`, recomputes supply, and emits the signal. [Registration and signal](../scripts/engine/SimEngine.gd#L2625) |
| 6 | [`_load_skirmish()`](../scripts/engine/SimEngine.gd#L1186) → [`issue_SmartHarvest()`](../scripts/engine/SimEngine.gd#L11171) → `issue_command()` | The call to `spawn_unit()` returns to the setup loop. The loop sends the new tag to `issue_SmartHarvest()`, which resolves a deposit and sends the regular harvest command. The unit has an order by the time the scenario finishes initializing. |

`pioneer` identifies a unit **type**. `pioneer_1182` and tag `1182` identify one **instance** in this run. Other seeds or maps can produce different tags. Damage and orders belong to that instance. The 50-crystal cost and 17-second build time describe training this type later. Skirmish setup grants these opening workers directly and starts the player at 50 crystal. The production chapter follows the cost checks and queue for a paid order. [Rifleman production](09-inside-rifleman-production.md)

After the view opens, `RTSMain._process()` calls `RTSWorld3D.sync_3d_entities()`, which reads the simulation’s unit registry. The selection panel uses `SimEngine.effective_move_speed(u)` when it formats the **Speed** row. At this opening snapshot the Pioneer has no movement modifier, so the HUD reads **7.0**. [View update](../scripts/RTSMain.gd#L680), [HUD speed readout](../scripts/RTSHud.gd#L1846)

## Run the trace

From the Starfall project folder, run the [chapter lab](labs/chapter-09a/trace_pioneer_config.gd) with Godot 4.8.

```sh
godot --headless --path . --script res://book/labs/chapter-09a/trace_pioneer_config.gd
```

The lab listens to `unit_spawned` before it calls `start_skirmish()` with seed 81. It records the first player-one Pioneer’s tag as the signal fires, then reads the same tag from `sim.units` after match setup.

```text
Catalog: id=pioneer speed=7.0 crystal_cost=50 cost_type=int
Spawn signal: id=pioneer_1182 tag=1182 owner=1 tick=0
Live: pioneer_1182 speed=7.0 hp=45 radius=0.85 order=harvest
PASS
```

To reproduce the figure, run the same lab in graphical Godot. Give it a PNG path in an existing folder.

```sh
godot --path . --resolution 1600x900 --script res://book/labs/chapter-09a/trace_pioneer_config.gd -- "--capture=$HOME/godot-projects/pioneer.png"
```

Now try the Chapter 1 edit again. Set `speed` to `14.0` in the data catalog, rerun the schema check, and launch a fresh process. Both the catalog line and the live line should say **14.0**. The schema still accepts the record because the permitted range is unchanged. For the next step, use the worker’s tag to follow its [first harvest trip](09-inside-a-pioneer-harvest.md).
