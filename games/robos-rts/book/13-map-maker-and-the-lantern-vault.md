# How The Lantern Vault was built

The Lantern Vault gives two commanders one objective and several places to look. Their bases occupy the western and southern edges of the central plateau around the temple. The southwest ramp is the first ground approach. The northwest and southeast causeways open as the mission progresses. The broken northeast bridge reads as another approach from above, but the gap turns it into an air lane. Outside the plateau, side branches hold the guarded Rift Monoliths.

![The game's tactical preview of The Lantern Vault with the temple, the two commander starts, expansions, Monoliths, and the southwest, northwest, southeast, and northeast approaches.](images/lantern-vault-tactical-overview.webp)

The chapter starts with the layout and the revisions we can recover from Git. Then it opens the same map in the editor and follows its data into Godot’s renderer, pathfinding, and mission director. Coordinates use map `(x, y)`. North is the top of the tactical view. In the 3D scene, map Y becomes Godot’s Z, and terrain elevation becomes Godot’s Y.

## 1. How the layout changed

| Revision | What the checked-in map shows |
| --- | --- |
| December 3, 2026 | The basalt defensive basin is **192 × 144**, with the temple at `(96, 64)`, polygon cliffs, and four entry names, West, North, East, and Rear. |
| December 5, 2026 | The basin grows to **208 × 200**. The temple moves to `(108, 92)`. The scenario adds expansion coordinates and substantially more deposits and unit placements. The rebuild ties the approaches to destructible gates, flying threats, and hybrid waves. |
| December 11, 2026 | The current **480 × 480** Broken Wheel appears. The scenario refers to a sampled terrain asset, moves the temple to `(252, 226)`, names its four corner approaches SW/NW/SE/NE, and supplies interior drop zones. |
| December 13–14, 2026 | The expansion vents gain their own destructible covers. The main ramp gains two rock piles, temple and lane rocks grant shared sight, and side Vault Borer sites move off the causeways. |

The terrain asset and scenario diffs record the layout revisions. The checked-in map files omit the original terrain generator and authoring session, so the reconstruction uses the saved geometry, mission rules, and current editor workflow. [First basin](https://github.com/nddipiazza/robos/commit/e8c231b81), [larger basin](https://github.com/nddipiazza/robos/commit/8c0e62171), [sampled Broken Wheel](https://github.com/nddipiazza/robos/commit/a4d418248), [expansion vent covers](https://github.com/nddipiazza/robos/commit/25d971c8f), [main ramp rocks](https://github.com/nddipiazza/robos/commit/e526b7a3b), [shared vision](https://github.com/nddipiazza/robos/commit/6711258f3), [side Borer sites](https://github.com/nddipiazza/robos/commit/020903bce)

## 2. Lay out the objective, bases, and economy

![In-game playtest view across the central plateau. The west Colony Hub has its Pioneer group and nearby resource arc, and the Lantern Temple sits on the brighter central plaza.](images/lantern-vault-temple-plateau.webp)

Start with the place players must defend. The neutral `lantern_temple` sits on the octagonal plateau at **`(252, 226)`**, at elevation **+2**. The spokes below it use elevation **0**. The terrain around the temple includes a no-build area. A Silo at `(261, 226)` fails placement, while the areas at `(188, 226)` and `(252, 290)` are buildable. The two bases have space to train units and put up defenses while the plaza stays open.

| Site | Hub position or reserved pad | Deposits |
| --- | --- | --- |
| Commander 1, west | Hub `(168, 226)` | Eight crystal fields in an arc on the west side. Two vents at `(159.2, 247.8)` and `(159.2, 204.2)`. |
| Commander 2, south | Hub `(252, 312)` | Eight crystal fields in a southern arc. Two vents at `(274.6, 318.5)` and `(230.9, 322.3)`. |
| North expansion | Pad `(246, 152)` | Seven crystal fields to the north. Vents at `(225.6, 143.8)` and `(266.4, 143.8)`. |
| East expansion | Pad `(328, 234)` | Seven crystal fields to the east. Vents at `(336.2, 213.6)` and `(336.2, 254.4)`. |

The co-op scenario places the two Hubs directly with owner IDs **1** and **2**. Each Pioneer entry expands to a group of 12 with `spread: 2.2` and `auto_harvest: true`. Each commander begins with **50 crystal, 0 aether, and no combat units**. The scripted raid director owns seat **3**. The temple uses owner **0**, and the destructible basalt rocks use owner **4**. These owner IDs and positions are part of the scenario’s behavior. Swapping two cosmetic colors does not move the starts or change those relationships.

When reproducing the layout, leave the deposit arcs on the outer side of each Hub. Playtest the first harvest round trip and the outlet toward the temple. Check that a worker can approach an unfinished structure and that infantry can leave the producer once it finishes. A depot that looks neatly aligned in the editor can still overlap a Hub’s worker traffic or a build footprint. [Scenario entries](../scenarios/lantern-vault-ravine.jsonld), [startup checks](../tests/test_coop_mission.gd#L353), [worker harvest trace](09-inside-a-pioneer-harvest.md)

## 3. Give each approach a job

| Approach | World-space entry | What happens there |
| --- | --- | --- |
| **SW · Main Ramp** | `(24, 456)` | The opening ground waves come up this approach. `sw_west_lane_rock` at `(168, 302)` and `sw_east_lane_rock` at `(178, 312)` close it at tick zero. Raiders breach the two piles on the way to the temple. |
| **NW · Causeway** | `(24, 24)` | `nw_lane_rock` at `(140, 136)` gates a second ground front. A perpendicular branch leads to the Monolith at `(174, 56)`. |
| **SE · Causeway** | `(456, 456)` | `se_lane_rock` at `(344, 340)` gates a third ground front. Its side branch reaches the Monolith at `(440, 344)`. |
| **NE · Broken Bridge** | `(454, 26)` | The gap near `(342, 138)` breaks the ground connection. The lane’s `air_only` flag tells the mission director to use flying units here. |

The southwest side branch leads to the Monolith at `(70, 316)`. Each Monolith’s placed unit carries an ID. A matching position in `monolith_guards` tells the director where to assemble the guards. The director chooses the unit types for the enemy archetype and constructs its outposts around the lane `base_anchor` positions at runtime. The preview’s outer red squares mark those anchors.

Inside the plateau, `map.drop_zones` supplies four landing points at `(138, 226)`, `(252, 344)`, `(296, 184)`, and `(208, 270)`. Dropped squads can create a fight behind the ramps. Along the ground approaches, `creep_slots` supply successive positions for enemy fortifications such as bunkers, turrets, or alien defenses. The director can use one slot at a time while the associated outer base still has structures and workers.

`raid_lanes` connects geography to the wave schedule. In the current implementation, `RTSCoopMission._spawn_lane_unit()` computes its formation axes from **entry to temple**. It places six units per row at 2.4-unit lateral spacing and 2.8-unit depth, clamps their positions to the map, and sends them toward the temple with Attack Move. The loader retains the authored `formation` field, but this spawn function derives its directions from the endpoints. If you move an entry, check where the entire first row lands and where it actually routes. The current first wave arrives at **3:00 Brutal**, **3:30 Hard**, **4:00 Normal**, and **4:30 Casual**, measured on the simulation clock. [Lane data](../scenarios/lantern-vault-ravine.jsonld), [director setup](../scripts/engine/RTSCoopMission.gd#L140), [schedule](../scripts/engine/RTSCoopMission.gd#L301), [formation spawning](../scripts/engine/RTSCoopMission.gd#L596), [guard and outpost placement](../scripts/engine/RTSCoopMission.gd#L727)

## 4. Use destructible obstacles to change the map during play

![Game captures of the paired rock piles sealing the southwest ramp and the three rocks at the north expansion, with the two smaller piles covering its aether vents.](images/lantern-vault-rock-gates.webp)

- **Ramp and causeway gates.** The scenario gives each of the four lane rocks **2,000 HP** and a **7.6-unit radius**. Those footprints matter. The initial path test checks that each ground front is disconnected from the temple. The breach test observes the first hit and the removal of the rock, then asks for a fresh route to the temple. Deleting a rock removes a footprint. The underlying ramp is still present.
- **Expansion gates.** The Hub pads have **1,200 HP** rocks with a **5.2-unit radius**. Moving a Hub marker without moving the corresponding rock can leave the expansion effectively ungated. Each pad also has two independently gated vents. The scenario gives the expansion vents IDs beginning with `exp_`. The mission creates smaller cover rocks at those resource positions and links each rock to its vent. Destroying one cover opens that vent for an Aether Tap even if the other vent and the Hub pad are still blocked. The vent rocks have 500 HP on Casual or Normal, and 1,000 HP on Hard, Brutal, or Brutal+.
- **Sight changes with the gates.** `objective_vision` gives the temple a radius of **120** and lane rocks a radius of **40**. The active lane rocks share their view with both allied seats and see across cliffs. When a rock goes away, the team loses that rock’s sight source. Previously seen terrain can return to explored fog.
- **Vault Borer clearance.** A stationary Borer placed in the middle of a causeway can interfere with the traffic that follows it. The side approaches now have `borer_sites` in pockets. With the side-site and storm-blast options active, the NW schedule tests sites beginning at `(99, 69)` and the SE schedule starts at `(415, 374)`. The director skips candidate sites too close to an active Borer and falls back to positions around the lane battery when the special site list is unavailable.

[Rock footprints and vent IDs](../scenarios/lantern-vault-ravine.jsonld), [vision and gate initialization](../scripts/engine/RTSCoopMission.gd#L203), [vent covers](../scripts/engine/RTSCoopMission.gd#L288), [Borer placement](../scripts/engine/RTSCoopMission.gd#L622), [breach checks](../tests/test_coop_mission.gd#L402)

The first southwest gap becomes walkable while the west rock still stands. Follow the terrain samples, the first Sunblade, and the two separate openings tick by tick. [Inside the Southwest Main Ramp breach](13-inside-the-southwest-ramp.md)

## 5. Open the map and read the editor

From [`games/robos-rts`](..), import the project once and launch the editor directly into the mission:

```sh
godot --headless --editor --import --path .
godot --path . res://scenes/MapEditor.tscn -- --map=lantern-vault-ravine
```

The direct launch opens [`scenes/MapEditor.tscn`](../scenes/MapEditor.tscn). With the project’s [Bash launcher](../map-editor.sh), run `./map-editor.sh lantern-vault-ravine`. The editor also accepts a scenario file path. **F** fits the full map, the wheel zooms about the cursor, and middle-drag or Space plus left-drag pans. The tool column shows the current shortcuts.

![Map Editor open on The Lantern Vault, with the west Colony Hub selected. The canvas shows placed objects and deposits, and the inspector shows the Hub's type and owner.](images/lantern-vault-map-editor.webp)

| Tool or panel | What to do with it |
| --- | --- |
| **Select / Move (Q)** | Pick a placed item, drag it or enter exact coordinates, and inspect its properties. The Hub, resource icons, and rock footprints are visible even though the underlying sampled relief is absent from the canvas. |
| **Terrain Brush (B), Bucket Fill (V), Sample Terrain (I)** | On a brush-authored map, paint 4-unit cells, fill a bounded connected region, or sample a cell. Set the brush size and snap increment in the tool column. Use undo after a stroke to check that one gesture is one edit. |
| **Cliff Wall (W), High Ground (E), Ramp (R), Land Crossing (C)** | Drag rectangular regions for maps built from editor geometry. A ramp rises toward an adjoining plateau, with a west-high default when it has no matching plateau. Paint or drag the passage wide enough for the footprint you expect to use, then test it in 3D. |
| **Start Location (S), Expansion Site (A)** | Drop numbered markers for skirmish starts and expansions. The co-op scenario supplies explicit unit placements for its two starts. An expansion marker is a candidate base location. Place deposits and blockers around it separately. |
| **Crystal Field (M), Aether Vent (G), Unit / Structure (U)** | Place deposits and spawns. Set the resource amount, unit type, owner, count, spread, and health overrides in the inspector. Unit group placement uses the same pattern the engine will expand on load. |
| **Visible Layers, map and player fields** | Turn grid, resources, units, and markers on or off for inspection. Edit scenario dimensions and player starting conditions for a map you’re building. Leave the play mode selector as it is for the co-op asset so the source retains `mode: "coop"`. |

Lantern Vault’s top-down editor view is an object-placement view. `MapCanvas._draw()` draws editor geometry, painted cells, deposits, units, and markers. The detailed Broken Wheel relief comes from the external terrain grid and is visible in the tactical preview and 3D playtest. Use those views to inspect the chasm and the elevation changes. The palette’s player selector offers seats 1–3. The existing neutral temple and owner-4 rocks are loaded from the scenario. Their ownership, lane IDs and other mission metadata can be edited explicitly in the source file or through the editor API. [Editor tools](../scripts/editor/MapEditor.gd), [inspector](../scripts/editor/MapEditor.gd#L490), [canvas draw pass](../scripts/editor/MapCanvas.gd#L249), [lobby preview](../scripts/RTSCoopPreview.gd#L22)

## 6. Know which file owns the change

| File | Owns |
| --- | --- |
| [lantern-vault-ravine.jsonld](../scenarios/lantern-vault-ravine.jsonld) | Map dimensions, scenario mode, starting units/resources, rock IDs, expansion and drop points, vision, wave-entry coordinates, and Monolith guard locations. |
| [lantern-vault-ravine-terrain.json](../assets/terrain/lantern-vault-ravine-terrain.json) | Sampled elevations, cell permissions, playable bounds, and cliff-edge alignment. |
| [RTSCoopMission.gd](../scripts/engine/RTSCoopMission.gd) | When and what to spawn, how lane coordinates are consumed, dynamically placed groups and obstacles, difficulty tuning, and objective rules. |
| [RTSCoopPreview.gd](../scripts/RTSCoopPreview.gd) | The lobby map. It prefers the checked-in WebP backdrop and draws the scenario markers over it. It can generate a texture from the terrain grid if that backdrop is unavailable. A terrain edit can require updating the backdrop as well. |

### The sampled terrain format

The `map.terrain_grid` field points to a **480 × 480** grid of pathing cells and a **481 × 481** grid of height vertices. One Base64 string holds each row. `RTSTerrainGrid.load_grid()` validates both row counts and byte widths. Its playable rectangle is `[12, 12, 456, 456]` in `[x, y, width, height]` order, within the larger asset. Keep the scenario dimensions and both arrays in sync if you resize the terrain.

Each height byte represents `(byte - 128) / 16` map units. A byte of 160 is the plateau’s +2, 128 is a spoke’s 0, and 80 is −3. The two low bits of each pathing byte encode open ground (0), cliff (1), water or void (2), and no-build ground (3). The road flag is bit 2, value 4. This lets the mesh material and the path permissions come from the same cell. A no-build tile can still be walked across. The cliff-edge alignment pass checks steep triangles next to painted cliffs or water and preserves explicitly painted roads.

The renderer builds 32-cell chunks in `RTSWorld3D._build_terrain_grid()`. Its per-cell mesh uses the same triangle diagonal as `RTSTerrainGrid.elevation_at()`. Placement checks the terrain cell types and the structure footprint. Pathfinding rasterizes terrain and unit footprints into its own A* lattice and rechecks continuous segments against the terrain grid. Think of the terrain samples as the ground data and the A* cells as a route-search index rebuilt from that data. To open a new crossing in the Broken Wheel, change the sampled heights and permissions for the opening, then inspect the 3D geometry and test the resulting route. [Grid format and collision](../scripts/engine/RTSTerrainGrid.gd#L20), [mesh construction](../scripts/RTSWorld3D.gd#L880), [pathfinding chapter](08-pathfinding.md)

### How a brush stroke and a save work

1. `MapCanvas._gui_input()` receives the mouse event. The canvas applies its view offset and scale to find the world point, then snaps it to the selected increment. Dragging updates the relevant terrain brush, rectangle, or item.
2. `RTSMapDocument.paint_terrain()`, `fill_terrain()`, and the item helpers update the in-memory document. Painted terrain uses 4-unit cells and the brush and flood-fill primitives under [`third_party/crusade`](../third_party/crusade). A stroke records one snapshot for undo. Hit tests account for unit sizes and grouped spawn positions.
3. `RTSMapDocument.to_scenario()` starts from copies of the original scenario and map dictionaries, then merges edited values back into them. A field the canvas does not draw, such as `raid_lanes`, `drop_zones`, or a rock’s radius, can survive an editor round trip. `save_file()` writes a sibling temporary file, flushes and closes it, then renames it into place.
4. **F5** calls `MapEditor._playtest()`, validates the editable document, and sends its current serialization to `SimEngine.load_scenario_dict()`. The engine loads the external terrain, configures map geometry, spawns the authored units and deposits, starts the co-op director, and rebuilds navigation for the added mission objects. **F10** returns to the same in-memory document and undo history.

[Canvas input](../scripts/editor/MapCanvas.gd#L75), [paint and fill](../scripts/editor/RTSMapDocument.gd#L226), [save and merge](../scripts/editor/RTSMapDocument.gd#L302), [playtest handoff](../scripts/editor/MapEditor.gd#L779), [return to editor](../scripts/RTSMain.gd#L3084), [simulation loader](../scripts/engine/SimEngine.gd#L889)

## 7. Make a playable map variant

Make the north expansion easier to claim without changing its geography. The change is small enough to verify in one playtest.

1. Open the shipping map. Use **Save As** to write a separate `lantern-vault-lab.jsonld`. In the copy, keep `mode: "coop"` and set top-level `difficulty: "medium"`. The current editor fills missing difficulty with `"normal"`, a skirmish value. The co-op loader expects `"medium"` for the difficulty shown in-game as **Normal**. With the original map opened through the normal Co-op menu, the lobby supplies this setting. A direct F5 playtest needs it in the copy. Reopen the copy after a text edit.
2. Find the unit with `id: "exp_north_rock"` and change `hp` from **1200** to **900**. Keep its position and radius. The rock’s ID identifies which obstacle you are editing, even when the same basalt model appears in several places. Keep the external terrain path pointed at the existing asset for this exercise.
3. Press **F5** and inspect the north expansion at `(246, 152)`. The rock should draw in the same place and have **900 HP**. The two gas rocks still use the mission’s full 500 HP each on Normal. Destroy the larger rock to open the Hub pad. Check each vent on its own.
4. Press **F10** to return to the map. When you made the HP edit through the editor or its API, undo restores the prior value within the same session. Save and reopen the copy if you want to verify that the change also survives disk I/O.

For automation, start with the editor already open in a running game. These calls use its default control port. Read `scenario.units` to find the current index of an entry by ID, then pass the index to `set_field`.

```python
from robos_rts_bot_sdk import RTSClient

client = RTSClient("127.0.0.1", 18095)
loaded = client.editor("load", slug="lantern-vault-ravine")
assert loaded["ok"], loaded
index = next(i for i, unit in enumerate(loaded["scenario"]["units"])
             if unit.get("id") == "exp_north_rock")
assert client.editor("set_map", key="difficulty", value="medium")["ok"]
assert client.editor("set_field", layer="units", index=index, key="hp", value=900)["ok"]
assert client.editor("save", path="user://lantern-vault-lab.jsonld")["ok"]
assert client.editor("playtest", paused=True)["ok"]
rock = next(unit for unit in client.get_observation()["units"]
            if unit["id"] == "exp_north_rock")
assert rock["hp"] == 900, rock
```

The local playtest loads the mission director and uses the draft. The shipped co-op lobby still loads its configured scenario path. Use that lobby when you need to verify host and guest both load the patched mission asset. [Editor control handler](../scripts/editor/MapEditor.gd#L852), [Python SDK](../robos_rts_bot_sdk.py), [co-op difficulty keys](../scripts/engine/RTSCoopMission.gd), [lobby scenario loading](../scripts/RTSCoopSession.gd#L251)

## 8. Verify the map at three levels

| Check | What it proves |
| --- | --- |
| **Document round trip** | Save and reload a map, keep unknown scenario and terrain properties, undo a stroke, and reject an invalid start. Use the map document test for model checks and the authoring feature for editor input through the public API. |
| **Geometry and clearances** | Check the temple elevation, usable building plots by both Hubs, no-build plaza, a void at the northeast gap, and walkable branches to all three Monoliths. Use a real unit radius or structure footprint. |
| **Mission changes the map** | Confirm that the three ground approaches start closed. Let the appropriate wave breach each gate and ask pathfinding for a route again. Confirm the northeast ground gap stays closed, and that clearing a vent rock unlocks just its own Aether Tap site. |

Run these from [`games/robos-rts`](..) after importing the project. The last command uses [`run_cucumber_tests.py`](../run_cucumber_tests.py) to run the map authoring feature.

```sh
godot --headless --path . --script res://tests/test_map_editor_document.gd
godot --headless --path . --script res://tests/test_frontier_navigation.gd
godot --headless --path . --script res://tests/test_coop_mission.gd
python -X utf8 run_cucumber_tests.py --backend -i "04_map_authoring[.]feature$"
```

The mission test jumps the clock to just before selected waves, advances simulation ticks, and observes real rock hits and destruction. That isolates the map’s gates without replaying an entire match each time. The rendered lab for this chapter also saved and reloaded the co-op copy, checked its preserved lane and terrain data, entered it with F5, and restored the 1,200 HP rock with F10 and Undo. For a visual test, keep the same camera before and after an edit and record the route or placement result alongside the screenshots. [Map document tests](../tests/test_map_editor_document.gd), [terrain route tests](../tests/test_frontier_navigation.gd), [co-op tests](../tests/test_coop_mission.gd), [authoring feature](../tests/e2e/features/engine/04_map_authoring.feature), [end-to-end testing chapter](18-e2e-testing-with-rifleman-surge.md)
