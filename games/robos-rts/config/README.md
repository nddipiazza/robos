# Starfall configuration catalogs

The files here are game assets written in [JSON-LD 1.1](https://www.w3.org/TR/json-ld11/). Each record has a graph identity (`@id`), a RobOS schema class (`@type`), and a short `id` used by gameplay. The catalogs live next to the game and load from `res://config/` at startup.

| To change | Edit |
| --- | --- |
| Pioneer speed, a unit’s cost, a weapon, or what a building trains | [units.json](units.json) |
| Command labels, hotkeys and ability parameters | [abilities.json](abilities.json) |
| Competitive balance and command overrides | [ladder-balance.json](ladder-balance.json) and [ladder-abilities.json](ladder-abilities.json) |
| Co-op lanes, compositions and difficulty | [lantern-vault.json](lantern-vault.json) |
| Co-op wave timeline and additional Borer events | [lantern-vault-waves.json](lantern-vault-waves.json) |
| Cinematic dialogue and shot timing | [cutscenes.json](cutscenes.json) |
| Weapon presentation and sound | [attack-effects.json](attack-effects.json), [melee-effects.json](melee-effects.json) and [audio.json](audio.json) |

[RTSConfigGraph.gd](../scripts/engine/RTSConfigGraph.gd) indexes records by gameplay ID. It preserves authored order and converts tagged values, such as the `RTSGridSize` footprint of a building, into the native types that the engine already expects. Whole numbers without a decimal point are Godot integers. Position records use `x` and `y` for the map or `x`, `y` and `z` for the 3D world. Faction colors are written as hex where the components can be represented exactly.

[RTSData.gd](../scripts/engine/RTSData.gd) loads the unit and ability catalogs, derives campaign variants from their base definitions, and applies ladder overlays when required. Rule code still owns decisions such as paying for training, choosing a wave's lane at runtime or interpolating a shot. Ordered collections, including command cards, use JSON arrays. Related tuning tables have a typed `RTSConfigTable` record whose `value` carries the structured JSON consumed by the system.

The generic table shape checks a record’s identity and the presence of its JSON payload. Add a domain shape when it can catch a mistake the game would otherwise meet at runtime. For example, `RTSCoopWaveSchedule` exposes the wave list to SHACL. Its shapes require a timestamp, check the expected payload for each event kind, and reuse lane and raid-budget constraints across spawn groups. [Wave schedule shape](starfall.shacl.ttl#L72)

Restart the game after editing a catalog. Run the [SHACL](https://www.w3.org/TR/shacl/) shapes and local ID checks before committing configuration edits. In a Python environment where `pyshacl` is installed, run this from the repository root.

```sh
python -m pip install pyshacl
python games/robos-rts/tools/validate_config_graph.py
```

Map placements and scenario overrides continue to live in [scenarios](../scenarios/). Replays and player settings are written by the game.
