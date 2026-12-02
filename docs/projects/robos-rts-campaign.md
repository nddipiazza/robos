---
title: Starfall Command campaign reference
layout: default
parent: Projects
permalink: /projects/robos-rts-campaign/
description: Branches, objectives, source measurements and reproducible checks for the full campaign catalog.
---

# Ashfall Signal campaign reference

The campaign catalog contains 29 operations, including both alternatives at each fork and the secret laboratory. A single campaign route does not require all 29. Begin or Continue enters the staging rooms; choose an available operation from the cantina job board or ship's bridge. Completed missions remain available for replay. Credits buy permanent refits in the armory, while the two research tracks spend recovered samples in the laboratory.

The original fourteen operations remain in place. The following fifteen complete the mission counterparts from Wings of Liberty using Starfall names, models and combat systems.

| Starfall operation | Reference mission | Play objective and optional tasks |
| --- | --- | --- |
| Cinder Haven | Haven's Fall | Destroy the initial three infestation centers and any settlements that become infected. Intercept infection carriers. |
| Colossus Run | Engine of Destruction | Support an autonomous prototype through five enemy bases. It pauses for repairs between bases. Destroy the experimental skyship and collect samples. |
| Airwave Coup | Media Blitz | Use a five-minute surprise assault, then hold three broadcast towers while they transmit. Destroy the isolated science facility and physically recover its secret documents. |
| Beneath the Glass | Piercing the Shroud | Destroy the laboratory core, then escape the pursuing experiment. Recover four relic samples and kill the optional behemoth. |
| Echoes in Stone | Whispers of Doom | Guide cloaked Seer Neral through three shrines and reach extraction. Use Blink and Prismatic Prison; recruit the scripted skirmisher reinforcements and destroy optional nests. |
| False Sanctuary | A Sinister Turn | Build a Concord force and free three imprisoned keepers while a revenant repeatedly returns. Recover abandoned sanctuaries. |
| Memory of the Swarm | Echoes of the Future | Reclaim the abandoned base and escort Neral to four tendrils. Activate dormant gates. |
| Last Light | In Utter Darkness | Meet the difficulty's kill quota before the last defenders fall. Protect the archive for 25 game minutes as an optional objective. |
| Broken Archive | The Moebius Factor | Destroy three data cores before the Matriarch reaches them. Use transports to cross the flooded city and rescue stranded crews. |
| Fireline | Supernova | Move the base and army ahead of an advancing fire front to recover the relic. Collect four relics before they burn. |
| Rift of Silence | Maw of the Void | Break distortion-field generators and destroy the relic vault. Free captive Concord fighters. |
| Cinderfall Landing | Gates of Hell | Rescue timed landing parties and destroy the three siege tunnels surrounding Marshal Arden. Ten drops use the source mission's schedule. |
| Into the Deep | Belly of the Beast | Protect two seismic charges through 150-second holdouts, then defeat the tunnel Matriarch and place the last charge. Rescue stranded troops. Fallen specialists can be revived by nearby survivors; all four incapacitated means defeat. |
| Skybreaker | Shatter the Sky | Destroy four cooling towers and evacuate each platform before its physical collapse. An optional Sky Devourer appears after two platforms fall. |
| The Last Charge | All In | Defend the charging relic for 30 game minutes. Use Nova, with its 210-second recharge, against escalating ground, tunnel or air attacks and Matriarch assaults. |

## Branches and progression

These operations extend the existing mission graph rather than replacing it with a numbered list:

- Cinder Haven follows Ashfall Quarantine as the colony route's other operation.
- Colossus Run follows Iron Intercept and requires eight completed operations. Airwave Coup follows it; recovering the secret documents unlocks Beneath the Glass.
- Vaultbreaker opens Echoes in Stone. The four prophecy operations follow one another and use a Concord roster rather than the Meridian economy.
- Broken Archive follows Vaultbreaker once eleven operations are complete. Fireline requires Broken Archive and fourteen completions; Rift of Silence follows Fireline.
- Cinderfall Landing follows Rift of Silence after eighteen completions. Either Into the Deep or Skybreaker opens The Last Charge. Replaying the other preparation updates the remaining finale threat.

Mission IDs and the first fourteen catalog indices are preserved for existing save files. Secret-document discovery and the selected finale threat are saved with campaign progression. Starting a new campaign clears those fields along with credits, research and refits.

## Map measurements and presentation

`tools/import_remaining_campaign.py` converts measurements from a local installation into Starfall scenarios and terrain. It reads map bounds, placed-object positions, cliff levels, vertex heights, ramps and painted pathing. The original artwork and mission scripts are not distributed.

The fifteen new maps use a consistent 1.75 horizontal conversion. Height meshes and movement cells are generated together. Building pads allow Starfall's actual footprints; mineral and gas locations retain their source positions unless a small collision correction is necessary. Scripted laboratory and tunnel chamber handoffs use their source coordinates. These are gameplay adaptations using Starfall's models and combat engine, rather than a claim of identical rendering or ladder balance.

The source scripts also provide the five-minute surprise phase, local Blink-landing vision, specialist revival, landing-party timings, platform evacuation regions, fire-front speeds, last-stand quotas and finale timing. Placed defenders retain the source editor's per-difficulty Active flags; a Hard-only defender is not spawned on Normal. Wave composition and combat balance still require full mission playtesting.

The new operations use the existing unit models, SFX and voice banks. Their new briefing and event dialogue is delivered as text transmissions; bespoke narrated cinematics are not included in this import.

The four ship areas follow the campaign's intermission structure: [Blizzard's Hyperion tour](https://news.blizzard.com/en-gb/article/9977449/poll-hyperion-tour), [armory upgrades](https://news.blizzard.com/en-gb/article/9988051/lets-show-em-what-we-got) and [laboratory research](https://news.blizzard.com/en-us/article/702411/a-little-research). Blizzard also describes the four-specialist dungeon mission in its [Tychus design article](https://news.blizzard.com/en-us/article/22316743/co-op-commander-preview-tychus).

## Reproducible checks

Run these from `games/robos-rts`, using a Godot 4.3 executable. Set `RTS_WEB_SERVICE_PORT` to an unused port when running checks concurrently.

```sh
godot --headless --path . --script res://tests/test_remaining_campaign.gd
godot --headless --path . --script res://tests/test_remaining_campaign_rules.gd
godot --headless --path . --script res://tests/test_remaining_campaign_routes.gd
godot --headless --path . --script res://tests/test_campaign_staging.gd
godot --headless --path . --script res://tests/test_campaign_mercenaries.gd
godot --headless --path . --script res://tests/test_jukebox.gd
godot --headless --path . --script res://tests/e2e/test_campaign_placement.gd
godot --headless --path . --script res://tests/e2e/test_remaining_campaign_placement.gd
```

The peaceful placement tests explicitly supply a construction budget and suppress attacks. Trigger tests arrange small fixtures to verify transitions, revival, defeat, research and cooldown rules. Neither is a claim that a whole mission was won.

`tests/e2e/play_full_campaign.gd` progresses through a separate saved campaign using paid production and real combat, interacting with staging rooms between wins. Set `RTS_CAMPAIGN_PROGRESS_PATH` to an isolated profile, then pass a JSON report path after `--`. `play_remaining_campaign.gd` accepts a one-based catalog index and a report path for an individual Normal attempt. These playthroughs do not grant resources or force victory. A report passes only after actual mission victory.

For a rendered inspection, `tests/e2e/check_remaining_campaign_visuals.gd` captures every new starting position at the normal gameplay camera height. Reports and screenshots stay in the ignored `tests/e2e/reports` directory.

Mercenary charters unlock from completed mission identities, so choosing a different branch does not grant later companies early. The cantina marks unavailable charters **Locked** and explains the required operation. This follows the unlock → hire with campaign credits → deploy from a Contract Post pattern described by [Blizzard's mercenary guide](https://news.blizzard.com/en-gb/article/9993734/guns-for-hire).

| Company | Unlock requirement |
| --- | --- |
| Bracken Roadwardens | Hold for Dawn; the charter is free |
| Ashfall Hellhounds | The Last Road |
| Vesper Ironbacks | The Shattered Shrine |
| Tarsus Rail Raiders | Iron Intercept |
| Deadfall Siege Battery | Vaultbreaker |
| Duskwing Squadron | Sanctuary Skies or Cinder Haven |

Charters persist in the campaign save and charge credits once. In-mission deployments charge crystal, aether and supply, have an opening cooldown, and share each company's cooldown and squad limit across all Contract Posts. New Campaign clears the charters. `test_campaign_mercenaries.gd` checks branch locks, purchases, deployment costs and limits; `tests/e2e/test_campaign_audio_ui.gd` renders the locked roster and jukebox lyrics panel.
