# Appendix A — Where to make a change

Start with what you see in the game. Pick the layer that owns the outcome, then inspect the named function with one unit selected. [Chapter 9](09-how-starfall-fits-together.md) shows how the layers connect.

| I want to change… | Start here | Watch for |
| --- | --- | --- |
| A unit’s price, speed or weapon | [`config/units.json`](../config/units.json) unit and weapon definitions | Some scenarios and upgrades override defaults. |
| Selection or right-click behavior | [`RTSMain.gd`](../scripts/RTSMain.gd), `_unhandled_input()` and `_issue_smart_right_click()` | The ground coordinate, selected tags and command chosen for the hit target. |
| A camera pan or mouse-to-ground projection | [`RTSWorld3D.gd`](../scripts/RTSWorld3D.gd), `get_focus()` and `screen_to_world()` | Camera ground focus and terrain height. |
| A route around obstacles | [`SimEngine.gd`](../scripts/engine/SimEngine.gd), `_rebuild_astar_grid()` and `_prepare_path()` | Grid clearance, partial paths and stale waypoints. |
| Units jamming or pushing | [`SimEngine.gd`](../scripts/engine/SimEngine.gd), `_apply_steering_and_push_resolution()` | Desired velocity versus position change and repeated replans. |
| A worker’s resource loop | [`SimEngine.gd`](../scripts/engine/SimEngine.gd), `_process_worker_harvest_order()` | Carrying, drop-off tag and balance change on delivery. |
| Shared yields, construction refunds, production limits, or power timings | [`config/simulation-tuning.json`](../config/simulation-tuning.json) | Run the SHACL check and relaunch the game with the updated catalog. |
| Paying for placement or cancelling a build | [`SimEngine.gd`](../scripts/engine/SimEngine.gd), `_can_build()`, `_issue_command_inner()`, and `_refund_pending_build()` | Acceptance, start, and cancellation are separate transitions. |
| Training, supply or a rally | [`SimEngine.gd`](../scripts/engine/SimEngine.gd), `_enqueue_unit_production()` and `_try_finish_production()` | Supply reservation, an open exit and the rally order. |
| A new command-card ability | [`config/abilities.json`](../config/abilities.json) ability metadata, [`SimEngine.gd`](../scripts/engine/SimEngine.gd) command validation, [`RTSMain.gd`](../scripts/RTSMain.gd) HUD binding | The display and the rule should agree on when the command is available. |
| An attack pose, muzzle or visual projectile | [`RTSWorld3D.gd`](../scripts/RTSWorld3D.gd), `_on_weapon_attack()` | Model anchor, active profile and whether a hit already occurred. |
| A weapon report or its loudness | [`config/audio.json`](../config/audio.json) cue values and [`RTSAudio.gd`](../scripts/RTSAudio.gd) spatial playback | Visibility, camera focus, zoom and burst limit. |
| A map edit or the data that gets saved | [`RTSMapDocument.gd`](../scripts/editor/RTSMapDocument.gd), `load_scenario()` and `to_scenario()` | Preserve the mission and terrain fields owned by other systems. |
| Skirmish opening or ally tactics | [`RTSSkirmishAI.gd`](../scripts/engine/RTSSkirmishAI.gd), `step_player()` or `step_coop_partner()` | The enabled seat directive, clock cadence, camera and intel. |
| Co-op wave or win condition | [`config/lantern-vault-waves.json`](../config/lantern-vault-waves.json) wave schedule and [`RTSCoopMission.gd`](../scripts/engine/RTSCoopMission.gd) objective rules | Schedule cursor, lane entry and temple HP. |
| A rejected guest order or skipped state update | [`RTSCoopSession.gd`](../scripts/RTSCoopSession.gd), `_apply_order()` and `_apply_snapshot()` | Assigned seat, run ID, sequence and blend target. |

The simulation and definitions are under [scripts/engine](../scripts/engine/). The scene and audio scripts are under [scripts](../scripts/). Map authoring is under [scripts/editor](../scripts/editor/). For a reproduce-and-fix workflow, go to [Appendix C](appendix-c-debugging-checklist.md).
