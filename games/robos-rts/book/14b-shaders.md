# Chapter 14B — Read and edit Starfall’s shaders

Send a Pioneer back to the Colony Hub. The road around the Pioneer stays bright, the crystal patch it scouted fades into shadow, and the far side of the map stays dark. Each of those regions comes from a different value in the same sight grid. In this lab you’ll follow that grid into the renderer and change the color of the fog while preserving the match’s visibility rules.

[![Paused Fog Ridge match. The blue Colony Hub and Pioneer stand on bright ground on the left. Toward the right, the ramp and eastern crystal patch fade into shadow, and the far right is nearly black.](images/fog-ridge-stock.webp)](images/fog-ridge-stock.webp)

*Fog Ridge after the Pioneer returns. Compare the bright ground around the Hub, the dim right-hand crystal patch, and the solid dark area beyond it.*

## Know what you’re editing

A **mesh** supplies the shape. A **material** tells Godot how to draw its surface. A **texture** supplies values the material can sample, such as paint colors or the opacity of fog. A **shader** is a GPU program that computes part of the drawing. A `ShaderMaterial` holds the shader and the values GDScript assigns to its **uniforms**, the named inputs shared across a draw. For example, `sight_mask` holds a texture and `grid_extent` holds the size of the area it covers.

In a `spatial` shader, `vertex()` runs for the mesh’s vertices and can move them. `fragment()` runs for the pieces of the surface being drawn to the screen and can set outputs such as `ALBEDO` for base color, `EMISSION` for light added to the surface’s color, or `ALPHA` for opacity. A `StandardMaterial3D`, like the materials used for many of Starfall’s models, gives you built-in controls for color, roughness and emission. Reach for a custom shader when the material needs a calculation such as sampling a match-specific grid or animating a texture across a surface. [Godot’s shading language](https://docs.godotengine.org/en/4.8/tutorials/shaders/shader_reference/shading_language.html), [ShaderMaterial](https://docs.godotengine.org/en/4.8/classes/class_shadermaterial.html)

## Where Starfall uses shaders

| What you see | Where to read it | What drives it |
| --- | --- | --- |
| Fog over unexplored ground and ground you’ve left | [`rts_fog.gdshader`](../scripts/rts_fog.gdshader) and [`_sync_fog()`](../scripts/RTSWorld3D.gd#L177) | A per-player sight texture and the scene’s depth buffer |
| The purple living-ground layer | [`rts_living_ground.gdshader`](../scripts/rts_living_ground.gdshader) and [`_sync_living_ground()`](../scripts/RTSWorld3D.gd#L220) | The world builds geometry from the visible cells at terrain height. The shader samples a coverage mask and a repeating surface pattern. |
| The swirling surface and green halo of an aether vent | [`neon_gas_pool_mat()` and `neon_gas_bloom_mat()`](../scripts/RTSModels.gd#L43) | Shader strings in GDScript use the surface’s UV coordinates, `TIME`, and palette uniforms. The halo adds its color over the surface behind it. |
| Campaign sandstone, bridge paving and animated lava | [Badlands shader](../scripts/rts_campaign_badlands.gdshader), [bridge shader](../scripts/rts_campaign_bridge.gdshader), [lava shader](../scripts/rts_campaign_lava.gdshader) | Terrain materials sample repeating surface textures or compute their own pattern. The lava’s `TIME` animates the surface. Mission rules control when the lava is active. |
| The animated planet on the campaign mission console | [`rts_planet.gdshader`](../scripts/campaign/rts_planet.gdshader) and [mission console](../scripts/campaign/RTSMissionConsole.gd#L510) | One shader accepts seed, palette, atmosphere and cloud settings from the selected planet. |

When you’re trying to find an effect, start at the mesh’s assigned material. The aether vent’s pulse lives in shader code, while [the rifle’s muzzle flash](14-make-combat-look-and-sound-right.md) begins with a combat event and a short-lived effect in the world renderer. For a pulse or swirl, shader `TIME` is a convenient visual clock. Weapon timing, lava damage and the spread of living ground belong to the simulation’s tick clock.

## Trace the Pioneer’s sight into the fog shader

The game uses `Vector2(x, y)` for a point on the simulation map. In the 3D view, that point is `Vector3(x, elevation, y)`. That’s why the shader samples `world.xz` across the map. Here is the order for the Pioneer’s return to the Hub.

| Order | Function | What to look for |
| ---: | --- | --- |
| 1 | [`SimEngine._step_single_tick()`](../scripts/engine/SimEngine.gd#L2784) | The accepted Move order changes the Pioneer’s map position. Every eight simulation ticks, the engine refreshes vision when it’s enabled. |
| 2 | [`SimEngine._refresh_vision()` → `_update_vision_cells()`](../scripts/engine/SimEngine.gd#L1236) → [`RTSVision.update()`](../scripts/engine/RTSVision.gd#L129) | Sight sources cover cells four world units wide. A cell that loses coverage after being visible becomes explored. The guard’s cell makes this transition when the Pioneer returns. |
| 3 | [`RTSMain._process()`](../scripts/RTSMain.gd#L616) → [`RTSWorld3D.sync_3d_entities()`](../scripts/RTSWorld3D.gd#L1391) → [`_sync_fog()`](../scripts/RTSWorld3D.gd#L177) | The renderer reads `cells_for(local_player)`. It packs state into the alpha channel of an RGBA image, creates an `ImageTexture` on first use, and updates that texture when the cell bytes change. |
| 4 | [`rts_fog.gdshader` → `vertex()` and `fragment()`](../scripts/rts_fog.gdshader#L8) | The quad covers the viewport. The fragment reads the existing scene depth, reconstructs a world point, and reads the sight mask at that point. |

In `_sync_fog()`, unexplored, explored and visible become alpha bytes `255`, `152` and `0`. At a cell’s center, those sample as full opacity, about 60% opacity and full transparency. Linear filtering blends neighboring samples at the edges, softening the boundary you see over the ramp. Unit visibility still uses the discrete cells. Both the 3D unit view and the player-scoped observation check `SimEngine.can_see_unit()`. A previously seen structure can have a separate remembered model, while the Rifleman in this lab disappears from the player’s view when it falls out of sight. [Unit visibility check](../scripts/engine/SimEngine.gd#L1301), [world unit filter](../scripts/RTSWorld3D.gd#L1500), [building memory](../scripts/RTSWorld3D.gd#L1818), [player observation](../scripts/engine/SimEngine.gd#L12687)

Read the last few lines of the fog shader alongside that trace.

```glsl
vec3 ndc = vec3(SCREEN_UV, depth) * 2.0 - 1.0;
vec4 view = INV_PROJECTION_MATRIX * vec4(ndc, 1.0);
vec3 world = (INV_VIEW_MATRIX * vec4(view.xyz / view.w, 1.0)).xyz;
ALBEDO = vec3(0.016, 0.031, 0.051);
ALPHA = depth > 0.0 ? texture(sight_mask, world.xz / grid_extent).a : 0.0;
```

The depth value tells the shader how far into the scene the opaque surface is for that screen pixel. The inverse projection recovers a position relative to the camera, the divide by `view.w` converts it to a Cartesian point, and the inverse view matrix places that point in the world. Dividing its ground coordinates by `grid_extent` locates the matching part of the sight texture. Fog therefore follows the terrain underneath it as the camera pans or zooms. Starfall uses the Compatibility renderer, whose normalized depth coordinates span `-1` to `1`. If you port this pass to Forward+ or Mobile, revisit the depth conversion with Godot’s renderer-specific example. [Depth reconstruction in Godot](https://docs.godotengine.org/en/4.8/tutorials/shaders/advanced_postprocessing.html)

## Run a controlled comparison

Start from `games/robos-rts`. Set up the `godot` terminal command using [Before you start](00-before-you-start.md#make-godot-available-in-your-terminal) and import the project if this is your first run. Close any other Starfall playtest before running this fixture.

```sh
godot --headless --editor --import --path .
godot --headless --path . --script res://book/labs/chapter-14b/check_fog_ridge.gd
godot --path . --script res://book/labs/chapter-14b/check_fog_ridge.gd -- --capture=fog-stock.png
```

The rendered run opens a window briefly and writes `fog-stock.png` to your working directory. The lab loads a tiny paused map, issues a real Move order, steps ten simulated seconds and renders Starfall’s match scene at a fixed camera position. Open the image and find the pair of crystals below the ramp. One is in bright ground, and the other is in the explored band. The far right is unexplored. [Scenario data](labs/chapter-14b/fog-ridge.jsonld), [capture and assertions](labs/chapter-14b/check_fog_ridge.gd)

In `scripts/rts_fog.gdshader`, add this line just after `uniform vec2 grid_extent;`.

```glsl
uniform vec3 fog_tint = vec3(0.12, 0.073, 0.22);
```

Replace the existing `ALBEDO` assignment inside `fragment()` with `ALBEDO = fog_tint;`. Save the file and run the same capture again.

```sh
godot --path . --script res://book/labs/chapter-14b/check_fog_ridge.gd -- --capture=fog-violet.png
```

[![Same paused Fog Ridge match and camera. The explored band around the crystal patch has a violet tint, and the far right is solid violet. The bright Colony Hub and Pioneer look the same as in the stock capture.](images/fog-ridge-violet.webp)](images/fog-ridge-violet.webp)

*The edited pass at the same camera position and tick. Check the purple tint on the ramp’s right side and the unchanged blue Hub on the left. The minimap still shows the same visibility boundary.*

The uniform gives GDScript a runtime control if you want to set it per match. For example, after assigning the shader in `_setup_fog()`, you could call `_fog_material.set_shader_parameter("fog_tint", Vector3(0.12, 0.073, 0.22))`. Match the uniform name and type exactly. Each world creates its own fog material; code that changes a *shared* material changes it for every mesh using the same resource. [Fog material setup](../scripts/RTSWorld3D.gd#L163), [setting shader parameters](https://docs.godotengine.org/en/4.8/classes/class_shadermaterial.html#class-shadermaterial-method-set-shader-parameter)

## Check the picture and the rule

Both runs should report `Fog Ridge lab: passed`. The headless run checks that player one observes the guard at first and loses sight after the Pioneer moves. A full observation still contains the live guard. The rendered run also reads the uploaded texture to verify one alpha byte for each visibility state. Open both images to check the last stage, where the GPU draws that data. A passing headless test can confirm the scouting rule even when a shader fails to compile or the frame samples the wrong coordinates.

If the fog color fails to change, check Godot’s output for a shader compilation error and confirm that `_setup_fog()` loads the file you edited. If the fog edge slides across the ground with the camera, follow `world.xz / grid_extent` and check the renderer. If a unit appears in the wrong part of the view, check `can_see_unit()` and the uploaded cell at that unit’s position before changing the color or filter.

When profiling an effect, check the CPU update and the GPU draw separately. Fog’s revision and cell checks avoid rewriting the texture every frame. The fullscreen quad still shades the whole viewport. Compare the same camera at two window sizes to see whether pixel cost grows, and watch areas with overlapping translucent effects such as an aether vent’s stacked glows. Keep the same test map and settings so you can attribute the difference to the effect you’re measuring.

Restore the original shader before continuing with [Chapter 15](15-build-a-map.md), where you’ll build a battlefield in the Map Editor.
