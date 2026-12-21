# Chapter 18 — Build small maps for end-to-end tests

Put two Riflemen on an empty field, ask them to run the same distance, and press **T** on one of them. Three seconds later, one is 10.8 map units ahead. The selected unit panel shows **Surge 8s**, and the health bar shows the 10 HP it spent. Starfall calls this ability **Surge Injector**. This chapter builds the tiny maps that make each of those changes easy to see and verify.

![Rendered gameplay checkpoints showing the Rifleman before activation, after pressing T, after outrunning the other Rifleman, and after Surge expires.](images/e2e-rifleman-surge-movement.png)

## Choose what the map needs to prove

| Fixture | What goes on the map | What the test measures |
| --- | --- | --- |
| Movement | Two friendly Riflemen at the same starting X in separate lanes | The selected unit pays 10 HP immediately, travels 1.5× as far, and loses its Surge timer after 704 ticks. |
| Fire rate | Two friendly Riflemen and two identical enemy Provision Silos | Both units fire normally at stationary targets. Compare the gaps between their shots. |
| Squad fight | Four Riflemen per side in mirrored lines, already within rifle range | One **T** press boosts all four selected units. By tick 256, the boosted squad has survivors and the other squad has none. |

Use the movement map to isolate movement from aiming and damage. Use structures that cannot shoot back to measure cadence without taking casualties. The squad fight then exercises automatic targeting, damage, and survival together. [Executable scenarios](../tests/e2e/features/ui/56_rifleman_surge.feature)

## Build the first map

Put the smallest map you need directly in a Gherkin doc string. The scenario loader uses `type` to look up unit stats and `id` to give the test a stable name. This is the entire starting state for the movement test.

```gherkin
Given an RTS test scenario
  """
  {
    "name": "Surge Injector - movement",
    "seed": 42, "paused": true, "decor": false,
    "map": {"width": 88, "height": 56},
    "units": [
      {"id": "control", "type": "rifleman", "owner": 1, "x": 24, "y": 23},
      {"id": "surge", "type": "rifleman", "owner": 1, "x": 24, "y": 33}
    ]
  }
  """
```

The two rows leave room for both units to move without colliding. Both goals use X = 65 so neither Rifleman reaches its goal during the three-second sample. `decor: false` keeps scenery from obscuring the subjects. `paused: true` stops automatic ticks while the inputs are sent. Add obstacles, elevations, buildings, or starting health to a fixture when those details affect the behavior you need to measure. Starfall's other scenarios also demonstrate loading a reusable map by slug. [Inline and named scenario steps](../tests/e2e/steps/rts_steps.py#L11), [scenario loader](../scripts/engine/SimEngine.gd#L859)

## Drive the same inputs a player uses

```gherkin
When the commander clicks unit "surge"
Then "surge" has 45 HP and 0 seconds of Surge
When the commander presses "T"
Then "surge" has 35 HP and 11 seconds of Surge
And "control" has 45 HP and 0 seconds of Surge
```

1. **Load.** Behave parses the doc string and uses `RTSClient.load_scenario()` to send it to `POST /scenario`. Godot resets the match and spawns the listed units. The fixture supplies the starting state.
2. **Select and press T.** The click step finds the Rifleman's observed map position and projects it into the viewport. It sends mouse events, waits for the selection to include the expected tag, and the key step sends a press and release through `POST /input`. `RTSMain._handle_hotkey()` finds the command card button and calls `_trigger_card_button()`, which passes the order to the simulation.
3. **Advance.** Right-click each unit's lane endpoint while paused. Advance 192 ticks together using `POST /step`. At 64 Hz that is exactly three simulated seconds, regardless of how long Behave or the renderer took.
4. **Check and capture.** Read `/observation` for the health, timer, map coordinates, or shot events you want to assert. Save the viewport and a JSON checkpoint after the assertion so the screenshot has matching numbers.

[Python client](../robos_rts_bot_sdk.py), [input steps](../tests/e2e/steps/control_group_steps.py#L40), [movement input](../tests/e2e/steps/tactical_controls_steps.py#L68), [control server](../scripts/GameControlServer.gd#L172), [Godot hotkeys](../scripts/RTSMain.gd#L2895)

## Check the effects instead of checking only the buff

The order immediately changes the selected unit from **45 to 35 HP** and gives it **11 seconds** of Surge. At tick 192, the control has moved **21.6** units and the boosted unit **32.4**. The test compares displacement from the common starting X using a small tolerance. At tick 703 the timer is still positive. The observation rounds the last 1/64 second to `0.02`. One tick later it reads zero, with health still at 35.

![Rendered firing-range fixture alongside a time series of shots by the boosted and unboosted Riflemen.](images/e2e-rifleman-surge-firing.png)

During the firing run, the game emits a `weapon_fire` event with source and target tags and the simulation tick. Filter by both tags, then take differences between consecutive shots. The control fired at ticks **5, 49, 93, 137, 181**, a **44-tick** interval. Surge fired at **4, 34, 64, 94, 124, 154, 184**, a **30-tick** interval. The median intervals capture sustained firing after the first windup and account for rounding to whole ticks. This fixture produces 12 events in three seconds, within the observation’s 15-event window. For a longer firefight, sample in smaller batches to avoid losing earlier events. [Assertions and capture code](../tests/e2e/steps/rifleman_surge_steps.py), [weapon fire records](../scripts/engine/SimEngine.gd#L7677), [observation window](../scripts/engine/SimEngine.gd#L12840)

## Fight four Riflemen against four

![Three rendered checkpoints from the squad fight. At tick zero both lines have four units. At tick 95 both sides are wounded. At tick 256 all four boosted blue Riflemen are still standing and the red line has been eliminated.](images/e2e-rifleman-surge-squad.png)

The squads start ten map units apart with the same four Y coordinates and the same weapons. Press **F2** to select the friendly army, verify all four tags, then press **T** once. The test checks each of the eight units before combat. Blue starts at 35 HP with Surge and red starts at 45 HP without it. Advance the paused clock so both sides begin together. Automatic targeting handles the exchange.

At tick 95 all eight units are still alive, with 17 HP per blue Rifleman and 21 per red Rifleman. By tick 256 all four blue Riflemen are still standing at 5 HP each and red has no survivors. The assertion requires at least one blue survivor and zero red survivors by that deadline. In a fixture without bases the surviving units are the outcome to check.

Temporarily setting the Surge attack-speed multiplier to 1.0 kept the health cost and the active timer. The same squad test then failed with zero blue survivors. Restoring the multiplier restored the win. This checks that the outcome assertion catches a broken combat effect even when the ability still looks active in the HUD.

## Run the tests and investigate a failure

From `games/robos-rts`, with Godot 4 and Behave installed (`python -m pip install behave`):

```powershell
godot --headless --editor --import --path .
$env:RTS_MODE = "human"
python -m behave tests/e2e/features/ui/56_rifleman_surge.feature
```

If Godot is outside your `PATH`, use its full path for import and set `GODOT_BIN` to that executable for the runner. In Bash, run the last command with `RTS_MODE=human` before `python`. The runner starts a separate game on an isolated control port. Open `tests/e2e/reports/rifleman-surge/` for the eight checkpoint PNGs and matching JSON files. If reproducing a screenshot from a failed run, verify the timestamp so you are looking at that run's output.

| If this fails | Start here |
| --- | --- |
| The unit never pays the health cost | Check selection and command card routing. Then inspect `surge_block_reason()`. Ladder rules can require research, and a unit needs more than the health cost to activate. |
| Health drops and the timer shows, but the runner never pulls ahead | Check `effective_move_speed()`, the issued move orders, and both starting positions. |
| The timer works but successive shots stay equally spaced | Check `_attack_speed_multiplier()` and how `_update_unit_timers()` spends the weapon cooldown. |
| The screenshot is missing or looks wrong | Check that the test is rendered, then verify the camera framing and selected unit. The JSON tells you which tick and units the viewport should be showing. |

Try replacing **T** with **G** in the movement scenario. The test should fail at the first post-input health and timer check. Restore **T**, then try starting the Rifleman at 10 HP and change the expected outcome to a rejected activation. Starfall’s related research fixture already exercises a low-health Rifleman and an upgrade that reduces the cost. [Surge execution](../scripts/engine/SimEngine.gd#L9133), [ability requirements](../scripts/engine/SimEngine.gd#L11978), [movement speed](../scripts/engine/SimEngine.gd#L6481), [tick timers](../scripts/engine/SimEngine.gd#L4221), [research fixture](../tests/e2e/features/ui/28_production_attachments.feature#L68)

## Debug a failing test from its screenshot

A second test map starts with a single Muster Hall at `(30.5, 30)` and **200 crystal / 100 aether**. Select the Hall and press **C** to build a Fabrication Module on its east pad at `(36, 30)`. The foundation appears immediately. The test checks the payment first, then clicks the unfinished module and checks that it is selected. The failure came on the next step. The test pressed **X**, but the module’s Cancel Construction button showed **Esc**.

![Three screenshots from the test at the same camera position. After X, the foundation remains and the resource HUD reads 150 crystal and 75 aether. After Escape, the pad is clear and the HUD reads 187 crystal and 93 aether. The replacement completes with 137 crystal and 68 aether remaining.](images/e2e-attachment-cancellation.png)

| Run | Input and tick | Pad at `(36, 30)` | Crystal / aether |
| --- | --- | --- | --- |
| Both | Press **C** on the Hall at tick 0 | Unfinished module, tag `1002` | 150 / 75 |
| Before | Press **X** on the module at tick 0 | Tag `1002` remains and the empty-pad assertion fails | 150 / 75 |
| After | Press **Escape** on the module at tick 0 | Empty pad and the Hall’s attachment slot is released | 187 / 93 |
| After | Rebuild with **C** and advance to tick 3,200 | Finished replacement, tag `1003` | 137 / 68 |

The game had moved construction cancellation to **Escape**. The feature still used the old **X** binding. The fix changes the test input to match the current command card. `RTSMain._handle_hotkey()` issues `cancel_construction` for the selected unfinished structure. `SimEngine._issue_command_inner()` calls `_cancel_construction()`, which uses `_refund_structure()` to refund 75% of each paid cost, rounded down, unlink the attachment, and remove the foundation. The restored balance proves the refund ran. Finishing a replacement on the same pad proves the Hall can use the slot again. [Command card label](../scripts/RTSMain.gd#L2618), [Escape dispatch](../scripts/RTSMain.gd#L2984), [command handler](../scripts/engine/SimEngine.gd#L9003), [refund and removal](../scripts/engine/SimEngine.gd#L5414)

Capture the viewport immediately after the input and before the assertion. This preserves the failing state even when later steps are skipped. To rerun this exact fixture from `games/robos-rts`, keep `RTS_MODE=human` and select the first scenario by its line number:

```powershell
python -m behave tests/e2e/features/ui/28_production_attachments.feature:3
```

The test writes `roadmap-attachment-selected.png`, `roadmap-attachment-after-cancel.png`, and `roadmap-production-attachment.png` to `tests/e2e/reports/`. Look at the shown shortcut and the resource counters before tracing into the simulation. [Attachment feature](../tests/e2e/features/ui/28_production_attachments.feature#L3), [engine checks for payment, cancellation, and rebuilding](../tests/test_production_attachments.gd#L68)
