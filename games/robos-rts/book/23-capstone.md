# Chapter 23 — Ship an original scenario

In **Relay Approach**, a Marksman holds a ridge above an enemy Provision Silo. A Rifleman guards the Silo below. The two sides are close enough to see each other, but neither can hit from its starting position. Press **T** and the Marksman can clear both targets without taking a step. The nearby ramp gives a second squad another way to reach the fight.

![Relay Approach at the start of the test. The blue Marksman stands above the red guard and relay. Two blue Riflemen wait beside the ramp.](images/relay-01-ready.webp)

You’ve already built the mechanics for this encounter. Chapter 12 added the Marksman. Chapter 13 gave it a temporary range bonus. Chapter 15 taught you how to author ground and placements. Here you’ll arrange those pieces into a finished contribution that somebody else can play, verify and change.

## Start with a playable reference

From the repository root, finish Chapters 12 and 13 or apply their solutions in order on a practice branch. Follow the [lab setup](labs/README.md) if you’re starting from a fresh copy. From [`games/robos-rts`](..), launch the reference scenario:

```sh
godot --path . -- --scenario=res://book/labs/chapter-23/relay-approach.jsonld
```

1. Read the battlefield before moving. The blue Hub is your starting base. The Marksman on the right lip of the ridge faces the red guard. The two blue Riflemen to the south cover the ramp.
2. Select the Marksman and verify that **T** is on its card. Press **F12** to unpause. Wait a few seconds. Both targets should remain alive, and the Marksman should stay where you selected it.
3. Press **T** once. Watch the guard’s health and the dark cooldown sweep. The guard falls first, then the Marksman acquires the red Silo. Destroying the Silo wins the scenario.
4. Restart from the launch command. Try a different approach with the pair at the bottom of the ridge. Move the squad down the ramp and use attack-move when you’re ready to engage. Keeping the first playthrough separate makes it easier to see which path the troops actually take.

![The same camera view after activating Steady Aim. The Marksman is still on the ridge, the target is wounded, and the ability is on cooldown.](images/relay-02-first-shot.webp)

The test takes this picture one simulated second after activation. It checks that the guard is wounded and that the selected unit’s ground position is unchanged.

## Plan the encounter as a decision

Decide what a tester should choose before you start drawing. Here the choice is between spending an ability to stay in a strong position or walking another squad down the ramp. The encounter works because the first target sits in the narrow interval between the Marksman’s normal range and its aimed range. If you move the guard too close to the ridge, the Marksman starts firing before the player acts. Move it too far and the ability button offers no advantage.

The Marksman is at `(24, 26)` and the guard is at `(43, 26)`. Their centers are 19 units apart. Subtract both units’ collision radii of 0.85 and the weapon-gap calculation gives 17.3. Base range is 16 and Steady Aim raises it to 20. With the targets on hold, there is no closing movement to change that calculation. Test this first on flat ground if you are designing a different unit or weapon. Place the encounter into the map after the distances work.

An opponent that can wander would hide the lesson. A clear line of sight and a hold order make the starting state reliable. The preset HP on the guard and relay lets one window of Steady Aim finish the job. Both are ordinary game entities. The preset only changes their starting health for this scenario.

## Build the map yourself

Open [the scenario file](labs/chapter-23/relay-approach.jsonld) beside the Map Editor. Launch [`scenes/MapEditor.tscn`](../scenes/MapEditor.tscn) with the explicit path if you want to inspect the reference.

```sh
godot --path . res://scenes/MapEditor.tscn -- --map=res://book/labs/chapter-23/relay-approach.jsonld
```

Use **Save As** to keep your own work separate. You can also start a blank 64 × 56 map and build it from these three pieces.

| Piece | Authoring action | What to check in playtest |
| --- | --- | --- |
| Ridge | Place high ground from `(9, 16)` with width 19 and height 26. | The Marksman’s starting point sits on top, with the guard on the lower ground. |
| Ramp | Place a ramp from `(27, 34)` with width 12 and height 8. The west end meets the ridge. | A Rifleman can start on the ridge, descend to `(41, 41)`, and return without trying to cross the cliff face. |
| Units | Use the reference coordinates. Put the Hub and friendly troops on seat 1, and the guard and Silo on seat 2. | Unit ownership, the firing distance and each group’s first order are visible as soon as the test starts. |

The plain rectangular terrain is deliberate. The ridge teaches height and the ramp teaches continuity without the external terrain grid used by The Lantern Vault. In Chapter 6 terms, your first check is connectivity. The terrain mesh only shows how you expect the route to look.

For the objective and starting orders, inspect these fields in the saved scenario.

```json
{
  "paused": true,
  "victory": "all_structures",
  "units": [
    {"id": "marksman", "type": "marksman", "owner": 1, "x": 24, "y": 26, "hold_position": true},
    {"id": "guard", "type": "rifleman", "owner": 2, "x": 43, "y": 26, "hold_position": true, "hp": 28},
    {"id": "relay", "type": "silo", "owner": 2, "x": 44, "y": 22, "hp": 26}
  ]
}
```

This excerpt leaves out the terrain and support placements. The actual map also needs the blue Hub. `load_scenario_dict()` in [SimEngine.gd](../scripts/engine/SimEngine.gd) initializes an elimination match when it reads `victory: "all_structures"`. Each seat needs at least one qualifying structure. In this scenario the enemy Silo is the only enemy structure. After it falls, `_check_match_result()` sees that seat 2 has no qualifying structures and calls `_finish_match()`. That gives you a real victory screen using rules the game already has.

Use authored IDs such as `relay` in the test and scenario notes. The player sees the unit type, **Provision Silo**. If you want a different scenario objective later, add an explicit rule and a reason to show on screen, as the Lantern Vault director did for `temple_activated`.

## Prove the rule and the player action

The [included test](labs/chapter-23/test_relay_approach.gd) drives the same scenario twice in two modes. Start with the headless rules check. Then run it in a window to repeat the input with the actual command card and capture frames.

```sh
godot --headless --path . --script res://book/labs/chapter-23/test_relay_approach.gd
godot --path . --script res://book/labs/chapter-23/test_relay_approach.gd -- "--capture-dir=$HOME/godot-projects/relay-captures"
```

1. **Check access.** Ask `compute_smooth_path()` for the route down from the support unit to the low ground. Check the route’s endpoint, since a partial path can contain waypoints without reaching the other side.
2. **Make the control run inside the same encounter.** Keep the Marksman on hold for three simulated seconds. Check that both the guard and the Silo still have their original HP. If a change lets the Marksman shoot before you press T, this part fails.
3. **Use the ability.** The headless test calls `issue_command()`. The rendered test selects the Marksman with an injected world click and presses T through the normal input handler. In both cases check `steady_aim_ready` to show the order took effect. After a second, compare the guard’s HP and the Marksman’s position with their values from the control.
4. **Check the result.** Step through the rest of the ability window. Verify that the marked guard and relay have been destroyed, that the Marksman stayed at its starting position, and that the match state belongs to the blue seat. The test observes the match outcome produced by the simulation.

![Starfall’s victory screen after the enemy relay falls.](images/relay-03-victory.webp)

| Captured state | Tick | What to look for |
| --- | ---: | --- |
| Ready | 192 | The hold-position control has run for three seconds. The two targets are alive and the T button is ready. |
| First shot | 256 | The guard is wounded. The Marksman is still on the ridge. T is recharging. |
| Victory | 497 | The Silo’s destruction ends the match. The game freezes the simulation at the winning tick. |

The capture keeps the camera fixed. The player’s click and keypress are part of the proof, as is the outcome in `match_state`. A screenshot on its own could show the wrong trigger or a fixture that started near a win. The initial control and tick samples give the picture context.

## Turn the reference into your own contribution

Make a one-sentence brief for your variant. For example, “The Marksman uses the ridge while a Pioneer takes the southern path to reveal the relay.” Use the briefing to decide which starting resource, unit or ramp you actually need. Change one variable first and predict the result. If you move the relay farther away, predict whether the Marksman will still automatically acquire it. Open the new map, run the same checks, and compare their results with the reference. Update your tests to describe the new decision.

Include these four pieces when you hand the variant to another developer.

- A source change that makes the unit or ability available, with the exact branch or patch required.
- A playable map with a stable seed, starting formation and objective the tester can see.
- A focused test and the command to run it. Show the first state where the intended behavior differs from the control.
- A short walkthrough with the launch command, player inputs, expected win or loss and two or three labeled images. Keep your screenshots at the same angle for changes over time.

## When it goes wrong

- **The red guard already shoots when the clock starts.** Check both positions and look for a move order. Set the two units to hold and recalculate the edge-to-edge gap. The initial three seconds should be quiet again.
- **The bonus appears but the relay survives.** Inspect `steady_aim_until`, the Silo’s HP and the Marksman’s acquired target. A longer route or an extra target can use up the entire window even when the range calculation is correct.
- **The approach looks open but the squad diverts.** Follow one Rifleman using the route and steering checks from Chapter 6. If it never finds a complete route, inspect how the plateau and ramp meet before tuning local avoidance.
- **The Silo is gone and play keeps going.** Check that the scenario has `victory: "all_structures"` and look for another living enemy structure. If the blue Hub is missing, the same rule may finish the match in the red seat’s favor at the start.

## Recap

You turned one rules change into a decision somebody else can play. The map gives the decision a place to happen, and the control, shot and victory captures show the result. For your next Starfall contribution, start from what the player should be able to do, follow the smallest real code path, and leave behind a scenario that proves it.
