# Chapter 14 — Make combat look and sound right

Watch a Rifleman shoot a Provision Silo. The brief yellow line tells you where the shot went. The target’s health drops as the line appears. Pan away and the next shot sounds quieter, even though the units stay where they are. In Chapter 13 you changed what a unit can do. Here you’ll change how the player sees and hears what it did.

![Three frames of a Rifleman firing at a Silo. The yellow tracer appears in the middle frame and is gone in the last.](images/weapon-animation-rifleman.webp)

The Silo drops from 400 to 395 HP on the shot. It stays at 395 when the tracer fades.

## What you’ll build

- Adjust the Rifleman’s flash and check that the hit still happens at the same time.
- Recognize when a visible projectile represents damage that already happened and when it shows a hit still in flight.
- Follow a shot into the audio mixer and use a rendered test to check combat readability.

## Give damage and animation their own clocks

Outpost's attacks used the simulation to decide when to deal damage. Starfall uses that same clock for combat. The display can add a pose, flash, or trail with a lifetime measured in frame time. You can pause the simulated match at a hit and still inspect the drawing code. A weapon whose rules give its projectile travel time has a scheduled impact on the simulation clock.

Follow the Rifleman through these calls in [SimEngine.gd](../scripts/engine/SimEngine.gd).

1. An attack order or automatic targeting picks a target. `_begin_attack_on()` stops and faces the attacker, remembers the target tag and starts the weapon windup.
2. `_update_unit_orders()` advances the windup. When it expires, `_finish_unit_windup()` calls `_execute_weapon_hit()`. The normal carbine hit applies damage on that tick.
3. `_emit_weapon_fire()` reports the shot through `weapon_attack`. The damage, recovery and next-shot timing remain in the simulation.

Now switch to [RTSWorld3D.gd](../scripts/RTSWorld3D.gd). Its `_on_weapon_attack()` first considers visibility and camera range. `_render_profiled_attack()` transforms the Rifleman model’s cached `Muzzle` offset using its facing and elevation. It uses `_spawn_burst()` at that point and `_spawn_weapon_streak()` between it and the target. On later frames `sync_3d_entities()` drives recoil and lets `_update_fx()` fade and retire the effects. A tracer crossing the target cannot apply a second hit.

## Try it with four weapon shapes

**Change the Rifleman’s flash.** In [`config/attack-effects.json`](../config/attack-effects.json), find the Rifleman profile and increase `flash` from 0.28 to 0.40. Fire at a stationary Silo before and after. The flash should grow around the same muzzle, and the tracer gets a little thicker because the same profile sets its width. Check the target’s HP on the hit tick in both runs. Then turn the Rifleman around and repeat. The muzzle point should follow the weapon rather than the middle of the model.

![Three Sunblade frames showing the windup pose, the cyan blade fan, and recovery.](images/weapon-animation-sunblade.webp)

**Swing a Sunblade.** Its blade rig, in [RTSBladeMelee.gd](../scripts/RTSBladeMelee.gd), coils the arm during the windup. The attack event calls `strike()`. `sync()` then moves the arm and updates the fan mesh from the same slash progress. Watch the leading edge of the fan beside the blade. You can tune the shape without changing the simulation’s damage or the number of hits.

![Two orange streams pass through the front two Riflemen while a third stands beside the line.](images/weapon-animation-torchguard.webp)

**Draw a stream of fire.** The Torchguard’s `_render_workshop_attack()` starts a model animation and spawns orange streaks from two flame sockets. Place two targets in a line and a third off to the side. `_apply_line_splash()` uses map positions, segment length and width to decide which secondary targets take damage. The nozzles give the fire a recognizable shape.

![A Sentry missile launches, arcs through the air, and bursts on the target.](images/weapon-animation-sentry.webp)

**Watch a real flight.** `_launch_sentry_volley()` schedules the Longbow’s impact based on flight ticks. The view’s `_render_sentry_volley()` creates the body and exhaust. As `_update_sentry_missile()` animates the curve, the target keeps its health. The simulation’s `_step_sentry_missiles()` applies damage on the scheduled tick and reports the impact for the burst. Log the target’s health at launch, midflight, and impact to check that the drawing follows the rule. The [weapon animation walkthrough](10-troop-weapon-animations.md) includes the exact fixture results and effect internals.

## Separate the hit from its picture

Run the [weapon capture lab](labs/chapter-14/capture_weapon_animations.gd) from the game folder using graphical Godot.

```sh
godot --path . --script res://book/labs/chapter-14/capture_weapon_animations.gd -- "--capture-dir=$HOME/godot-projects/weapon-captures"
```

The output has fixed-camera frames for all four weapons and a `checkpoints.json` report with tick, HP, attack state and active effect types. Give the baseline and modified runs different capture directories. In the Rifleman example, compare the windup, flash and fade rows. Write down the target’s HP at the start. Follow windup until the first change in HP. That is your anchor for comparing effects. In the pictured Silo fight, it is tick 5. Change only the `flash` field and repeat from the same state. The same HP at the same tick gives you a control for the visual edit.

The carbine’s streak is already full length at birth. If it seems slow, inspect the lifetime and fade in `_update_fx()`. Moving the target-damage call later would change the game rules and leave the original visual timing problem unsolved. For the Longbow, try the opposite check. Record HP at missile launch, at a point where the body is clearly in flight, and on the impact tick. A delayed projectile has a target tag and a scheduled impact in the simulation, so a change to its flight rules should show up there before you look at how the arc is drawn.

| Question | Where to put the first breakpoint | What to compare |
| --- | --- | --- |
| Did the shot start? | `SimEngine._emit_weapon_fire()` | Attacker tag, target tag, weapon name and tick. |
| Did the view choose the intended shape? | `RTSWorld3D._on_weapon_attack()` | Weapon profile and the visibility of each endpoint. |
| Is the effect attached to the right place? | `_render_profiled_attack()` | Cached local muzzle offset, facing and world-space position. |
| Did the cue start once? | `RTSAudio._on_weapon_attack()` | Cue ID and whether the matching position-only event is suppressed. |

When you inspect a projectile in the debugger, keep track of which clock you paused. Pausing the simulation gives you a stable hit tick. Stepping a displayed frame advances interpolation and effects. A recorder that waits for a later frame can miss a short flash even when the hit is working. Place a capture immediately after the event, before you wait for later presentation frames.

## Move the camera and listen

Play the [distant shot](images/audio-rifle-distant.wav) and the [centered shot](images/audio-rifle-near.wav) at the same playback volume. These clips keep the camera height fixed and move its focus from 96 map units away to the Rifleman. The centered report was about 10 dB louder in the recording.

In [RTSAudio.gd](../scripts/RTSAudio.gd), `_on_weapon_attack()` chooses the report and calls `play_at()` with the shooter’s location. `_compute_spatial_db()` measures from the camera’s point of focus on the ground. It drops an event outside the audible radius. Inside that radius the gain falls by 18 dB times the squared fraction of the radius you’ve moved. At half the radius, the distance term is −4.5 dB. Zooming out extends the radius and adds its own attenuation, so try a pan at a fixed height before comparing zoom levels.

`play_at()` adds that gain to the cue’s base gain and sends the voice to the SFX bus. The world voice pool and burst limit keep a whole army from starting every sound at once. Selection sounds and alerts use `play_ui()` so a warning can reach you while your camera is somewhere else. Try clicking a unit, panning away from the fight, and clicking again. The selection cue stays steady while the next gunshot recedes. The [battlefield audio walkthrough](10-battlefield-audio.md) has the full calculation and the mixer checks.

## Debug a busy frame

![Paired captures of the rendering-load fixture before and after the test assertion was fixed. Both show a crowded battle with weapon streaks, shields, and overhead health bars.](images/ch14-rendering-load-before-after.webp)

The left capture failed and the right passed. Both show the test’s busy frame using the same scenario and camera. The pixel representing a wounded enemy’s opaque HP fill was red in both runs.

1. `_verify_controls()` selects a visible unit, waits for a finished frame, and reads the viewport. The same image contains weapon traces, smoke, shields, health bars and splash warnings.
2. `_check_battle_warnings()` finds a warned enemy with a partially depleted shield and samples a pixel inside its HP fill. Before the fix it expected the retired red `#ef6b5c`. The image contained `#ff282e`.
3. Follow the draw pass in [RTSMain.gd](../scripts/RTSMain.gd). It draws area warnings before the unit bars. `_draw_unit_bars()` paints this part of the enemy bar with the opaque `#ff282e` fill. That matches the failure’s reported pixel. Update the test’s expectation and keep the color tolerance tight enough to flag a covered or tinted bar.
4. Rerun. The sampled pixel agrees with the current fill, and Move, Attack, and Stop still take effect on the next tick. The gameplay renderer used for both captures is the same. Open the [rendering-load scenario](../tests/test_combat_rendering_load.gd) to see how it finds the sample without hard-coding a screen coordinate.

Use the graphical build for the rendering check so the test can read real pixels. The audio checks can run headless. Run both from the Starfall project directory.

```sh
godot --path . --script res://tests/test_combat_rendering_load.gd -- "--capture=$HOME/starfall-combat.png"
godot --headless --path . --script res://tests/test_audio_sfx.gd
```

The [sound effects regression](../tests/test_audio_sfx.gd) checks launch and impact timing.

## When it goes wrong

- A flash floats beside the barrel. Inspect the socket name, cached model offset, facing transform, and terrain elevation in that order.
- A late particle makes the hit look late. Log the hit tick and compare it to effect birth and removal. For a Longbow, inspect the scheduled impact rather than assuming the launch did damage.
- A shot goes silent in a busy battle. Check visibility, distance, the cue cooldown, and whether a world voice was free.

## Try it yourself

Lengthen a tracer until it feels sluggish, then shorten it until it is difficult to see. Keep the same attack setup and record the hit tick for each test. Choose a duration by looking at the resulting motion and readability. Then compare a centered and off-center shot at both zoom levels. Predict which off-center shot might be outside the tighter radius before you press Play.

## Recap

You followed the same combat event into a muzzle flash, a blade sweep and the audio mixer. A visible attack can tell the story of damage in a single instant or throughout a flight. In Chapter 15 you’ll build the terrain that determines where those fights happen.
