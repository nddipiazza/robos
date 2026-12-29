# Chapter 14B — Read and edit Starfall’s shaders

A Pioneer returns to the Colony Hub. The ramp it just scouted darkens. You can still make out the rock and the path, but the Rifleman that was standing there disappears from view. Two jobs are happening at once. The game keeps track of what the Pioneer can see. The picture on your screen shows that information by dimming part of the landscape.

A **shader** is a small program Godot uses while drawing. In this case it tells Godot how much dark color to put over different parts of the terrain. In an aether vent, another shader makes the green pool swirl while the rock rim stays in place. You’ll try the same idea on a rectangle before tracing it through a match.

## What a shader does

Think of an image as a grid of tiny colored squares called **pixels**. If you draw a solid green rectangle, every square in it gets the same color. For a striped rectangle you could give Godot a rule. Color the middle green and the rest dark blue. To soften the stripe, blend the two colors along its edges.

The rectangle is the same size throughout. The rule changes the color of the picture within it. Godot sends that work to the **GPU**, the part of the computer that specializes in drawing. It can run the same rule at many places in the image at once. The position changes from place to place, so the same rule can produce a different color at every spot.

Here’s the connection to the Pioneer. GDScript works out which parts of the map are visible and sends those results to the drawing code. The fog shader uses the result for the ground it’s drawing to pick how dark that spot should be. Later you’ll change the fog’s color and check that the same ground is still visible.

## Write a first shader with a stripe you can see

### Open the project that contains the lab

Use the **Starfall Command** project from the [book’s source checkout](00-before-you-start.md#getting-the-code). In the Godot 4.8 **Project Manager**, choose **Import** and select [`games/robos-rts/project.godot`](../project.godot) inside that checkout. If you followed the book’s setup, the full path is [`~/godot-projects/robos/games/robos-rts/project.godot`](../project.godot). Choose **Import & Edit** and let Godot finish importing. If you already imported that project, open its entry in the Project Manager.

In the editor’s **FileSystem** dock, `res://` is the folder containing the [`project.godot`](../project.godot) you opened. Expand **book → labs → chapter-14b**, then double-click [`first-band.tscn`](labs/chapter-14b/first-band.tscn). Its full Godot path is [`res://book/labs/chapter-14b/first-band.tscn`](labs/chapter-14b/first-band.tscn). The chapter folder belongs to the Starfall project. Each Outpost checkpoint has a separate `project.godot`, so opening one of those gives you a different `res://` root.

[![Godot 4.8 with book, labs, and chapter-14b expanded in the FileSystem dock on the left. The first-band scene is selected beneath first-band.gdshader. Shader Parameters, including Band Center and Half Width, are open in the Inspector on the right.](images/shader-lab-filesystem.webp)](images/shader-lab-filesystem.webp)

*The shader lab in the Starfall editor. Follow the expanded folder tree on the left. The Inspector on the right shows the settings you’ll change after opening the scene.*

### Run the scene and move the stripe

With [`first-band.tscn`](labs/chapter-14b/first-band.tscn) open, press **F6** or choose **Run Current Scene**. You should see a bright teal stripe on a dark background. The scene has one `ColorRect`, a Godot node that fills a rectangular area. The rectangle’s **material** holds the shader and the settings it uses, including the stripe’s position and width.

Before reading any code, try moving the stripe. Think in fractions of the rectangle’s width. The left edge is `0.0`, the center is `0.5`, and the right edge is `1.0`.

1. Stop the scene. In the Scene dock, select **ShaderBand**. In the Inspector, expand **Material**, click its **ShaderMaterial**, and open **Shader Parameters**.
2. Set **Band Center** to `0.25` and **Half Width** to `0.05`. Before you rerun, predict where the stripe will land. Does the outline of the rectangle need to move?
3. Press **F6**. The stripe should be thinner and sit a quarter of the way across the same rectangle. Return the two settings to `0.50` and `0.10` to match the capture.

<figure class="annotated-shot">
<div class="shot-frame"><img loading="lazy" src="images/shader-first-band.webp" alt="The Godot demo window shows a teal stripe with a solid center and soft edges against a dark rectangle."><span class="shot-marker" aria-hidden="true" style="--x:50%;--y:51%;--w:12%;--h:26%"><b>1</b></span><span class="shot-marker" aria-hidden="true" style="--x:62%;--y:39%;--w:5%;--h:23%"><b>2</b></span><span class="shot-marker" aria-hidden="true" style="--x:77%;--y:67%;--w:12%;--h:24%"><b>3</b></span></div>
<figcaption><p>The rectangle running in Godot with the original settings.</p><ol><li>The stripe starts in the middle of the rectangle.</li><li>The teal color fades into the dark background along this edge.</li><li>Farther from the stripe, the same rectangle is dark blue.</li></ol></figcaption>
</figure>

### Start with one color

Open [first-band.gdshader](labs/chapter-14b/first-band.gdshader) from the FileSystem dock. Save a copy of its original contents before experimenting. Replace the shader temporarily with this version and run the scene again.

```glsl
shader_type canvas_item;
render_mode unshaded;

void fragment() {
	COLOR = vec4(0.30, 0.91, 0.76, 1.0);
}
```

The first line tells Godot that the shader draws something 2D. The second keeps the scene’s lighting out of the exercise. As Godot draws the rectangle, it runs `fragment()` for each covered spot. The function writes `COLOR`, so the whole rectangle becomes teal. The four numbers are red, green, blue and opacity, all on a zero-to-one scale in this example. Opacity of `1.0` means the color fully covers what is behind it. You can change the numbers and rerun to see the effect.

### Use the position to vary the color

Replace just the `COLOR` line with `COLOR = vec4(UV.x, 0.0, 0.0, 1.0);`. Godot calls the position within the rectangle **UV coordinates**. Here `UV.x` is the same fraction across the rectangle you used to move the stripe. At the left edge the red value is near zero. Halfway across it’s near `0.5`. At the right edge it’s near one. Run the scene and look for a gradual change from black to red.

Now restore the original shader. It uses that position to measure the distance from the stripe’s center. Near the center it paints teal. Farther away it paints dark blue. In the narrow area in between, it mixes the two colors. The settings you changed in the Inspector are called **uniforms**. Every spot gets the same setting for where the stripe belongs, and every spot gets its own position.

```glsl
uniform vec4 ground_color : source_color = vec4(0.04, 0.12, 0.18, 1.0);
uniform vec4 band_color : source_color = vec4(0.30, 0.91, 0.76, 1.0);
uniform float band_center : hint_range(0.0, 1.0) = 0.5;
uniform float half_width : hint_range(0.01, 0.25) = 0.10;
uniform float feather : hint_range(0.001, 0.15) = 0.04;

void fragment() {
	float distance_from_band = abs(UV.x - band_center);
	float band = 1.0 - smoothstep(half_width, half_width + feather, distance_from_band);
	COLOR = mix(ground_color, band_color, band);
}
```

`UV` is a `vec2` here. Think of `UV.x` as distance across the rectangle on a scale of zero to one. A `vec4` color stores red, green, blue and alpha. The `source_color` hint identifies color inputs to Godot. The `hint_range` entries give you sliders for the numeric inputs. In this shader a positive `feather` also keeps the two `smoothstep()` boundaries in increasing order.

1. At `UV.x = 0.50`, subtracting `band_center` gives zero. The `band` weight becomes one, so `mix()` returns `band_color`.
2. At `UV.x = 0.62`, the distance is `0.12`. That is halfway through the transition from `0.10` to `0.14`. The output contains both colors.
3. At `UV.x = 0.75`, the weight is zero. `mix()` returns `ground_color`.

Try changing only `feather`. Notice that the solid section stays the same width and the transition becomes wider. Then swap `UV.x` for `UV.y` and watch the stripe turn horizontal. To animate it, temporarily use `float center = band_center + 0.20 * sin(TIME * 2.0);` and subtract `center` in the distance calculation. That is the same idea Starfall uses for a vent pulse: time changes one input to the shading math while the vent stays in place. For a one-shot indicator that follows a game event, pass in explicit progress from GDScript so it can start, end and be reproduced at a known frame. [CanvasItem shader reference](https://docs.godotengine.org/en/4.8/tutorials/shaders/shader_reference/canvas_item_shader.html)

## Carry the rectangle example into 3D

Look at the patch of ground just below the vent’s rocky rim in the left screenshot. It has a soft green tint. The game draws that tint on a flat square placed just above the terrain. The right screenshot traces the four corners of that very square so you can see its shape. It looks like a trapezoid from the tilted match camera.

<figure class="annotated-shot">
<div class="shot-pair">
<div><p class="shot-label">Stock ground halo</p><div class="shot-frame"><img loading="lazy" src="images/shader-vent-closeup.webp" alt="A running Starfall match shows a close-up of a normal aether vent, with a faint green glow on the ground below its rocky rim."><span class="shot-marker" aria-hidden="true" style="--x:50%;--y:58%;--w:13%;--h:9%"><b>1</b></span></div></div>
<div><p class="shot-label">Mesh outlined, halo strength set to zero</p><div class="shot-frame"><img loading="lazy" src="images/shader-vent-closeup-footprint.webp" alt="The same camera and vent. A yellow line outlines the flat halo mesh. The ground below the rim is darker, while the vent’s plume and the mottled terrain remain visible."><span class="shot-marker" aria-hidden="true" style="--x:65.7%;--y:18.2%;--w:6%;--h:8%"><b>2</b></span><span class="shot-marker" aria-hidden="true" style="--x:50%;--y:58%;--w:13%;--h:9%"><b>3</b></span><span class="shot-marker" aria-hidden="true" style="--x:74.5%;--y:38%;--w:11%;--h:10%"><b>4</b></span></div></div>
</div>
<figcaption><p>The same vent at the same camera position in Starfall’s running Material Yard. The match is paused for the captures. <a href="images/shader-vent-closeup.webp">Full-size stock view</a> · <a href="images/shader-vent-closeup-footprint.webp">Full-size outlined view</a></p><ol><li>Look just below the rocky rim for the halo’s extra green.</li><li>The yellow guide follows the edges of the mesh that carries the halo.</li><li>Check the same patch with the material’s glow strength at zero. The ground darkens while the plume remains.</li><li>The mottled ground texture stays visible in both views.</li></ol></figcaption>
</figure>

Return to the stripe exercise. There, the distance from the middle of the window decided how strongly teal showed. Here, the distance from the square’s center decides how strongly green is added to the ground. The shader fades the tint before the edges, so the normal game view shows a soft puddle of color.

- **Node.** The mesh node is named `GroundBloom`. It places the square under the vent and rotates it flat. The outline at **2** shows where that node put its mesh. [Vent model builder](../scripts/RTSModels.gd#L3030)
- **Mesh.** The four corners in **2** belong to a 9.2-by-9.2 world-unit `QuadMesh`. Godot draws the halo where that surface covers the screen. [Quad helper](../scripts/RTSModels.gd#L331)
- **Material.** The `ShaderMaterial` on the mesh holds the shader, its colors, and the `strength` and `exp_k` settings. The second capture changes `strength` from `0.68` to `0.0`, so compare **1** and **3** to see what that setting controls. [Material factory](../scripts/RTSModels.gd#L78)
- **Shader.** The shader computes the fade from the center and adds green over the terrain at **1**. The rocky vent, rising plume, and ground light have their own geometry or lighting, so they’re still visible in the right frame. [Halo fragment shader](../scripts/RTSModels.gd#L84)
- **Texture.** The patch at **4** shows the terrain’s mottled pattern. The ground material reads a generated noise texture for that pattern. The halo shader calculates its green tint from position and time. [Ground texture setup](../scripts/RTSWorld3D.gd#L336)

To reproduce the pair, run this from [`games/robos-rts`](..). The lab saves `vent-closeup.png` and `vent-closeup-footprint.png`. It projects the corners of the actual mesh to place the yellow outline in the second frame. [Capture code](labs/chapter-14b/capture_material_yard.gd)

```sh
godot --path . --script res://book/labs/chapter-14b/capture_material_yard.gd -- --closeup --capture=vent-closeup.png
```

Each corner is a **vertex**. A `vertex()` function can move corners before Godot works out which screen locations the triangles cover. A **fragment** is one contribution to the final color at a screen location. You already wrote the `fragment()` function for a rectangle. On the vent it can set `ALBEDO` for the surface’s base color, and `ALPHA` for how much of the ground behind the halo shows through. `EMISSION` can add light to a material’s own appearance. A separate light node illuminates nearby objects.

Godot fills in values between the corners, so `UV` increases smoothly between the left and right edges. A shader author can pass their own value from `vertex()` to `fragment()` through a **varying**. Starfall’s living-ground shader does that with the point’s position on the battlefield. `UV` and `TIME` are **built-ins**, which means Godot supplies them. For a lit shader, there’s also a `light()` function you can use to calculate an individual light’s contribution.

You’ll use these terms to read the existing effects below. The lab uses Starfall’s Godot 4.8 project with the Compatibility renderer. [Introduction to shaders](https://docs.godotengine.org/en/4.8/tutorials/shaders/introduction_to_shaders.html), [Godot shading language](https://docs.godotengine.org/en/4.8/tutorials/shaders/shader_reference/shading_language.html)

## Choose the shader type by what you’re drawing

The first statement selects a shader type. That choice controls which inputs, outputs and render modes Godot provides. Starfall’s authored effects use `spatial` for the 3D world and `canvas_item` for the drawn campaign planet.

| Godot 4.8 type | What it works on | Where it fits in this project |
| --- | --- | --- |
| `spatial` | 3D meshes. Typical outputs include `ALBEDO`, `ROUGHNESS`, `EMISSION` and `ALPHA`. | Vent, Borer crater, terrain, living ground and the viewport-sized fog quad |
| `canvas_item` | 2D items such as sprites and controls. The fragment writes `COLOR`. | Campaign planet and your first stripe |
| `particles` | GPU particle state. `start()` initializes particles and `process()` updates them. | No custom particle-process shader in the game. The vent plumes and weapon streaks discussed here are animated meshes. |
| `sky` | The environment’s sky sampling and radiance | The planet animation is a 2D drawing in the campaign UI. |
| `fog` | Volumetric fog density and appearance in a `FogVolume` | Starfall’s fog of war is a `spatial` post-process driven by player sight. |
| `texture_blit` | Custom writes to a `DrawableTexture2D` via a `blit()` function | The sight mask is produced by GDScript and uploaded with `ImageTexture`. |

Godot also offers compute shaders through `RenderingDevice` on Forward+ and Mobile. They run general GPU workloads outside this draw-shader pipeline. Starfall’s Compatibility renderer and 64 Hz simulation do all the gameplay work described in this chapter without a compute shader. [Godot shader types](https://docs.godotengine.org/en/4.8/tutorials/shaders/introduction_to_shaders.html#shader-types), [compute shaders](https://docs.godotengine.org/en/4.8/tutorials/shaders/compute_shaders.html)

Start a new effect by choosing what must change. If you only need a model’s baked texture, tint or roughness, select a `StandardMaterial3D`. If the surface needs to sample a match-specific mask, generate a pattern or animate its own appearance, write a custom shader. If you need a unit’s arm to swing or a missile to move along a path, edit the animation or the transforms that move the object. An effect can use all three approaches.

## Where Starfall uses shaders

| What you see | Where to read it | What drives it |
| --- | --- | --- |
| Fog over unexplored ground and ground you’ve left | [`rts_fog.gdshader`](../scripts/rts_fog.gdshader) and [`_sync_fog()`](../scripts/RTSWorld3D.gd#L177) | A per-player sight texture and the scene’s depth buffer |
| The purple living-ground layer | [`rts_living_ground.gdshader`](../scripts/rts_living_ground.gdshader) and [`_sync_living_ground()`](../scripts/RTSWorld3D.gd#L220) | The world builds geometry from the visible cells at terrain height. The shader samples a coverage mask and a repeating surface pattern. |
| Aether pool, halo, aura and rising gas | [Pool](../scripts/RTSModels.gd#L43), [bloom](../scripts/RTSModels.gd#L78), [sphere glow](../scripts/RTSModels.gd#L116) | Three spatial programs driven by UVs, viewing angle, time and a regular or rich palette. The sphere glow is reused for the aura and plumes. |
| Aether Tap optics and carried gas | [Extractor core](../scripts/RTSModels.gd#L151), [world cargo](../scripts/RTSWorld3D.gd#L2227) | View-facing color plus a time-driven band along the surface’s vertical UV. |
| Orange magma beneath a Vault Borer | [Fissure pool and bloom](../scripts/RTSModels.gd#L175), [Borer model](../scripts/RTSModels.gd#L1543) | Two spatial programs color the pool and the ground halo of the anchored crater. |
| Campaign sandstone, bridge paving and animated lava | [Badlands shader](../scripts/rts_campaign_badlands.gdshader), [bridge shader](../scripts/rts_campaign_bridge.gdshader), [lava shader](../scripts/rts_campaign_lava.gdshader) | Terrain materials sample repeating surface textures or compute their own pattern. The lava’s `TIME` animates the surface. Mission rules control when the lava is active. |
| The animated planet on the campaign mission console | [`rts_planet.gdshader`](../scripts/campaign/rts_planet.gdshader) and [mission console](../scripts/campaign/RTSMissionConsole.gd#L510) | One shader accepts seed, palette, atmosphere and cloud settings from the selected planet. |

These are the shader programs found in the project’s game files. The `.gdshader` files are loaded as resources. The aether and Borer programs are short Godot shader strings in [`RTSModels.gd`](../scripts/RTSModels.gd#L43) attached to materials created by the model builder. Search for `shader_type` to find either kind, then search for the file name or the material factory to see what actually uses it.

## Take apart the aether vent

It’s tempting to read the green area as one glowing texture. The open vent is built from a rocky mesh, a patterned pool, several transparent shapes, and an actual light. The **Material Yard** puts a normal vent, a rich vent and a capped vent on one patch of ground under identical lighting.

<figure class="annotated-shot">
<div class="shot-frame"><img loading="lazy" src="images/shader-material-yard.webp" alt="Game screenshot of three aether deposits. A green normal vent sits on the left, a brighter yellow-green rich vent is in the middle, and a cyan Aether Tap with green optics covers the right vent."><span class="shot-marker" aria-hidden="true" style="--x:26.8%;--y:43%;--w:7%;--h:12%"><b>1</b></span><span class="shot-marker" aria-hidden="true" style="--x:43%;--y:62%;--w:8%;--h:11%"><b>2</b></span><span class="shot-marker" aria-hidden="true" style="--x:24.2%;--y:35.2%;--w:7.5%;--h:11.5%"><b>3</b></span><span class="shot-marker" aria-hidden="true" style="--x:74%;--y:39.9%;--w:7%;--h:14%"><b>4</b></span><span class="shot-marker" aria-hidden="true" style="--x:49.9%;--y:52.5%;--w:7%;--h:19%"><b>5</b></span></div>
<figcaption><p>Starfall’s resource models and their shaders in the same paused gameplay frame. <a href="images/shader-material-yard.webp">Open the clean capture</a>.</p><ol><li>The normal vent’s pool shader draws the shifting green center.</li><li>An additive ground quad contributes a soft halo in this patch outside the rich vent’s rocks.</li><li>Sphere shaders soften the rising gas plume toward its edges.</li><li>The capped vent’s green Tap core uses its own shader. The open jet is hidden.</li><li>The rich vent’s yellow-green palette comes from different material uniforms.</li></ol></figcaption>
</figure>

### Follow the material assembly

1. The scenario loader calls [`SimEngine.spawn_resource()`](../scripts/engine/SimEngine.gd#L2397) with the resource kind, position, stock and `rich` flag. Those fields describe a deposit the game can harvest.
2. [`RTSWorld3D._add_resource_node()`](../scripts/RTSWorld3D.gd#L768) calls `Models.build_resource(resource.resource_type, resource.tag, resource.rich)`. The view places the result on the terrain at the deposit’s elevation.
3. [`RTSModels.build_resource()`](../scripts/RTSModels.gd#L3030) builds the rim and cracks with `StandardMaterial3D` and attaches custom materials to the pool cylinder, ground quad and spheres. The `rich` argument chooses two palettes inside the same material factories. There’s also a green `OmniLight3D` near the opening. That light is what lets a nearby object react to the vent’s light.
4. [`RTSWorld3D.sync_3d_entities()`](../scripts/RTSWorld3D.gd#L1414) checks for an extractor at the vent and hides the `UnboundJet` while the vent is capped or its finite deposit is depleted. For an exposed vent, it moves and scales the plume meshes with phase offsets. The sphere material still calculates each plume’s softness. The Tap’s own model uses the core material for the banded green tube. [Tap model and optic](../scripts/RTSModels.gd#L2484)

### Pool, halo and plume use different inputs

**Pool.** The pool shader subtracts `vec2(0.5)` from `UV` and scales by two. The center is now the origin. `length(d)` measures the radius and `atan(d.y, d.x)` gives an angle around it. The code combines radius, angle and time in waves. `mix()` blends the rim, stronger neon color and hot core by those weights. It’s the stripe exercise with a radial coordinate, a second wave and three color inputs. To change richness visually, compare `rim_col`, `neon_col` and `core_col` for the normal and rich variants. The shader writes `ALBEDO` on an unshaded surface.

**Ground halo.** The quad under the vent uses the squared distance from its center, `dot(d, d)`. An exponential falloff and a soft cutoff make the center stronger than the edges. A sine wave varies the opacity slightly. `strength` scales the contribution. Increasing `exp_k` makes the halo die off faster with distance. With `blend_add`, the halo contributes light-colored pixels over what the camera already drew. It has no light radius or occlusion like the `OmniLight3D`. The name **GroundBloom** describes a piece of the vent model. Godot’s environment glow is a separate post-processing effect.

**Plume and aura.** For a soft sphere, use the angle of its surface to the camera. `NORMAL` is a direction pointing out of the surface, and `VIEW` points toward the camera. The dot product of their normalized vectors is near one when the surface faces the camera and near zero at the silhouette. The shader raises the clamped result to `power` to taper opacity toward the outside. `TIME` pulses that opacity. The camera can move and the sphere still has a soft edge. This is a stack of translucent meshes, so a side view or extreme zoom can reveal their overlap.

**Extractor optic and cargo.** `neon_extractor_core_mat()` also combines `NORMAL` and `VIEW`, but uses `UV.y` and `TIME` to shift a bright band along the mesh. Its output goes to `ALBEDO` on an unshaded surface. The worker cargo view uses the same material on its aether payload. The readout increases when the simulation credits a delivery, which follows the pattern you traced in [the Pioneer harvest walkthrough](09-inside-a-pioneer-harvest.md).

The Borer’s two orange materials use a related split. One colors the churning pool with radial and angular waves. Another adds a pulsing halo beneath the crater. They are drawn on the anchored base model, so the pool can keep animating while the Borer targets a unit or plays a different attack. [Borer pool and halo](../scripts/RTSModels.gd#L175)

### Isolate one layer

Run both captures from [`games/robos-rts`](..).

```sh
godot --path . --script res://book/labs/chapter-14b/capture_material_yard.gd -- --capture=material-yard.png
godot --path . --script res://book/labs/chapter-14b/capture_material_yard.gd -- --hide-halos --capture=material-yard-no-halos.png
```

Compare point **2** in the figure with [the halos hidden](images/shader-material-yard-without-halos.webp). The ground beside the rim darkens. The sphere plumes, the pool and the Tap’s core are still visible. The actual light stays enabled in both runs. The test changes one layer’s node visibility and checks that the tap’s jet is hidden in both cases. Time-based pulses can vary between captures, so compare the broad ground contribution rather than matching the exact brightness of the plume. [Capture fixture](labs/chapter-14b/capture_material_yard.gd), [scenario data](labs/chapter-14b/material-yard.jsonld)

To experiment, change the open vent’s `GroundBloom` call in `build_resource()` from `0.68` to `0.30` for `strength`, then run the first capture again. Keep the camera and deposit data fixed. To change a single vent at runtime, duplicate its cached `ShaderMaterial` before setting the uniform, then assign the copy as that mesh’s override. Otherwise two vents with the same palette and falloff can share the same material and both will change. Material reuse is useful at scale, so keep the shared cache when you want a global art change. [ShaderMaterial parameters](https://docs.godotengine.org/en/4.8/classes/class_shadermaterial.html#class-shadermaterial-method-set-shader-parameter)

## Read the terrain shaders

### Living ground paints coverage onto the terrain

[`RTSWorld3D._sync_living_ground()`](../scripts/RTSWorld3D.gd#L220) asks the simulation which living-ground cells this player can see. It builds triangles at the corners of those cells, just above the local terrain elevation, and writes a texture representing those cells. The shader’s vertex function passes world `x` and `z` to the fragment stage. There, dividing by the grid extent addresses the mask in map coordinates. A second lookup samples the repeating ground pattern. The shader blends the pattern into the edge threshold and writes opacity. This produces a softer, irregular edge along the overlay’s visible geometry.

The two textures have different jobs. Follow `ground_mask` when a cell appears in the wrong place, and `ground_pattern` when the surface’s detail looks wrong. If the overlay sinks into a ramp or hovers above it, inspect the mesh produced by GDScript, including the elevation samples. The fragment shader colors the triangles it receives. [Living-ground shader](../scripts/rts_living_ground.gdshader), [simulation coverage](../scripts/engine/SimEngine.gd#L1286)

### Badlands and bridge use different coordinate systems

**Badlands** samples the same sandstone texture twice, at different scales and rotations, using world-space ground coordinates. Mixing those samples gives fine detail that crosses adjacent meshes. Larger-scale noise mixes rusty and gray regions after the texture lookup. The `shade` uniform lets the campaign choose the overall brightness. If a new terrain tile shows obvious repetitions, inspect the two texture sample scales and the larger noise pattern. If the seam appears exactly where two meshes meet, first verify they are passing positions in the same space. [Badlands shader](../scripts/rts_campaign_badlands.gdshader), [material setup](../scripts/RTSWorld3D.gd#L473)

**Bridge** uses local UVs so the edges, seams and center markings follow the deck’s geometry. `abs(UV.x - 0.5)` measures how far a fragment is from the middle. Periodic operations on `UV.y` repeat features down the length. The paving texture supplies the fine pattern and the shader overlays the road details. A mark rotating or stretching the wrong way is a clue to inspect the UVs fed into the mesh, or swap axes as a temporary diagnostic. [Bridge shader](../scripts/rts_campaign_bridge.gdshader), [bridge material setup](../scripts/RTSWorld3D.gd#L485)

### Campaign lava draws heat on a mission-controlled surface

The lava fragment uses `UV` and `TIME` to combine sine and cosine waves into moving hot ridges. It mixes dark red and orange and adds an emission contribution. The world renderer assigns the shader to a mesh and controls its visibility using the campaign’s `lava_active` state. Changing the visual flow speed is an art change. To change when units must leave the low ground, trace the mission state and hazard handling in the simulation. The Borer crater uses separate materials and is a separate world object. [Lava shader](../scripts/rts_campaign_lava.gdshader), [lava material](../scripts/RTSWorld3D.gd#L864), [world visibility](../scripts/RTSWorld3D.gd#L1391)

## Read the 2D campaign planet

The campaign planet is an example of drawing a convincing 3D shape with a 2D material. The shader first decides how far the fragment is from a chosen center. Outside the circle, it shades the atmospheric halo over the background. Inside the circle, it computes a sphere normal from the fragment’s 2D position. The term `sqrt(1 - x*x - y*y)` gives the near half of a unit sphere. That simulated normal supplies lighting and gives the planet a point on which to sample procedural continents, cracks and clouds.

As the material’s `TIME` advances, the shader samples continents and clouds at rotating positions on that sphere. Clouds move at their own speed. Shade increases on the side facing the virtual sun. Near the silhouette, the view-facing component decreases and the atmosphere gets a brighter rim. The same fragment writes the stars, disk and rim into `COLOR` for the 2D draw.

The mission console, hub stage and cutscene theater each set material parameters from the selected planet. The seed offsets the procedural terrain. The palette and atmosphere uniforms decide the colors. `viewport_aspect` lets the shader compensate for the viewport’s proportions. If a change gives you an egg instead of a sphere, check the aspect input at the caller before rewriting the sphere math. [Planet shader](../scripts/campaign/rts_planet.gdshader), [mission console](../scripts/campaign/RTSMissionConsole.gd#L510), [hub stage](../scripts/campaign/RTSHubStage3D.gd#L447), [cutscene theater](../scripts/campaign/RTSCutsceneTheater.gd#L468)

## Trace the Pioneer’s sight into the fog shader

Send the Pioneer back to the Colony Hub. The road around it stays bright, the deposits it scouted fade into shadow, and the far side of the map stays dark. Each of those regions comes from a different state in the same sight grid.

<figure class="annotated-shot">
<div class="shot-frame"><img loading="lazy" src="images/fog-ridge-stock.webp" alt="Paused Fog Ridge match with bright ground at the blue Hub, shaded terrain and crystals by the ramp, and dark unexplored ground to the far right."><span class="shot-marker" aria-hidden="true" style="--x:32.6%;--y:62.3%;--w:10%;--h:13%"><b>1</b></span><span class="shot-marker" aria-hidden="true" style="--x:62.9%;--y:69.9%;--w:6.5%;--h:11%"><b>2</b></span><span class="shot-marker" aria-hidden="true" style="--x:87%;--y:48%;--w:13%;--h:17%"><b>3</b></span></div>
<figcaption><p>Fog Ridge after the Pioneer returns. <a href="images/fog-ridge-stock.webp">Open the clean capture</a>.</p><ol><li>Visible ground by the Pioneer. The shader blends in zero fog at the cell center.</li><li>Explored ground beyond the Pioneer’s current sight. The fog partially covers the right-hand crystal patch.</li><li>Unexplored ground. The shader covers the terrain with the full fog color.</li></ol></figcaption>
</figure>

The game uses `Vector2(x, y)` for a point on the simulation map. In the 3D view, that point is `Vector3(x, elevation, y)`. That’s why the shader samples `world.xz` across the map. Here is the order for the Pioneer’s return to the Hub.

| Function | What to look for |
| --- | --- |
| 1. [`SimEngine._step_single_tick()`](../scripts/engine/SimEngine.gd#L2784) | The accepted Move order changes the Pioneer’s map position. Every eight simulation ticks, the engine refreshes vision when it’s enabled. |
| 2. [`SimEngine._refresh_vision()` → `_update_vision_cells()`](../scripts/engine/SimEngine.gd#L1236) → [`RTSVision.update()`](../scripts/engine/RTSVision.gd#L129) | Sight sources cover cells four world units wide. A cell that loses coverage after being visible becomes explored. The guard’s cell makes this transition when the Pioneer returns. |
| 3. [`RTSMain._process()`](../scripts/RTSMain.gd#L616) → [`RTSWorld3D.sync_3d_entities()`](../scripts/RTSWorld3D.gd#L1391) → [`_sync_fog()`](../scripts/RTSWorld3D.gd#L177) | The renderer reads `cells_for(local_player)`. It packs state into the alpha channel of an RGBA image, creates an `ImageTexture` on first use, and updates that texture when the cell bytes change. |
| 4. [`rts_fog.gdshader` → `vertex()` and `fragment()`](../scripts/rts_fog.gdshader#L8) | The quad covers the viewport. The fragment reads the existing scene depth, reconstructs a world point, and reads the sight mask at that point. |

In `_sync_fog()`, unexplored, explored and visible become alpha bytes `255`, `152` and `0`. At a cell’s center, those sample as full opacity, about 60% opacity and full transparency. Linear filtering blends neighboring samples at the edges, softening the boundary you see over the ramp. Unit visibility still uses the discrete cells. Both the 3D unit view and the player-scoped observation check `SimEngine.can_see_unit()`. A previously seen structure can have a separate remembered model, while the Rifleman in this lab disappears from the player’s view when it falls out of sight. [Unit visibility check](../scripts/engine/SimEngine.gd#L1301), [world unit filter](../scripts/RTSWorld3D.gd#L1500), [building memory](../scripts/RTSWorld3D.gd#L1818), [player observation](../scripts/engine/SimEngine.gd#L12687)

Run one coordinate through the setup. Fog Ridge is 108 by 80 map units. A four-unit cell gives a 27 by 20 texture. The guard at map position `(72, 49)` lands in zero-based cell `(18, 12)` after flooring both coordinates divided by four. That cell’s center is at `(74, 50)` on the map. At that center the texture is sampled at `(74 / 108, 50 / 80)`, which is the center of texel `(18, 12)`. When the guard goes out of sight, the cell value changes from visible to explored and that texel’s alpha changes from `0` to `152`. This arithmetic is what lets you check whether a fog artifact begins in the sight grid, the texture upload or the shader.

Godot draws the opaque world first. The fog mesh is a 2-by-2 quad. Its vertex shader writes clip-space positions so that it fills the viewport at any camera angle. Its high transparent draw priority places it late in the world draw. Depth testing and depth writes are disabled on the quad itself, while the fragment shader **reads** the depth texture from the scene behind it. That lets one quad shade hills, ramps and buildings without making a decal mesh for each bit of terrain. The screen-space HUD draws separately. [Fog setup](../scripts/RTSWorld3D.gd#L163), [screen-reading shaders](https://docs.godotengine.org/en/4.8/tutorials/shaders/screen-reading_shaders.html)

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

Start from [`games/robos-rts`](..). Set up the `godot` terminal command using [Before you start](00-before-you-start.md#make-godot-available-in-your-terminal) and import the project if this is your first run. Close any other Starfall playtest before running this fixture.

```sh
godot --headless --editor --import --path .
godot --headless --path . --script res://book/labs/chapter-14b/check_fog_ridge.gd
godot --path . --script res://book/labs/chapter-14b/check_fog_ridge.gd -- --capture=fog-stock.png
```

The rendered run opens a window briefly and writes `fog-stock.png` to your working directory. The lab loads a tiny paused map, issues a real Move order, steps ten simulated seconds and renders Starfall’s match scene at a fixed camera position. Open the image and find the pair of crystals below the ramp. One is in bright ground, and the other is in the explored band. The far right is unexplored. [Scenario data](labs/chapter-14b/fog-ridge.jsonld), [capture and assertions](labs/chapter-14b/check_fog_ridge.gd)

In [`scripts/rts_fog.gdshader`](../scripts/rts_fog.gdshader), add this line just after `uniform vec2 grid_extent;`.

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

Restore the original fog shader after the exercise.

## What draws an attack?

Starfall’s weapon bursts, projectiles, streaks, and slash fans use Godot’s built-in materials. Godot still renders those materials with GPU shaders. The game’s custom programs in this chapter control surfaces such as the Borer’s crater. For the stock weapons below, start with the event handler, scene geometry, material settings and effect lifetime.

<figure class="annotated-shot">
<div class="shot-frame"><img loading="lazy" src="images/weapon-animation-rifleman.webp" alt="Three game frames show a Rifleman winding up, firing a flash and tracer at a Silo at tick 5, and the tracer fading with the Silo still at 395 HP."><span class="shot-marker" aria-hidden="true" style="--x:43.4%;--y:59%;--w:2.5%;--h:8.8%"><b>1</b></span><span class="shot-marker" aria-hidden="true" style="--x:50.6%;--y:57.1%;--w:7.5%;--h:9%"><b>2</b></span><span class="shot-marker" aria-hidden="true" style="--x:74.7%;--y:90.9%;--w:15%;--h:9.2%"><b>3</b></span></div>
<figcaption><p>The Rifleman test from Chapter 14, annotated to separate the flash, the geometry of the tracer and the recorded damage. <a href="images/weapon-animation-rifleman.webp">Open the full-size test figure</a>.</p><ol><li>A pooled sphere creates the muzzle flash.</li><li>A narrow mesh points from the muzzle toward the target.</li><li>The tracer has expired and the Silo is still at 395 HP. Visual lifetime can finish independently of the damage tick.</li></ol></figcaption>
</figure>

| Effect | What animates or draws it | Where to open the code |
| --- | --- | --- |
| Rifleman muzzle flash and tracer | A cached muzzle offset gets transformed into the world. A burst sphere and streak mesh use unshaded `StandardMaterial3D`. The renderer grows or fades them and returns reusable nodes to a pool. | [`_render_profiled_attack()`](../scripts/RTSWorld3D.gd#L2995), [`_spawn_weapon_streak()`](../scripts/RTSWorld3D.gd#L2944), [`_take_weapon_effect()`](../scripts/RTSWorld3D.gd#L2600), [`_update_fx()`](../scripts/RTSWorld3D.gd#L2677) |
| Sunblade’s swing and broad slash fan | The rig’s strike progress moves the arm. Each frame, GDScript builds a fan of triangles with per-vertex colors into an `ImmediateMesh`. The unshaded additive material uses those colors for the arc and fade. | [`RTSBladeMelee.strike()` and `sync()`](../scripts/RTSBladeMelee.gd#L128), [`_sync_fan_mesh()`](../scripts/RTSBladeMelee.gd#L488), [`_slash_material()`](../scripts/RTSBladeMelee.gd#L613) |
| Torchguard’s stream of fire | The attack clip moves the model. The renderer reads two nozzle sockets, then draws orange streaks and expanding, drifting bursts. The line splash’s length and width are evaluated in map coordinates by the line-splash rule. | [`_render_workshop_attack()`](../scripts/RTSWorld3D.gd#L3148), [`_apply_line_splash()`](../scripts/engine/SimEngine.gd#L7819) |
| Moving projectile and impact | The ordinary render projectile advances between endpoints with an optional arc and triggers a visual impact burst as its timer ends. Specialized projectiles such as the Borer blast have separate render sync with their simulation projectile state. | [`_spawn_attack_projectile()`](../scripts/RTSWorld3D.gd#L2955), [`_update_fx()`](../scripts/RTSWorld3D.gd#L2677), [`_sync_borer_projectiles()`](../scripts/RTSWorld3D.gd#L3632) |
| Vault Borer emergence and blast | Ability handling animates the unit rig, spawns bursts and rings, and draws projectile meshes. The magma pool and ground glow under the body are the custom shaders you read in the aether section. | [`_render_vault_borer_ability()`](../scripts/RTSWorld3D.gd#L4734), [`_sync_vault_borer_state()`](../scripts/RTSWorld3D.gd#L4761), [Borer crater materials](../scripts/RTSModels.gd#L1578) |

If you want to change **when** the Rifleman fires, trace the windup and the simulation’s weapon event in [Chapter 14](14-make-combat-look-and-sound-right.md). If the tracer starts at the wrong end of the gun, check the muzzle socket and transform in `_render_profiled_attack()`. If the tracer starts in the correct place but disappears too fast, look at the effect’s duration and alpha in `_update_fx()`. These are different edits even though you see the result in the same frame.

### Where a custom attack shader would help

Suppose the Torchguard’s flame needs finer tongues of fire flowing away from the nozzle. Keep the two muzzle anchors and the simulation’s existing hit rules. An elongated quad or ribbon could supply the geometry. Its lengthwise UV would run from zero at the nozzle to one at the tip. A fragment shader could scroll a noise texture along that coordinate, reduce its contribution toward the far end, and feather its edges across the width. Pass a short-lived `progress` uniform from the attack effect to control its fade. This would replace the surface appearance of one effect and keep the gameplay timing at the same tick.

Before choosing that approach, check how the ribbon behaves from the game camera and whether multiple overlapping flames hide the target. A single thin mesh is cheap and clear for the Rifleman. A fan with per-vertex colors lets the Sunblade match a moving blade closely. A shader earns its place when the desired pattern is hard to encode with those meshes or the built-in material settings.

## Diagnose and measure a shader change

Use one paused match and change one input at a time. For a custom shader, start by assigning a flat unmistakable color and running the scene. If the flat color appears on the right object, you have confirmed that the material is bound and the draw reaches the viewport. Then output the suspect value as color. For a world-space material, look for continuity across adjacent pieces. For a mesh-space one, check that left, right, front and back are what you think they are. Return the actual color output once the diagnostic is finished.

| Symptom | Small experiment |
| --- | --- |
| Only one copy was supposed to change, but every vent changed. | In the debugger compare their material resources. Duplicate the target material and set the uniform on the copy. Check the exact spelling and value type in the declaration. |
| A surface is almost black under all lighting. | Try a clear solid `ALBEDO` on the intended surface. Verify whether the material uses `unshaded`, whether a lighting contribution reaches it, and whether the source texture was supplied as color or as data. |
| The fog is camera-locked or flipped. | Temporarily output the reconstructed position as `ALBEDO = vec3(fract(world.xz / 4.0), 0.0);` and force alpha to one on scene depth. Pan the camera. The four-unit pattern should stay on the terrain. Check which renderer produced the depth and restore the mask sample afterward. |
| Fog has the right shape but disagrees with targeting. | Compare a cell at its center both in player sight and in the uploaded texture. Check unit visibility separately. A soft pixel at the boundary is a blended drawing value. Targeting reads the underlying rule. |
| A glow covers units or produces hard intersections. | Toggle one translucent layer at a time. Inspect depth testing, depth writes, draw order, and whether the geometry intersects the object. An additive pass makes overlapping pixels brighter. |
| A shot looks late even though the damage test passes. | Compare the captured damage tick with the first and last rendering frames of the effect. Check muzzle setup, interpolation and effect lifetime. |

When profiling, check CPU updates and GPU work separately. Fog’s revision and cell checks avoid rebuilding and uploading the mask every frame. Its fullscreen quad still shades the entire viewport. At 1920×1080 that is about two million covered screen locations for the pass before accounting for other draws. A vent’s expensive region is more local, but several translucent plumes can cover the same screen locations. A tiny effect mesh can therefore be costlier when it fills more of the screen at close zoom.

Use the same camera and map at two window sizes, and record frame time rather than comparing the FPS number alone. Then compare the original and one disabled layer at the same window size. Keep VSync, renderer and other graphics options fixed during the comparison. If the scene becomes expensive only when many objects overlap on screen, investigate translucent drawing and overdraw. If uploading a new mask is the expensive part, inspect `fog_sync_ms` and the image and texture update path. A larger window test alone can suggest where to look. It cannot isolate the exact cost of a single pass.

For a gameplay regression check, use the headless fixture to test the rule and a rendered fixture to check the look. For an art change, keep the same tick and the same viewing seat in the before and after captures. For a pulsing surface, freeze or explicitly pass the phase when you need a strict pixel comparison. The [weapon animation lab](14-make-combat-look-and-sound-right.md) also shows how to hold a transient effect long enough to inspect it. Continue to [Chapter 15](15-build-a-map.md) to author the terrain these effects sit on.
