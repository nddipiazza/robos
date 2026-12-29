# Chapter 14A — Bring a 3D model from Blender into Starfall

Start with a garage someone else has already modeled. Open it in Blender, fit it to the Workshop, and add one roof panel. Export that version and put it on the battlefield. The same Workshop should still accept a training order and produce a Howitzer.

[![Matched Blender renders of Kenney’s garage before the edit and the same garage with a raised orange roof panel.](images/workshop-blender-comparison.webp)](images/workshop-blender-comparison.webp)

*The donor garage, scaled for comparison, and the finished Blender model. The orange panel is the one new mesh.*

This exercise uses Blender 4.5 LTS and Godot 4.8. Both run on Linux, macOS and Windows. You’ll work with a mesh, its texture and two transforms. You can begin with the [editable checkpoint](labs/chapter-14a/workshop.blend) or follow the manual steps. [Blender 4.5 LTS](https://www.blender.org/download/lts/4-5/), [Godot 3D import formats](https://docs.godotengine.org/en/4.8/tutorials/assets_pipeline/importing_3d_scenes/available_formats.html)

## Pick a donor model you can actually ship

Kenney’s **City Builder Starter Kit** is a public Git repository. Its README licenses the art under **CC0 1.0 Universal** and the starter kit code under MIT. This lab takes the art files. The garage has a clear silhouette, a flat bottom, and a door that reads from a distance. Those traits matter as much as the texture when the player is commanding a whole base. [Pinned upstream kit](https://github.com/KenneyNL/Starter-Kit-City-Builder/tree/4535092b740b378b700efd9df9e27a631815b84a), [CC0](https://creativecommons.org/publicdomain/zero/1.0/), [lab provenance](labs/chapter-14a/kenney-source/README.md)

The lab includes the two original files in the same relative layout as the kit.

```text
kenney-source/
  building-garage.glb
  Textures/
    colormap.png
```

Keep `Textures/colormap.png` beside the model in that folder layout, including the capital **T**. This particular upstream GLB references the image externally. Its UV coordinates tell the renderer where each face samples that color palette. If you extract just the GLB, Blender can import the geometry while reporting a missing image and losing those colors. Your final export will embed the image in the GLB. [Original garage](https://github.com/KenneyNL/Starter-Kit-City-Builder/blob/4535092b740b378b700efd9df9e27a631815b84a/models/building-garage.glb), [original texture](https://github.com/KenneyNL/Starter-Kit-City-Builder/blob/4535092b740b378b700efd9df9e27a631815b84a/models/Textures/colormap.png)

For your next asset, record the repository, revision, exact source paths, license and modifications in a note alongside the files. Check the license for the *model and its textures*, especially when a repository contains art from several contributors.

## Open the garage and get oriented

In Blender, open a new file. Hover over the 3D Viewport, select the default objects with **A**, and delete them. Bring in `kenney-source/building-garage.glb` with **File → Import → glTF 2.0**.

Click the garage in the **Outliner**, the scene tree at the top right. Use **View → Frame Selected** to center the viewport on it. Orbit with the middle mouse button and scroll to zoom. The **Material Preview** shading button at the top right of the viewport lets you see the door and wall colors. Hold off on editing the material until you can see the original palette.

[![Blender’s Layout workspace with the imported garage selected, the door and wall colors visible in Material Preview, and building-garage highlighted in the Outliner.](images/blender-garage-imported.webp)](images/blender-garage-imported.webp)

*The donor immediately after import. In the viewport’s Item sidebar, the X and Y dimensions read 1 m.*

In Blender’s **Object Mode**, moving an object moves its mesh as a whole. In **Edit Mode**, you can move individual vertices, edges and faces. You’ll stay in Object Mode for this first lab. The donor supplies the shell, and you’ll make a separate cube into a roof panel. Keeping those meshes separate lets Starfall tint just the panel.

## Fit it to the Workshop

Starfall positions a structure by the model’s origin. This garage already has its origin centered at the base, at Blender `Z = 0`. Keep that point at the ground so the building lands where the simulation places it. Use the stock [`assets/models/workshop.glb`](../assets/models/workshop.glb) as your scale reference. Its visible geometry is about 5.7 units wide, and the donor starts one unit wide.

1. Select the imported garage and rename the **object** `WorkshopShell` with **F2**.
2. Press **S**, type `5.4`, and confirm. The shell now spans about 5.4 units in both ground directions. Leave its location at the origin.
3. Choose **Object → Apply → Scale**, or use **Ctrl+A → Scale**. The geometry keeps its size and the object reads `1, 1, 1` for Scale. Open the sidebar with **N** and verify that **Dimensions** are about `5.4 × 5.4 × 2.97`.

[![Blender’s Item sidebar with WorkshopShell selected. Scale is 1.000 on each axis and Dimensions are 5.4 m, 5.4 m, and 2.97 m.](images/blender-workshop-scale.webp)](images/blender-workshop-scale.webp)

*Check both groups of fields after applying the scale. Scale shows 1.000 on each axis and Dimensions still show the enlarged shell.*

Blender uses `Z` for height. Godot uses `Y`. The glTF exporter converts the axes when **+Y Up** is enabled. The two ground dimensions in this step are Blender’s `X` and `Y`. Compare these measurements against the model in Godot after import. [Blender glTF exporter](https://docs.blender.org/manual/en/latest/addons/scene_gltf2.html)

Visual bounds and the build footprint are different measurements. The Workshop definition in [`config/units.json`](../config/units.json) gives the simulation a `3 × 3` footprint and 1,250 HP. Importing a mesh changes what you see and can change where the mouse hits its visible bounds. Placement, collision, and the training queue still come from the simulation. Test a replacement next to neighboring buildings so a roof overhang stays readable. [Workshop definition](../config/units.json#L2691), [mouse-picking bounds](../scripts/RTSWorld3D.gd#L2555)

## Add one visible edit

Add a cube with **Shift+A → Mesh → Cube**. Press **F2** and name the object `Surf_team_roof`. In the **Item** tab of the **N** sidebar, set these values. The location puts the panel on the recessed deck inside the rim.

| Blender field | X | Y | Z |
| --- | ---: | ---: | ---: |
| Location | 0 | 0 | 2.86 |
| Dimensions | 2.7 | 1.35 | 0.36 |

Apply the cube’s scale after setting the dimensions. In **Material Properties**, choose **New**. Give the panel an orange **Base Color** and set **Roughness** to about 0.65 for a matte finish. The orange makes the edit clear in Blender. In Godot the game makes this mesh blue for player one and uses the other player’s color for player two.

[![Blender with the orange roof panel selected. The Outliner shows Surf_team_roof as a separate object, the Item sidebar shows its placement and dimensions, and Material Properties shows the orange Base Color.](images/blender-workshop-roof.webp)](images/blender-workshop-roof.webp)

*The selected roof panel at `Z = 2.86`. The Outliner, Item sidebar, and Material Properties show its name, dimensions, and paint.*

The object name is the connection. Starfall’s `_apply_baked_team_colors()` finds `MeshInstance3D` children whose names contain `surf_team` and overrides those meshes’ materials. The garage shell keeps Kenney’s palette. If you join the panel into the shell mesh, the override may recolor the whole shell or miss the panel name entirely. [Team-color function](../scripts/RTSModels.gd#L1923)

The stock export also has an empty called `RallyPoint`. To preserve that scene detail, add **Empty → Plain Axes**, name it `RallyPoint`, and set its Blender location to `(0.24, -3.096, 0)`. The visual world batches this Workshop into meshes, and the simulation sets the actual rally destination. The empty documents the original export’s placement and is available on the imported scene.

## Save the Blender file and export the GLB

1. Use **File → External Data → Pack Resources**. Save a `.blend` file in your art working directory. That’s where you return to change the roof or add a detail.
2. Choose **File → Export → glTF 2.0**, and set **Format** to **glTF Binary (.glb)**. Keep **+Y Up** enabled. This small file has only the shell, roof and empty, so export the whole scene. If you added lights or a camera to inspect the model, select the three asset nodes and turn on **Selected Objects**.
3. Export as `workshop.glb` in a temporary folder. Import that file into a blank Blender scene if you want to check that the palette, both meshes and the empty survive the export.

[![Blender’s glTF export dialog with Format set to glTF Binary (.glb), +Y Up checked under Transform, and workshop.glb in the filename field.](images/blender-workshop-export.webp)](images/blender-workshop-export.webp)

*Check **Format** and **+Y Up** on the right, then confirm the filename at the bottom.*

Blender edits the source file. Godot imports the GLB as a scene resource and can ship that resource with the game. It can also import a `.blend` through a locally installed Blender. Using a GLB lets someone else run and import this game build with Godot alone. [Godot 3D import formats](https://docs.godotengine.org/en/4.8/tutorials/assets_pipeline/importing_3d_scenes/available_formats.html)

The lab includes [workshop.blend](labs/chapter-14a/workshop.blend), [workshop.glb](labs/chapter-14a/workshop.glb), and [a short Blender Python script](labs/chapter-14a/build_workshop.py) that builds the sample from the [donor garage](labs/chapter-14a/kenney-source/building-garage.glb). With `blender` on your terminal path, run this from [`games/robos-rts`](..). Use the Blender application for the manual workflow on any platform.

```sh
blender --background --python-exit-code 1 --python book/labs/chapter-14a/build_workshop.py -- book/labs/chapter-14a/kenney-source/building-garage.glb ../workshop-art
```

## Install it through Starfall’s normal model lookup

Make a practice branch from the repository root with `git switch -c workshop-art-lab`. The lab changes one art file in your game checkout. You can run the stock comparison before copying anything. The installed game chooses models by ID.

1. Close the running match. Copy your exported `workshop.glb`, or the finished lab GLB, over [`games/robos-rts/assets/models/workshop.glb`](../assets/models/workshop.glb) on your practice branch.
2. Return to the Godot editor and wait for the asset scan. Double-click the asset in **FileSystem** for the import preview. If working from a terminal, run `godot --headless --import --path .` from [`games/robos-rts`](..).
3. Launch a fresh match. The model cache is populated within one game process, so relaunch after each export when comparing two versions. Inspect the Workshop at normal gameplay zoom as well as close up. Make sure the door and team panel read, the building sits on the ground, and the selection ring surrounds the base.

In the fixed-camera test yard, the two shapes look like this.

[![Two frames from the same Godot yard, showing the selected stock Workshop and the selected garage-based Workshop with a blue roof panel.](images/workshop-gameplay-before-after.webp)](images/workshop-gameplay-before-after.webp)

*Actual Godot gameplay captures cropped to the same area. The Workshop remains the selected producer in both frames.* [Full edited game frame](images/workshop-gameplay-edited.webp)

## Trace the asset from the map to the screen

1. The [test yard](labs/chapter-14a/workshop-yard.jsonld) places a unit of type `workshop`. `SimEngine.load_scenario_file()` loads the scenario and the simulation calls `spawn_unit()` using that type’s definition. [Scenario loader](../scripts/engine/SimEngine.gd#L1050)
2. On a gameplay frame, `RTSMain._process()` calls `RTSWorld3D.sync_3d_entities()`. When it needs a view for this unit, `_create_unit_node_3d()` asks `SimEngine.unit_model_type()` for its model ID and calls `RTSModels.build()`. The Workshop is listed in `BAKED_MODELS`, so the model builder takes the imported-asset path. [Frame loop](../scripts/RTSMain.gd#L616), [entity sync](../scripts/RTSWorld3D.gd#L1391), [view construction](../scripts/RTSWorld3D.gd#L2100), [model catalog](../config/models.json#L23)
3. `_build_baked_model()` calls `instantiate_model("workshop")`. The loader caches a `PackedScene` under the model ID and instantiates it. `_apply_baked_team_colors()` then assigns the owner’s material to the panel. The regular import uses Godot’s resource loader. The source-launch fallback can read the GLB directly through `GLTFDocument`. [Baked model setup](../scripts/RTSModels.gd#L1975), [asset loading](../scripts/RTSModels.gd#L2058)
4. The world computes pick bounds from the visible meshes, then extracts mesh and material data from this batchable human structure. It can render repeated structures through `MultiMeshInstance3D` while using a separate view node for the selection ring and other state. `RTSIcons` also calls `RTSModels.build()` when it generates the HUD portrait. [Part extraction](../scripts/RTSWorld3D.gd#L2361), [portrait build](../scripts/RTSIcons.gd#L71)

If you choose a moving unit instead, check the local facing direction. Starfall expects local **+X** for its models. Create one waypoint along a known map direction and see if the nose leads the unit there. For an animated unit, preserve the named parts, attachment transforms, armature and animation clips its script uses. A muzzle or blade pivot belongs at the attachment point so the [weapon effects chapter](10-troop-weapon-animations.md) can anchor the effect there. [Model conventions](../scripts/RTSModels.gd#L16), [attack anchors](../scripts/RTSWorld3D.gd#L2180)

## Prove the skin and the simulation both work

Run the lab from [`games/robos-rts`](..). Use the first command with the stock asset. After copying the edited GLB and reimporting, use the second.

```sh
godot --headless --path . --script res://book/labs/chapter-14a/check_workshop_model.gd
godot --headless --path . --script res://book/labs/chapter-14a/check_workshop_model.gd -- --edited
```

The edited check finds two distinct meshes, checks that the palette texture is embedded, builds copies for both owners to check the panel material, and verifies the original empty’s position. Both versions use the same test yard and match definition. The test checks the Workshop’s footprint and HP, then queues a Howitzer under the same rules. Watch the bank change from **500 crystal and 500 aether** to **350 crystal and 375 aether**, then check that the Howitzer is on the map after its training time. [Runnable check](labs/chapter-14a/check_workshop_model.gd)

To save a frame, omit `--headless` and add an absolute screenshot path. The graphical run checks the world renderer’s bounds as well as the imported resource.

```sh
godot --path . --script res://book/labs/chapter-14a/check_workshop_model.gd -- --edited "--capture=/absolute/path/workshop-edited.png"
```

Use the same flags without `--edited` and with a different output path to capture the stock frame. Keep a copy of your finished art outside the checkout. To put the stock model back on this practice branch, run `git restore games/robos-rts/assets/models/workshop.glb` from the repository root and reimport it.

## Diagnose the first bad import

| Symptom | First check |
| --- | --- |
| The garage is gray or has an error texture | Keep the donor’s `Textures/colormap.png` at its original relative path, then reimport and export with the image included. |
| The building floats or sinks | In Blender’s side view, check the floor against `Z = 0`. Look at the mesh and the object origin separately. |
| The Workshop is tiny or taller than the Hub | Check the applied dimensions in Blender, then preview the GLB in Godot to verify the imported scale. |
| The blue panel stays orange or the entire shell turns blue | Check that the panel is a separate object named `Surf_team_roof`. Check that the unit takes the baked-model path. |
| The import preview shows the new shape but the match shows the old one | Check the exact project-relative filename, complete the import, and restart the game to refresh the model and render caches. |
| The visual model seems to block or select more area than expected | Compare placement grid cells, visible mesh bounds and selection behavior separately. Give each one a test around neighboring buildings. |

Try the same workflow with a second building from the kit. Fit it before adding detail, and compare the result with a stock building at game zoom. Favor a few visible shapes and shared materials. Each unique material can introduce another surface to render, and Starfall still has to draw many units, buildings and effects in a busy frame. Use [the performance chapter](20-real-time-and-performance.md) when a replacement changes render cost.

## Make a small part from scratch

Replace the flat roof panel with a vent. Keep the original garage and use the panel’s dimensions as your bounding box. In Blender, duplicate the panel, enter **Edit Mode**, select all its edges, and bevel them with **Ctrl+B**. Use a small bevel with one segment. This adds a face that can catch the light when seen from above. Add two slender dark boxes above it as vent slats. Compare it with the plain panel at the same size in Godot.

From there you can block out an entire building by combining simple shapes for the base, main room and entrance. Work at the target footprint, use the same ground-level origin, and run one silhouette through the export and camera check before spending time on rivets or textures. Add UVs when a part needs a painted image. For solid-colored details like this panel a Principled material is enough, and reusing a palette across parts keeps the art and its render cost easier to manage.
