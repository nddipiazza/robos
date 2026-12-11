---
title: Starfall Command campaign reference
layout: default
parent: Projects
permalink: /projects/robos-rts-campaign/
description: Interactive cutscene flow tree with all 19 YouTube videos, decision branches, 29-mission objectives, mercenary charters, and reproducible checks for Ashfall Signal.
---

# Ashfall Signal campaign & cutscene flow tree

The **Ashfall Signal** single-player campaign contains **29 operations** across five sector arcs, **3 permanent narrative & tactical forks**, a four-deck flagship hub (*MSV Starfall*), and **19 real-time 3D voiced cutscenes** wired into the in-game **Play Decision Tree** (`RTSDecisionTreeConsole.gd`). You can also explore the interactive video player directly on [rowbose.com/games/starfall-command/](/games/starfall-command/#decision-tree) and [Starfall Command Documentation](/games/starfall-command/docs/#flow-tree).

## Campaign Cutscene & Play Decision Flow Tree

Click any node in the flow tree below (or use the complete directory table directly beneath it) to open its 1920×1080 YouTube cutscene video:

```mermaid
flowchart TD
  C01["01 · Opening I: The Deal<br/>(Blackgate Suit-Up · 0:52)"] --> C02["02 · Opening II: Public Enemy<br/>(Vesper Saloon · 0:41)"]
  C02 --> C03["03 · Act I: Old Times<br/>(After Cut the Signal · 0:24)"]
  C03 --> C04["04 · Act II: Escape Dawn Reach<br/>(Board MSV Starfall · 0:33)"]

  C04 --> C05{"⚡ 05 · CHOICE I: HAVEN<br/>Fate of Haven Dilemma (0:26)"}
  C04 --> C08["08 · Prophecy I: Neral's Warning<br/>(After Vaultbreaker · 0:27)"]

  C05 -->|Path A · Sanctuary Skies| C06["06 · Outcome A: A Good Man<br/>(Haven Saved · 0:17)"]
  C05 -->|Path B · Cinder Haven| C07["07 · Outcome B: Haven's Fall<br/>(Lab 01 Infested · 0:18)"]

  C06 --> C09{"⚡ 09 · CHOICE II: COVERT<br/>Ghost vs. Specter (0:24)"}
  C07 --> C09

  C09 -->|Path A · Glass Knife| C10["10 · Outcome A: Phantom Strike<br/>(Agent Voss · 0:16)"]
  C09 -->|Path B · Blackgate Breakout| C11["11 · Outcome B: A Better Tomorrow<br/>(Warden Kael · 0:18)"]

  C08 --> C12["12 · Prophecy II: Echoes of Eternity<br/>(After Last Light 4/4 · 0:20)"]

  C10 --> C13["13 · Rebellion: Truth on the Airwaves<br/>(After Airwave Coup · 0:18)"]
  C11 --> C13

  C12 --> C14["14 · Stage 6: Cantina Bar Fight & Arden Pact<br/>(After Rift of Silence · 0:32)"]
  C13 --> C14

  C13 --> C15{"⚡ 15 · CHOICE III: CINDERFALL<br/>Gates of Hell Vector (0:21)"}
  C14 --> C15

  C15 -->|Path A · Into the Deep| C16["16 · Outcome A: Fire in the Belly<br/>(Flood Tunnels · 0:09)"]
  C15 -->|Path B · Skybreaker| C17["17 · Outcome B: Shattered Skies<br/>(Shatter Platforms · 0:09)"]

  C16 --> C18["18 · Finale I: Fire and Fury<br/>(Op 29 Trench Speech · 0:27)"]
  C17 --> C18
  C18 --> C19["19 · Finale II: The Showdown & Sunrise<br/>(Relic Nova & Cinderfall Dawn · 0:24)"]

  click C01 "https://www.youtube.com/watch?v=Euw8UcExaQM" _blank
  click C02 "https://www.youtube.com/watch?v=kjfUX5ndS2Y" _blank
  click C03 "https://www.youtube.com/watch?v=cdKZqZd4yhE" _blank
  click C04 "https://www.youtube.com/watch?v=fJfslgNxXuc" _blank
  click C05 "https://www.youtube.com/watch?v=OcTxBuxamQs" _blank
  click C06 "https://www.youtube.com/watch?v=kIDkTsw_RXw" _blank
  click C07 "https://www.youtube.com/watch?v=7iAQ1QrPwa0" _blank
  click C08 "https://www.youtube.com/watch?v=U6H3quYIyoc" _blank
  click C09 "https://www.youtube.com/watch?v=qyFAKptaLuQ" _blank
  click C10 "https://www.youtube.com/watch?v=6IcPnpegkZ4" _blank
  click C11 "https://www.youtube.com/watch?v=HclizRsROJM" _blank
  click C12 "https://www.youtube.com/watch?v=uueM1hCkglM" _blank
  click C13 "https://www.youtube.com/watch?v=3SW0vLOtxwY" _blank
  click C14 "https://www.youtube.com/watch?v=TEw-VMEXN5Y" _blank
  click C15 "https://www.youtube.com/watch?v=vbS1V9h2scY" _blank
  click C16 "https://www.youtube.com/watch?v=LvPUqlQ1CHY" _blank
  click C17 "https://www.youtube.com/watch?v=fljmCsPNv78" _blank
  click C18 "https://www.youtube.com/watch?v=MpDdmAg4l2s" _blank
  click C19 "https://www.youtube.com/watch?v=bpiYvlNLgBE" _blank
```

### Complete Cutscene Video Links (01–19)

| # | Stage / Fork | Cutscene | Trigger / Operation | Campaign Consequence | YouTube Video |
| --- | --- | --- | --- | --- | --- |
| `01` | Opening I | **The Deal** (Blackgate Suit-Up) | New Campaign Start | Welds Corporal Trychus into Mk-IV penal armor and plants Morrow's kill-seal. | [▶ Watch (0:52)](https://www.youtube.com/watch?v=Euw8UcExaQM) |
| `02` | Opening II | **Public Enemy** (Vesper Saloon) | Chained after Opening I | FRN broadcasts Vale's warrant; launches *Cut the Signal*. | [▶ Watch (0:41)](https://www.youtube.com/watch?v=kjfUX5ndS2Y) |
| `03` | Act I | **Old Times** (Trychus Reunion) | Clear *Cut the Signal* | Opens White Ridge Aurelian Relic contract and base building. | [▶ Watch (0:24)](https://www.youtube.com/watch?v=cdKZqZd4yhE) |
| `04` | Act II | **Escape from Dawn Reach** | Clear *Hold for Dawn* | Boards *MSV Starfall* and unlocks Bridge, Armory, Cantina & Lab. | [▶ Watch (0:33)](https://www.youtube.com/watch?v=fJfslgNxXuc) |
| `05` | Choice I Dilemma | **Fate of the Haven Colonies** | Clear *Ashfall Quarantine* | Opens Choice Split I: *Sanctuary Skies* vs. *Cinder Haven*. | [▶ Watch (0:26)](https://www.youtube.com/watch?v=OcTxBuxamQs) |
| `06` | Choice I · Path A | **A Good Man** (Haven Saved) | Win *Sanctuary Skies* | Unlocks Kestrel Interceptor, Duskwing Charter & Sanctuary Banner. | [▶ Watch (0:17)](https://www.youtube.com/watch?v=kIDkTsw_RXw) |
| `07` | Choice I · Path B | **Haven's Fall** (Infested) | Win *Cinder Haven* | +125,000 Credits, Duskwing Charter & Purification Plaque; Lab 01 tragedy. | [▶ Watch (0:18)](https://www.youtube.com/watch?v=7iAQ1QrPwa0) |
| `08` | Prophecy I | **Shadow of Prophecy** (Neral) | Clear *Vaultbreaker* | Installs Memory Crystal in Lab 01; opens 4 Concord prophecy missions. | [▶ Watch (0:27)](https://www.youtube.com/watch?v=U6H3quYIyoc) |
| `09` | Choice II Dilemma | **Ghost vs. Specter** | Clear *Verdant Pressure* | Opens Choice Split II: *Glass Knife* (Voss) vs. *Blackgate Breakout* (Kael). | [▶ Watch (0:24)](https://www.youtube.com/watch?v=qyFAKptaLuQ) |
| `10` | Choice II · Path A | **Phantom Strike** (Agent Voss) | Win *Glass Knife* | Spawns Cloaked Shade Gear in Armory & Combat Knife Trophy in Cantina. | [▶ Watch (0:16)](https://www.youtube.com/watch?v=6IcPnpegkZ4) |
| `11` | Choice II · Path B | **A Better Tomorrow** (Warden Kael) | Win *Blackgate Breakout* | Spawns Psionic Specter Rig in Armory & Blackgate Sign in Cantina. | [▶ Watch (0:18)](https://www.youtube.com/watch?v=HclizRsROJM) |
| `12` | Prophecy II | **Echoes of Eternity** | Clear *Last Light* (4/4) | Completes Concord vision arc and locks in the five-shard Relic directive. | [▶ Watch (0:20)](https://www.youtube.com/watch?v=uueM1hCkglM) |
| `13` | Rebellion | **Truth on the Airwaves** | Clear *Airwave Coup* | Hijacks FRN Studio 01; secret documents unlock *Beneath the Glass*. | [▶ Watch (0:18)](https://www.youtube.com/watch?v=3SW0vLOtxwY) |
| `14` | Stage 6 · Flagship | **Cantina Bar Fight & Arden Pact** | Clear *Rift of Silence* | 50,000-volt jukebox brawl; seals Marshal Arden's Cinderfall invasion pact. | [▶ Watch (0:32)](https://www.youtube.com/watch?v=TEw-VMEXN5Y) |
| `15` | Choice III Dilemma | **Gates of Hell** (Cinderfall Vector) | Clear *Cinderfall Landing* | Opens Choice Split III: *Into the Deep* (Tunnels) vs. *Skybreaker* (Sky). | [▶ Watch (0:21)](https://www.youtube.com/watch?v=vbS1V9h2scY) |
| `16` | Choice III · Path A | **Fire in the Belly** | Win *Into the Deep* | **Finale Modifier**: Eliminates subterranean Brood worm ambushes in Op 29. | [▶ Watch (0:09)](https://www.youtube.com/watch?v=LvPUqlQ1CHY) |
| `17` | Choice III · Path B | **Shattered Skies** | Win *Skybreaker* | **Finale Modifier**: Eliminates heavy Brood air waves in Op 29. | [▶ Watch (0:09)](https://www.youtube.com/watch?v=fljmCsPNv78) |
| `18` | Finale I | **Fire and Fury** (Trench Speech) | Launch *The Last Charge* | Begins the 30-minute Aurelian Relic defense with 210s Nova discharges. | [▶ Watch (0:27)](https://www.youtube.com/watch?v=MpDdmAg4l2s) |
| `19` | Finale II | **The Showdown & Sunrise** | Win *The Last Charge* | Detonates Relic nova, breaks Morrow's penal seal, and completes campaign. | [▶ Watch (0:24)](https://www.youtube.com/watch?v=bpiYvlNLgBE) |

## Full 29-operation catalog

The campaign catalog contains 29 operations, including both alternatives at each fork and the secret laboratory (*Beneath the Glass*). A single campaign run requires 26–28 missions depending on optional branches, while completed missions and alternate forks remain open for replay from the Mission Archive or Play Decision Tree. Credits buy 48 permanent refits in Bay 07 Armory, while optional samples advance the two five-tier research tracks in the Science Deck Laboratory.

The first fourteen operations establish Vesper IV, the Colony evacuations, Frontier raids, and Covert ops; the fifteen operations below complete all colony, Directorate, prophecy, relic, and Cinderfall counterparts using Starfall names, models, and combat systems.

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

These operations form a directed acyclic mission graph governed by `RTSCampaign.gd` and visualized in `RTSDecisionTreeConsole.gd`:

- **Choice I (Haven):** *Cinder Haven* and *Sanctuary Skies* branch after *Ashfall Quarantine*.
- **Directorate & Secret Lab:** *Colossus Run* follows *Iron Intercept* and requires eight completed operations. *Airwave Coup* follows it; recovering the secret documents unlocks *Beneath the Glass*.
- **Choice II (Covert):** *Glass Knife* (Shade Agent Voss) and *Blackgate Breakout* (Warden Kael) branch after *Verdant Pressure*.
- **Prophecy Chain:** *Vaultbreaker* triggers Seer Neral's arrival and opens *Echoes in Stone* → *False Sanctuary* → *Memory of the Swarm* → *Last Light*, played with an Aurelian Concord roster.
- **Relic Vaults:** *Broken Archive* follows *Vaultbreaker* once eleven operations are complete. *Fireline* requires *Broken Archive* and fourteen completions; *Rift of Silence* follows *Fireline*.
- **Choice III (Cinderfall Finale):** *Cinderfall Landing* follows *Rift of Silence* after eighteen completions. Either *Into the Deep* or *Skybreaker* opens *The Last Charge*, and replaying the other preparation updates the remaining finale threat (`air` vs. `tunnels`).

Mission IDs and the first fourteen catalog indices are preserved for existing save files. Canonical branch selections, secret-document discovery, and the active finale threat persist in campaign progression. Starting a new campaign clears those fields along with credits, research, charters, and refits.

## Map measurements and presentation

`tools/import_remaining_campaign.py` converts measurements from a local installation into Starfall scenarios and terrain. It reads map bounds, placed-object positions, cliff levels, vertex heights, ramps and painted pathing. The original artwork and mission scripts are not distributed.

The fifteen adapted maps use a consistent 1.75 horizontal conversion. Height meshes and movement cells are generated together. Building pads allow Starfall's actual footprints; mineral and gas locations retain their source positions unless a small collision correction is necessary. Scripted laboratory and tunnel chamber handoffs use their source coordinates.

All 19 story, dilemma, and branch-outcome cutscenes in `RTSCutsceneData.gd` and `RTSCampaignStory3D.gd` render in real time at 1920×1080 with Qwen3-TTS character voices and procedural foley SFX. `tools/record_cutscenes.py` renders all 19 widescreen MP4s reproducibly outside the Git checkout.

The four ship areas follow the campaign's intermission structure: [Blizzard's Hyperion tour](https://news.blizzard.com/en-gb/article/9977449/poll-hyperion-tour), [armory upgrades](https://news.blizzard.com/en-gb/article/9988051/lets-show-em-what-we-got) and [laboratory research](https://news.blizzard.com/en-us/article/702411/a-little-research). Blizzard also describes the four-specialist dungeon mission in its [Tychus design article](https://news.blizzard.com/en-us/article/22316743/co-op-commander-preview-tychus).

## Reproducible checks & cutscene export

Run these from `games/robos-rts`, using a Godot 4.3 executable. Set `RTS_WEB_SERVICE_PORT` to an unused port when running checks concurrently.

```sh
godot --headless --path . --script res://tests/test_remaining_campaign.gd
godot --headless --path . --script res://tests/test_remaining_campaign_rules.gd
godot --headless --path . --script res://tests/test_remaining_campaign_routes.gd
godot --headless --path . --script res://tests/test_campaign_staging.gd
godot --headless --path . --script res://tests/test_campaign_mercenaries.gd
godot --headless --path . --script res://tests/test_hub_progression.gd
godot --headless --path . --script res://tests/test_jukebox.gd
godot --headless --path . --script res://tests/e2e/test_campaign_placement.gd
godot --headless --path . --script res://tests/e2e/test_remaining_campaign_placement.gd

# Render all 19 1920x1080 (16:9) campaign cutscenes to MP4 + WebP posters
python3 tools/record_cutscenes.py --output ~/.robos/development/walkthroughs/starfall-cutscenes
```

Mercenary charters unlock from completed mission identities, so choosing a different branch does not grant later companies early. The cantina marks unavailable charters **Locked** and explains the required operation, following the unlock → hire with campaign credits → deploy from a Contract Post pattern described by [Blizzard's mercenary guide](https://news.blizzard.com/en-gb/article/9993734/guns-for-hire).

| Company | Unlock requirement |
| --- | --- |
| Bracken Roadwardens | Hold for Dawn; the charter is free |
| Ashfall Hellhounds | The Last Road |
| Vesper Ironbacks | The Shattered Shrine |
| Tarsus Rail Raiders | Iron Intercept |
| Deadfall Siege Battery | Vaultbreaker |
| Duskwing Squadron | Sanctuary Skies or Cinder Haven |
