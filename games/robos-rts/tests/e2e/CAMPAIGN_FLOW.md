# Campaign flow recordings

This suite tests the campaign shell separately from mission gameplay. Only a launched
mission's outcome is substituted: the test-only `CampaignFlowOutcome.gd` awards victory
and every authored optional objective. The normal campaign result handler saves it.
The runner then clicks Continue Campaign, visits the rooms, buys affordable unlocked
equipment and contracts, and chooses one research option per tier through real input.

The recordings are explicitly labeled **MISSIONS AUTO-COMPLETED**. They are not combat
proofs and do not replace the existing mission playthrough/placement/pathfinding suites.

Run one rendered, accelerated input check first:

```powershell
python tools/record_campaign_flow.py --godot C:/path/to/Godot.exe --fast
```

Record one readable pilot with music, voice, and UI SFX:

```powershell
python tools/record_campaign_flow.py --godot C:/path/to/Godot.exe --mask 0 --finale air
```

Outputs default to `~/.robos/development/walkthroughs/starfall-campaign-flow/pilot-<timestamp>/`:

- MP4 with H.264 video and AAC audio, plus the original MovieWriter capture.
- `index.html` with a chaptered player, `campaign-flow.vtt`, and `walkthrough.md`.
- `report.json`, isolated `campaign.cfg`, command invocation, engine and encoding logs.
- Screenshots of selected mission briefs, results, upgrades, and the final route state.

The runner refuses an existing test save or an output directory inside the checkout.
It does not edit the player's save, invoke Gemini/Antigravity, publish, commit, or upload.
Native rendering stays offscreen; MovieWriter captures frames and mixed game audio
independently of desktop visibility. Capture is 1280×720 at a fixed 30 FPS.

`--mask 0..15` selects each of the four research tiers (bits: Brood tier 1, Brood tier 2,
Concord tier 1, Concord tier 2). `--finale air` completes Into the Deep; `--finale tunnels`
completes Skybreaker. Thus 32 runs cover the four research decisions and both finale
states. Mission-order permutations are not separate endings. Both otherwise available
nonexclusive mission branches are visited; the unchosen finale-preparation mission is
omitted. Each route launches 28 missions. **Record and review one pilot before batching.**

Assertions cover fresh-start/room gating, mission availability, real scene transitions,
all bonus counters, exact credit/research rewards, idempotent result saves, upgrades
surviving deployment, purchase costs/persistence, exclusive research choices, completed
missions disappearing from active operations, and the selected final threat persisting.
