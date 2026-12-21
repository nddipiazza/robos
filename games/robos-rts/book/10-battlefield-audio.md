# How the battlefield sounds

Pan toward a firefight and the reports get louder. Pan past it and they recede. The firing unit can stand still the whole time. Starfall measures distance from the point the camera is looking at on the battlefield, so moving your attention changes what you hear.

## Listen to one Rifleman

![A blue Rifleman fires at a red Provision Silo in the rendered capture.](images/audio-rifle-capture.png)

Play the clips at the same volume. Both are recordings from the game’s audio mixer of one Rifleman firing at the same Silo. The camera height stays at 95 map units. For the second shot the camera is centered on the Rifleman. Music and unit dialogue were disabled during capture to isolate the rifle report.

| Camera focus | Horizontal distance from the Rifleman | Distance and zoom adjustment | Peak in the captured mix |
| --- | ---: | ---: | ---: |
| [Distant shot](images/audio-rifle-distant.wav) | 96 map units | −11.75 dB | −33.5 dBFS |
| [Centered shot](images/audio-rifle-near.wav) | 0 map units | −1.67 dB | −23.4 dBFS |

That one camera pan raises the recorded peak by about 10 dB. The recorder adds the same headroom to both clips, and each clip keeps its recorded gain.

## Where the gain comes from

`RTSAudio._compute_spatial_db()` reads the camera’s ground focus from `RTSWorld3D.get_focus()` and its zoom from `cam_height`. The `AudioStreamPlayer` receives the result as `volume_db` when the shot starts. Godot mixes the stream into the `SFX` bus. Every subsequent shot uses the camera position at the time it starts. [Camera focus and zoom](../scripts/RTSWorld3D.gd#L295), [spatial gain](../scripts/RTSAudio.gd#L903), [bus layout](../default_bus_layout.tres)

1. **Find the audible radius.** The game uses the larger of 68 map units and `cam_height * 1.35`. At height 95 the radius is 128.25. A visible sound can start while its source is outside the camera frame. Beyond the radius, the game drops the sound.
2. **Apply distance falloff.** Within the radius, the adjustment is `-18.0 * pow(distance / radius, 2.0)`. At half the radius it costs 4.5 dB. At the edge it costs 18 dB. The squared ratio keeps small pans near the focus fairly steady and makes distance matter more as you move away.
3. **Apply zoom falloff.** The adjustment is `-6.0 * clampf((cam_height - 45.0) / 180.0, 0.0, 1.0)`. Zooming out makes a centered shot quieter and widens the audible radius. Zooming in toward a fight tightens that radius, so a fight off to the side can become quieter even as the fight in the center becomes louder.

`play_at()` adds the clip’s catalog gain, any event offset, and −7 dB of headroom, then clamps the sum between −60 and 0 dB. For the centered rifle shot the player’s gain is roughly −10.67 dB before the bus controls and recording headroom. [Rifle gain](../scripts/RTSAudio.gd#L258), [world mix](../scripts/RTSAudio.gd#L838), [mix recorder](../scripts/RTSAudio.gd#L549)

## Follow the shot through GDScript

| Order | Function | What happens |
| --- | --- | --- |
| 1 | `SimEngine._emit_weapon_fire()` | The simulation emits `weapon_attack` with the attacker, target, and weapon data. It also emits `projectile_fired` for presentation. |
| 2 | `RTSAudio._on_weapon_attack()` → `get_weapon_sfx()` | The handler checks whether the local player can see the Rifleman, resolves the weapon’s sound to `rifle_fire`, and calls `play_at()` at the Rifleman’s position. Weapons with separate impact cues can also play audio at the target. |
| 3 | `RTSAudio.play_at()` → `_compute_spatial_db()` | The audio manager checks fog visibility at the sound’s position, calculates the distance and zoom adjustment, and drops the event if it falls beyond the audible radius. Then it checks the cue’s cooldown. |
| 4 | `RTSAudio._pick_world_stream()` → `_acquire_world_player()` → `AudioStreamPlayer.play()` | The audio manager chooses a stream, checks the burst budget, acquires a free world player, and applies gain and small pitch variation for this shot. |

A second handler, `_on_projectile_fired()`, skips a projectile signal from the same tick and position as the weapon report. This keeps one shot from sounding twice. The built-in limit is six simultaneous world players, with at most three new world sounds per 100 ms window when actual audio output is enabled. Look at these limits when many units fire together and reports start dropping. [Weapon fire signals](../scripts/engine/SimEngine.gd#L7677), [audio listeners](../scripts/RTSAudio.gd#L515), [combat handlers](../scripts/RTSAudio.gd#L983), [world player pool](../scripts/RTSAudio.gd#L934)

## Keep the player's cues intelligible

| What you hear | Where it goes |
| --- | --- |
| Gunfire, hits, and other sounds at a map location | `play_at()` uses the position, camera focus, and fog visibility. |
| Selection clicks, command confirmations, and alerts such as **Under attack** | `play_ui()` uses its own player pool and has no distance falloff. A base can alert you while you’re panning somewhere else. |
| Unit acknowledgments | `play_unit_dialogue()` uses a dedicated voice player with a fixed playback gain. Auto-attack barks still check whether the attacker is within audible range before starting. |
| Music | `RTSMusic` uses the `Music` bus. Its frame loop lowers music gain while unit or campaign speech is playing and restores it after the voice finishes. |

[UI effects and unit voices](../scripts/RTSAudio.gd#L728), [under-attack alert](../scripts/RTSMain.gd#L363), [music ducking](../scripts/RTSMusic.gd#L135)

## Try it in game and in the debugger

1. In a rendered skirmish, send a Rifleman to attack a structure you can still see. Pan away from the Rifleman at a fixed zoom, then back toward it. Listen for the next shot after each pan.
2. Keep the camera centered on the Rifleman and zoom out. Select a unit and compare the selection click against the next shot. The selection cue keeps its level while the world shot changes.
3. Set a breakpoint in `RTSAudio._compute_spatial_db()`. Inspect `focus`, `world_pos`, and `cam_h`. Step through to `player.volume_db` in `play_at()` to separate camera falloff from cue gain, headroom, and the bus settings.

From `games/robos-rts`, run the existing sound regression suite after importing the project:

```powershell
godot --headless --path . --script res://tests/test_audio_sfx.gd
```

The automated suite checks WAV assets, combat cues, impact timing, and the burst budget. Use the rendered exercise to check what the mix actually sounds like. [Sound regression suite](../tests/test_audio_sfx.gd), [Rifleman combat walkthrough](10-inside-a-rifleman-attack.md)
