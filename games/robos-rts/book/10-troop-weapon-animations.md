# Animate troop weapons

A Sunblade draws back its arm and sweeps a fan of light through the target. A Rifleman makes a flash at the barrel and draws a thin tracer. A Torchguard sends two orange streams past the front unit into a second one. All three effects start from combat state, but the renderer builds a different pose and shape for each weapon. You can follow the paths below in the current GDScript and see the exact hit ticks in captured gameplay.

## Read the two clocks

The simulation advances at **64 Hz**. `SimEngine._begin_attack_on()` stops the attacker, faces the target, locks its tag, and starts a windup from the weapon’s `damage_point`. `_update_unit_orders()` advances the windup and calls `_finish_unit_windup()` when it expires. That function calls `_execute_weapon_hit()`, which applies ordinary hits immediately or queues a delayed projectile for a weapon such as the Sentry’s Longbow. It then enters backswing and starts the weapon cooldown. [Windup](../scripts/engine/SimEngine.gd#L7572), [windup completion](../scripts/engine/SimEngine.gd#L4454), [hit resolution](../scripts/engine/SimEngine.gd#L7616)

`SimEngine._emit_weapon_fire()` records a shot and emits `weapon_attack` with the attacker, target, and weapon dictionaries. `RTSWorld3D._on_weapon_attack()` uses those dictionaries to choose a renderer. It checks that the attacker is visible and that at least one endpoint is near the view. The simulation also emits `projectile_fired`, a position-based event used for additional effects such as Chain Reaction. The examples below follow the detailed `weapon_attack` handler. [Shot signals](../scripts/engine/SimEngine.gd#L7707), [weapon effect dispatch](../scripts/RTSWorld3D.gd#L2731), [position-based effects](../scripts/RTSWorld3D.gd#L4245)

On a displayed frame, `RTSMain._process()` calls `RTSWorld3D.sync_3d_entities()`. This advances `anim_time`, reads the current attack state, updates the pose, and advances or retires active effects. A muzzle flash can expire in view time while the simulation is still at the same tick. A scheduled missile impacts on a specific simulation tick even if the renderer skips a frame. [Frame loop](../scripts/RTSMain.gd#L602), [entity sync](../scripts/RTSWorld3D.gd#L1391), [effect updates](../scripts/RTSWorld3D.gd#L2677)

## Swing a blade and draw its sweep

![Three captured Sunblade frames. It coils at tick 4, sweeps a cyan fan at tick 7, and returns to its resting pose after the fan fades. The target drops from 45 to 29 HP on the hit.](images/weapon-animation-sunblade.webp)

The Sunblade rig binds to named arm nodes when `RTSWorld3D._create_unit_node_3d()` creates the model. `RTSBladeMelee.bind()` records those limbs with the blade style, the next hand to use, and the last strike time. Its frame update reads the simulation’s windup timer. In the first part of windup it coils the model. Near the end, it starts the swing and reveals the leading edge of the trail. [Model and rig setup](../scripts/RTSWorld3D.gd#L2188), [blade binding](../scripts/RTSBladeMelee.gd#L25), [windup pose](../scripts/RTSBladeMelee.gd#L139)

1. **Commit a strike.** `_render_profiled_attack()` sees the `blade_rig` and calls `BladeMelee.strike()`. The rig records `strike_at`, alternates the hand for the next strike, and remembers the attack count. The renderer places a flash near the target’s edge.
2. **Sweep the arm and the fan together.** `BladeMelee.sync()` uses a shared `slash_u` to move the body and limbs and set the fan’s leading edge. `_sync_fan_mesh()` rebuilds a small `ImmediateMesh` from the head and tail of the visible arc. `_emit_fan_arc()` colors its inner bands and bright rim. The same slash progress makes the bright edge follow the blade through the swing.
3. **Recover.** The arm returns toward its resting pose, the trail narrows and fades, and the mesh hides. When a Sunblade uses the ladder’s two-hit weapon, the rig can show two sweeps during a single reported strike. The simulation uses the weapon’s hit count to apply damage.

The captured Sunblade was winding up at tick **4**. Its Light Blades resolved at tick **7**, reducing a Pioneer from **45 to 29 HP**. The last frame is the same simulation tick with the presentation advanced through recovery. Duskblades use the same fan builder with different style and limb bindings, while the Carapace Bulwark uses a paired mandible sweep. [Strike and hand order](../scripts/RTSBladeMelee.gd#L128), [profiled melee effects](../scripts/RTSWorld3D.gd#L2995), [fan mesh](../scripts/RTSBladeMelee.gd#L488), [hit count](../scripts/engine/SimEngine.gd#L7596)

## Flash the muzzle and trace a bullet path

![Three captured Rifleman frames showing the windup, a yellow muzzle flash and tracer, and the vanishing tracer. The Silo goes from 400 to 395 HP as the tracer appears.](images/weapon-animation-rifleman.webp)

The R-9 Carbine’s **ballistic** presentation profile calls for a node named `Muzzle`. `RTSAttackMotion.anchors()` finds it inside the model and folds the parent transforms into a model-relative offset. The Rifleman uses instanced model meshes, so the view caches that offset when it builds the model parts. At firing time, `_render_profiled_attack()` transforms the cached offset by the unit’s facing and adds its world position and terrain elevation. The far end is a point on the target’s model at its visual elevation. That keeps the shot attached to the barrel when the unit turns or fires uphill. [Rifleman profile](../config/attack-effects.json), [model socket](../scripts/RTSModels.gd#L2408), [anchor transforms](../scripts/RTSAttackMotion.gd#L8), [model cache](../scripts/RTSWorld3D.gd#L2109)

- **Muzzle flash.** `_spawn_burst()` places a short additive glow at the socket. For the ballistic profile its lifetime is **0.078 s**.
- **Tracer.** `_spawn_weapon_streak()` centers a thin mesh between the muzzle and target, aims the mesh along the line, and scales it to the distance. The standard ballistic trace lasts **0.062 s**. During that time the full length is drawn and its alpha fades.
- **Recoil and impact.** `AttackMotion.pose()` uses the recorded `attack_time` to kick back and ease toward rest. For the Rifleman the profile has a **0.025 s** kick point and **0.13 s** recovery. A separate burst shows the target impact.

The first hit resolves on tick **5**, from **400 to 395 HP** through the Silo’s armor. The tracer is already visible on that tick. It disappears when the view advances, while the target remains at 395 HP. To change damage or cadence, follow the weapon in [`RTSData.gd`](../scripts/engine/RTSData.gd). To move the tracer or change its silhouette, check the model socket and the presentation profile. [Ballistic branch](../scripts/RTSWorld3D.gd#L3034), [streak geometry](../scripts/RTSWorld3D.gd#L2944), [recoil pose](../scripts/RTSAttackMotion.gd#L24), [Rifleman weapon data](../scripts/engine/RTSData.gd)

## Draw a stream of fire that reads as area damage

![A Torchguard firing twin orange flame streaks through two lined-up Riflemen. Both lined-up units lose 12 HP, while the third Rifleman beside the line stays at full health.](images/weapon-animation-torchguard.webp)

`RTSWorld3D._on_weapon_attack()` sends the Torchguard to `_render_workshop_attack()`. It requests the model’s `attack` clip and finds `Muzzle_Flame_L` and `Muzzle_Flame_R`. Each socket creates a broad orange streak aimed toward the target, with a burst at the tip. The streaks last **0.23 s** and the tip bursts last **0.28 s**. The view draws a pulse for each weapon attack. At the standard weapon period of **1.4 s**, the streams clear before the next pulse. [Torchguard model](../scripts/RTSModels.gd#L2120), [flame effect](../scripts/RTSWorld3D.gd#L3148), [Twin Flame Jets data](../scripts/engine/RTSData.gd)

The damage uses the ground-plane geometry. After the primary hit, `SimEngine._apply_line_splash()` checks nearby units against a segment from the attacker toward the target. It reaches **8 map units** with a width of **1.15**, plus each candidate’s own radius. The helper skips the primary target so that unit does not take the secondary line hit as well. In the fixture, the front and rear Riflemen both fell from **45 to 33 HP** at tick **9**. The flanking Rifleman stayed at **45 HP**. Two visible nozzles are part of the presentation. The simulation decides the hit count and damage independently of the two rendered streaks. [Line-splash dispatch](../scripts/engine/SimEngine.gd#L7690), [line-splash geometry](../scripts/engine/SimEngine.gd#L7819)

## Give a projectile real flight time

![The Longbow Missile leaves a Sentry Turret at tick 7, flies toward the Needlewing at tick 18, and bursts on impact at tick 28. The target loses HP only at impact.](images/weapon-animation-sentry.webp)

`SimEngine._launch_sentry_volley()` computes flight ticks from distance, schedules each missile’s impact tick, and emits the launch with the flight count and tube order. `RTSWorld3D._render_sentry_volley()` builds the missile body and exhaust. `_update_sentry_missile()` follows a curved path toward the visible target using elapsed ticks, with fractional progress between ticks when the game is running. When the flight expires, the visual is removed. `SimEngine._step_sentry_missiles()` validates the target, applies the hit on its scheduled tick, and emits `sentry_missile_impact` for the impact burst. [Missile simulation](../scripts/engine/SimEngine.gd#L7735), [launch and curved flight](../scripts/RTSWorld3D.gd#L2848), [impact effect](../scripts/RTSWorld3D.gd#L3343)

In the captured match, the Needlewing has **90 HP** at launch on tick **7** and still has 90 at tick **18** in midflight. It reaches **78 HP** at tick **28**, when the impact burst appears.

| Other shapes you’ll see | Where they come from |
| --- | --- |
| **Cannon report and smoke** | The cannon profile layers a muzzle glow and a longer drifting smoke burst. The emplaced Howitzer has its own gun recoil and barrel path. |
| **Acid glob, lob, and glaive** | `_spawn_attack_projectile()` makes a visual projectile and `_update_fx()` moves it from the start to the end. Lob effects add an arc. For a normal profiled hit these are view-time flights emitted from the already-resolved attack. |
| **Energy beam and lightning** | The beam profile draws a thicker, longer-lived streak. `_spawn_archon_lightning()` divides the line into bent segments. Damage still follows the weapon’s simulation rules. |

The view caps active short-lived effects at **192**. It reuses pooled muzzle bursts and streak meshes, skips effects outside the camera margin, and checks fog visibility before drawing target-bound effects. These limits keep a large fight readable and cheaper to draw. [Profile dispatch](../scripts/RTSWorld3D.gd#L3033), [Howitzer recoil](../scripts/RTSWorld3D.gd#L3073), [projectile motion](../scripts/RTSWorld3D.gd#L2698), [effect pool](../scripts/RTSWorld3D.gd#L2600)

## Verify the animation and hit separately

The four image sequences use the game’s real scenes, a fixed camera, and small fixtures. The capture advanced the simulation and the view separately so the Rifleman’s tracer and the Sunblade fan could expire without advancing their hit tick. In your own fixture, log the simulation tick, target HP, and `weapon_attack` event. In the view, check the muzzle socket or blade rig and the effects created on that event. An impact burst without a second HP change is expected when the view is finishing a hit that was already resolved.

From [`games/robos-rts`](..), after importing the project, run the existing attack checks or use the showcase to watch the units in motion:

```sh
godot --headless --path . --script res://tests/test_blade_melee_sweeps.gd
godot --headless --path . --script res://tests/test_fire_movement.gd
godot --headless --path . --script res://tests/test_audio_sfx.gd
python record_combat_showcase.py --unit sunblade --unit rifleman --unit torchguard --foe skitterling --output combat-animation-clips
```

The showcase needs a graphical Godot build and FFmpeg. Set `GODOT_BIN` or pass `--godot` if the command is outside your path. In the blade tests, watch for left and right strikes, fan generation, and the trail clearing. In the fire-and-move test, compare a move issued before weapon impact with a move issued after it. The audio tests also check that a Sentry launch leaves HP alone and the impact changes it at the scheduled tick. [Blade tests](../tests/test_blade_melee_sweeps.gd), [fire-and-move tests](../tests/test_fire_movement.gd), [missile timing test](../tests/test_audio_sfx.gd#L120), [showcase recorder](../record_combat_showcase.py), [battlefield audio](10-battlefield-audio.md)

The [rendering-load case study](14-make-combat-look-and-sound-right.md#debug-a-busy-frame) includes before-and-after screenshots from a busy frame and shows how to diagnose a splash warning and health-bar pixel check.

### Lab — Change the Rifleman’s flash

In a practice branch, change the Rifleman profile’s `flash` from `0.28` to `0.40`. Run the same Rifleman-versus-Silo fixture before and after. The larger flash should originate at the same `Muzzle` anchor, and the tracer should get slightly wider because the ballistic branch scales its width from the same value. On the first hit, the Silo should still drop by 5 HP at tick 5. Restore the size, then turn the Rifleman toward a target on the opposite side. Check that the muzzle and tracer follow the new heading. [Rifleman lab setup](10-inside-a-rifleman-attack.md#lab--verify-exactly-when-the-rifleman-fires), [profile values](../config/attack-effects.json), [flash and tracer scaling](../scripts/RTSWorld3D.gd#L3034)
