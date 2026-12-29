# Appendix B — Commands and scenario fields

These commands run from [`games/robos-rts`](..). Use the `godot` and `python` commands from [the setup chapter](00-before-you-start.md#make-godot-available-in-your-terminal) and [the Python setup](19-end-to-end-tests-with-small-maps.md#set-up-python).

```sh
# Import checked-in assets the first time.
godot --headless --editor --import --path .

# Start normally, or load a named scenario into the battlefield.
godot --path .
godot --path . -- --scenario=res://scenarios/lantern-vault-ravine.jsonld

# Open the map editor on the same scenario.
godot --path . res://scenes/MapEditor.tscn -- --map=lantern-vault-ravine

# Focused headless rule test.
godot --headless --path . --script res://tests/test_frontier_navigation.gd

# A live-clock run, with recording.
python -X utf8 run_cucumber_tests.py --realtime --record
```

The examples open the [Lantern Vault scenario](../scenarios/lantern-vault-ravine.jsonld), launch [the Map Editor](../scenes/MapEditor.tscn), run [the Frontier navigation test](../tests/test_frontier_navigation.gd), and record a match with [the Cucumber runner](../run_cucumber_tests.py).

For rendered Behave examples, follow [Run the feature](19-end-to-end-tests-with-small-maps.md#run-the-feature) to set `RTS_MODE` in your shell.

The direct Lantern Vault scenario load is useful for inspection. For a specific difficulty or second seat use the [co-op chapter](17-a-co-op-defense-mission.md) or the [editor playtest setup](15-build-a-map.md). Paused fixtures use the HTTP `/step` request or a GDScript call to `step_ticks()`.

## Common scenario fields

| Field | Purpose |
| --- | --- |
| `name` or `rdfs:label` | Display label. |
| `seed` | Repeatable starting decisions where the game uses randomness. |
| `paused` | Hold the automatic clock for a scripted fixture. |
| `decor` | Turn decorative elements on or off in visual fixtures. |
| `mode` | Choose rules such as `"skirmish"` or `"coop"`. A small neutral fixture can omit it. |
| `map.width`, `map.height` | Playfield extent in map units. |
| `map.terrain_grid` | Optional path to sampled elevation and pathing. |
| `map.expansions` | Authored points for expansion sites. |
| `players` | Seat properties keyed by string seat ID, such as faction, crystal and aether. |
| `resources[]` | Deposits with `id`, `type`, position and amount. |
| `units[]` | Placements with `id`, `type`, `owner`, `x` and `y`. Optional fields can set count, spread or HP. |
| `fog_of_war` | Whether vision and fog affect what each side can see. |

Use fixture IDs for human-readable test references. The simulation assigns a numeric tag on load. Compare [The Lantern Vault scenario](../scenarios/lantern-vault-ravine.jsonld) for mission fields and [Chapter 11](11-isolate-a-gameplay-bug.md) for a minimal fixture.

## Local control API

The default game control port is 18095. The [Python SDK](../robos_rts_bot_sdk.py) wraps the routes in [GameControlServer.gd](../scripts/GameControlServer.gd).

| Request | Use it for |
| --- | --- |
| `GET /health` | Check that the process is available, and read its game clock and mode. |
| `GET /observation` | Read current game state, including unit tags and resource balances. |
| `POST /scenario` | Load a map by slug or provide a fixture dictionary. |
| `POST /action` | Send simulation intent using tags, command, point or target tag, and queue flag. |
| `POST /step` with `{"count":64}` | Advance a paused fixture one second on the simulation clock. |
| `POST /input` and `GET /ui` | Drive a rendered UI and inspect its state. |
| `GET /performance` | Measure a live clock with the chapter’s warmup and sample windows. |
| `POST /editor` | Drive the Map Editor load, change, save and playtest actions. |

For a real-time run, advance the frame clock naturally. For co-op, send gameplay orders through the session and inspect what the host accepted. The control API restricts mutating calls during network play.
