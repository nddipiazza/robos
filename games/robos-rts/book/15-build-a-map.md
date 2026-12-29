# Chapter 15 — Build a battlefield in the Map Editor

The Lantern Vault has two bases on a shared plateau, a temple between them and a broad ramp up from the southwest. The ramp is sealed by two destructible rock piles. Watching the first raiders break through shows why a map is more than background art. The shape of the ground and the obstacles on it decide where both armies can fight.

![Tactical map of the Lantern Vault with the temple and the approaches marked.](images/lantern-vault-tactical-overview.webp)

Trace one route from the southwest entrance to the temple. Then compare that continuous ramp with the northeast broken bridge.

## What you’ll build

- Inspect the shared plateau and create a lab copy of the map.
- Make an expansion easier to claim and verify that the change survives a save and reload.
- Follow the southwest gate from a height grid and two placed rocks through the first breach.

## Lay out the places where decisions happen

Start from the job each region has. Give the commanders space to train units and access their starting resources. Make each ground entrance wide enough for its intended army. Put expansions far enough away to compete with defensive spending. Here the center is high ground, with long lanes leading to the plateau. The southwest ramp feeds the first assaults. The northwest and southeast give later waves alternatives. The northeast broken bridge has a ground gap, so its air approach changes which defenses matter. The map’s [detailed design walkthrough](13-map-maker-and-the-lantern-vault.md) explains the bases, natural expansions, Monoliths, terrain authoring and tactical preview.

![Rendered plateau with the west base and its starting resource arc. The Lantern Temple sits on the central plaza.](images/lantern-vault-temple-plateau.webp)

The deposits leave room for workers to travel and for buildings to go up without blocking the exit. The central plaza is walkable and reserved from building placement.

## Open, inspect and save a variant

Launch the editor from [`games/robos-rts`](..) and open the shipped map.

```sh
godot --path . res://scenes/MapEditor.tscn -- --map=lantern-vault-ravine
```

The command opens [`scenes/MapEditor.tscn`](../scenes/MapEditor.tscn).

![Map Editor showing the west Colony Hub selected in the canvas and its properties in the inspector.](images/lantern-vault-map-editor.webp)

1. Press **F** to fit and choose **Select / Move**. Click the west Hub and read its owner and coordinates in the inspector. Inspect a crystal deposit and a rock the same way. A terrain shape describes an area of the map. A deposit or unit placement has a position and its own properties.
2. Use **Save As** for `lantern-vault-lab.jsonld`. Keep the scenario’s reference to the shared terrain. Set top-level `difficulty` to `"medium"` in the copy for the co-op **Normal** difficulty used by a direct playtest. Reopen the copy if you edited the JSON-LD by hand.
3. Find the north expansion rock `exp_north_rock`. Change its `hp` from 1200 to 900 without moving it. Save and reload. Press **F5** and check the rock in the 3D view. Clearing this obstacle opens the base pad. The nearby vents have their own rocks and can remain blocked.
4. Press **F10** to go back to authoring. If you used the inspector, undo the change and check the restored value in a new playtest. A saved scenario copy and the integrated playtest let you check game rules without rebuilding the shipping lobby.

On a fresh brush-authored map, try the Terrain Brush and Ramp tools to see their rectangular or cell-based geometry directly in the canvas. Lantern Vault’s detailed terrain is external. Its cliffs and sampled slopes are easiest to inspect in the tactical preview and the 3D playtest.

## Draw a small ridge and walk it

Start a blank map with width 64 and height 56. Work in this smaller diagram before editing the Lantern Vault relief. Put high ground on the left with **E**, then add a **R** ramp to its southeast corner. The ramp should overlap the plateau lip enough that a soldier’s full radius can cross the seam. Place one Pioneer on the plateau and leave open ground below. Use **F5** and send the Pioneer east. Watch it take the ramp instead of walking straight over the cliff. Then choose a point directly across the cliff; a successful detour should lead back to the same route down.

Go back with **F10**. Shorten the ramp so it no longer meets the edge, playtest again, and watch where the worker stops. A top-down line can look connected when only the centers fit. The actual walking query includes clearance for the edge of the unit. Restore the ramp and walk it in both directions. Once a single unit gets through, try a pair. If both have routes but wait for each other, the next function to inspect is local steering rather than the terrain editor.

Save your map, close it and reopen it. Check the same two heights, the ramp and the Pioneer’s position. The [capstone’s plateau and ramp](23-capstone.md#build-the-map-yourself) use the same exercise with exact coordinates and a complete playable map.


## What the editor saves

The canvas handles the tool gesture. For a terrain stroke it tells [RTSMapDocument.gd](../scripts/editor/RTSMapDocument.gd) to paint the affected cells and groups the change for undo. The editor uses `validate()` before playtesting. For a save, the document uses `to_scenario()`, writes a temporary file and replaces the target after the write completes. Keep fields the editor doesn’t own when hand-editing a co-op map. Wave entries, rock IDs and other mission data need to survive the round trip. Pressing F5 passes the draft into the game’s scenario loader.

In the [shipped scenario](../scenarios/lantern-vault-ravine.jsonld), `map.terrain_grid` names the external height and pathing data. The grid has one height sample at each cell corner and one pathing value per cell. [RTSTerrainGrid.gd](../scripts/engine/RTSTerrainGrid.gd) decodes the rows. Mesh height follows the vertex samples. Walkability and buildability follow the cell flags. Those settings can differ, as on the no-build plaza. Use a real unit or building footprint to check the cells along an edge.

## Watch the southwest ramp open

The ramp and gate have separate jobs. The slope gives walkers a continuous climb between the lower ground and plateau. Two separately targetable rock piles block the playable width at the base. Destroying a rock removes its footprint. The terrain under it stays the same.

![Five fixed-camera gameplay frames from the ramp test. The rocks are intact at first, then the front Sunblade reaches the plateau.](images/lantern-vault-sw-ramp-gameplay.webp)

![Time series comparing both rocks' HP with the Sunblade’s progress up the ramp.](images/lantern-vault-sw-ramp-timeseries.webp)

Track the yellow-ringed Sunblade rather than the whole group. The first destroyed rock makes enough room for a path before the second rock falls. A notification that the entire gate is clear can therefore arrive after the first unit starts up the slope.

1. `RTSCoopMission._spawn_lane_unit()` spawns each entry from the southwest lane and `_order_raider_advance()` gives it an attack-move toward the temple.
2. `SimEngine._step_unit_order()` handles the attack-move. The raider encounters the rock as a hostile target. Its normal attack resolves through `_execute_weapon_hit()`.
3. When the damage removes a rock, the engine refreshes the affected navigation. The advancing raider can find and follow a new route through the opening. The mission's `after_tick()` watches for the last rock of the approach to disappear and then announces it.
4. The rendered test records HP, route availability, and positions as the lead unit crosses into the plateau. Use the [ramp walkthrough](13-inside-the-southwest-ramp.md) for the exact function chain, capture command and map coordinates.

## When it goes wrong

A ramp can look open and still be impassable. Check the underlying pathing flags, then test the two sides of the mouth with the actual footprints. If the gate’s visible units disappear and the route stays closed, inspect the refreshed obstacles and sample the slope. If F5 fails while the lobby works, compare the top-level difficulty and commander settings passed to each loader.

Import the project, then run the editor model and terrain checks from the game directory.

```sh
godot --headless --path . --script res://tests/test_map_editor_document.gd
godot --headless --path . --script res://tests/test_frontier_navigation.gd
```

Read the [map document tests](../tests/test_map_editor_document.gd) and [navigation tests](../tests/test_frontier_navigation.gd) to see the expected results.

## Try it yourself

Make a small scratch scenario with high ground and two routes to it. Close the shorter route with a placed destructible blocker. Send a Pioneer toward the destination before and after the blocker falls. Save one screenshot per state at the same zoom and write down which route is actually taken. Try the same test with a larger unit if you want to exercise clearance.

## Recap

You edited an object placement, round-tripped a scenario and watched destructible units change access to static terrain. The map provides approaches and spawn points. In the co-op chapter, the mission director will decide when and how to use those approaches.
