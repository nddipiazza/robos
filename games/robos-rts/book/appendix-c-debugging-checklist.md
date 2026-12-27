# Appendix C — Debugging checklist

Start with one command, a named unit and a condition you can observe. Record the scenario, the seed, the unit’s tag, the clock driving the run and the first event that looks wrong. Compare that event with the expected state at the same point in a passing run.

| Symptom | Check first | Where to continue |
| --- | --- | --- |
| A right-click gives the wrong order | Selected tags, click position and target under the cursor. | [Follow a right-click](10-follow-a-right-click.md) |
| A route ends before the goal | Whether the grid reports a complete route and has the correct blockers and clearance. | [Starfall pathfinding case studies](08-pathfinding.md) |
| Two units stop in a narrow gap | Whether they have routes and desired velocities, and which displacement is rejected. | [Local steering time series](08-inside-local-steering.md) |
| A worker keeps returning without delivering | Cargo, drop-off tag, and the moment the player balance changes. | [Pioneer harvesting](09-inside-a-pioneer-harvest.md) |
| A placement fails or funds return unexpectedly | Site and tech checks, cost at acceptance, worker queue and cancellation path. | [Silo construction](09-inside-provision-silo-construction.md) |
| A trained unit never appears | Queue progress, reserved supply, completed structure and legal exit. | [Rifleman production](09-inside-rifleman-production.md) |
| A target loses HP at the wrong time | Windup and hit tick, or scheduled projectile impact. | [Combat presentation](14-make-combat-look-and-sound-right.md) |
| Combat sound cuts out | Fog visibility, distance from camera focus and world voice availability. | [Battlefield audio](10-battlefield-audio.md) |
| An AI order disappears | Decision cadence, visible intel, camera pending status and final unit order. | [Built-in AI](16-built-in-ai.md) |
| The host moves and the guest stalls | Host’s newest snapshot number versus guest’s last complete sequence, tick and target. | [Co-op networking](18-inside-co-op-networking.md) |
| A test passes headless but fails in a window | Whether it exercises the control, HUD or pixel that failed. | [End-to-end testing](19-end-to-end-tests-with-small-maps.md) |
| Play is jerky with healthy average FPS | During the same repeat, compare p95 frame time with simulation, world sync and HUD time. | [Live performance](20-real-time-and-performance.md) |

For a repair, save evidence from the failing run first. Make one change and repeat the same inputs. For a scene that changes over time, align captures by tick or state transition and keep the camera fixed. Leave the smallest useful fixture behind so someone can verify the fix after their next change.
