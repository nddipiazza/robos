# Runnable Starfall labs

These examples use the same Starfall project as the book. Open the [table of contents](../table-of-contents.md) for the lessons and explanations. Chapters 3–8 have separate [Outpost checkpoints](../outpost/) that need no Starfall edits.

To open a lab scene in Godot, import [`games/robos-rts/project.godot`](../../project.godot) from the book checkout. The runnable resources are under [`res://book/labs/`](./) in its **FileSystem** dock. For example, open [`first-band.tscn`](chapter-14b/first-band.tscn) from `chapter-14b` and run the current scene with **F6**. Open standalone Outpost checkpoints as their own projects. Open the Blender exercise’s art files from disk.

## Run the unmodified-game labs

From [`games/robos-rts`](../..), import the game once and run the following. Set up the `godot` command in [Before you start](../00-before-you-start.md#make-godot-available-in-your-terminal).

```sh
godot --headless --editor --import --path .
godot --headless --path . --script res://book/labs/chapter-09a/trace_pioneer_config.gd
godot --headless --path . --script res://book/labs/chapter-11/test_silo_near_crystal.gd
godot --headless --path . --script res://book/labs/chapter-17/trace_first_wave.gd
```

Read the [Pioneer configuration trace](chapter-09a/trace_pioneer_config.gd), the [Silo placement test](chapter-11/test_silo_near_crystal.gd), or the [first-wave trace](chapter-17/trace_first_wave.gd) alongside its output.

The [weapon capture lab](../14-make-combat-look-and-sound-right.md#separate-the-hit-from-its-picture) needs a rendered window. It exports the source frames and checkpoints for all four weapon examples.

The [Blender model lab](../14a-import-3d-models.md) includes Kenney’s donor garage and palette, an editable `.blend`, a finished GLB and a test yard that verifies the Workshop can still train a Howitzer.

The [shader chapter](../14b-shaders.md) includes a first 2D shader scene, a Material Yard that lets you hide the aether vents’ halo layer, and the Fog Ridge lab. Fog Ridge checks player visibility headlessly and verifies the three opacity values on a rendered run.

The [KGraph configuration chapter](../09a-kgraph-config.md) runs the offline schema checker and traces the first Pioneer in a seeded skirmish.

## Follow the unit, ability and capstone sequence

Chapters 12 and 13 teach the edits. Apply the [Marksman patch](chapter-12/marksman.patch) and the [Steady Aim patch](chapter-13/steady-aim.patch) if you want to check your own work or start directly at the capstone. The patches add the tutorial unit and ability to your practice branch. Use the game source shipped with this manuscript. Run the commands from the repository root.

```sh
git switch -c relay-approach-practice
git apply --check games/robos-rts/book/labs/chapter-12/marksman.patch
git apply games/robos-rts/book/labs/chapter-12/marksman.patch
git apply --check games/robos-rts/book/labs/chapter-13/steady-aim.patch
git apply games/robos-rts/book/labs/chapter-13/steady-aim.patch
```

If you made the changes by hand, use the tests directly. Before switching out of a practice branch, commit your exercise changes so you can return to them. From [`games/robos-rts`](../..):

```sh
godot --headless --path . --script res://book/labs/chapter-12/test_marksman.gd
godot --headless --path . --script res://book/labs/chapter-13/test_steady_aim.gd
godot --headless --path . --script res://book/labs/chapter-23/test_relay_approach.gd
godot --path . -- --scenario=res://book/labs/chapter-23/relay-approach.jsonld
```

The [training test](chapter-12/test_marksman.gd) checks eligibility, payment, timing, and range. The [ability test](chapter-13/test_steady_aim.gd) checks the control, hit, expiry, and reuse. The [capstone test](chapter-23/test_relay_approach.gd) checks the outcome of [Relay Approach](chapter-23/relay-approach.jsonld). For the figures and expected player inputs, see the [capstone walkthrough](../23-capstone.md#prove-the-rule-and-the-player-action).
