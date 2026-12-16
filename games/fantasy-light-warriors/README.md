# Fantasy: Light Warriors (WIP)

**Fantasy: Light Warriors (WIP)** (`games/fantasy-light-warriors`) is a clean-room 8-bit 4-hero party JRPG built in **Godot 4.3** from a declarative **RobOS Knowledge Graph**.

> **Work-in-Progress (Act I Playable & AI-Verified):** The current release covers **Act I: Coneria to the Temple of Fiends** (Milestones `01` through `12`, culminating in defeating Garland, rescuing Princess Sara, and building the North Bridge). All maps, sprites, shop interiors, and 8-bit chiptune tracks in `assets/` are 100% procedurally generated from semantic JSON data by [`tools/generate_clean_room_assets.py`](./tools/generate_clean_room_assets.py).

## Architecture & Highlights

- **Declarative KGraph & JSON Data (`data/`)**:
  - `data/maps/*.json`: 64x64 tile matrices, walkability flags, shop triggers, doors, stairs, NPC spawns, and treasure chest indices.
  - `.robos/kgraphs/` (`1,579` OSLC JSON-LD nodes across 11 packages) + `data/hero_classes.json`, `data/bestiary_stats.json`, `data/magic_catalog.json`, and `assets/generated/` (`50` AI-generated clean-room sprites, maps, and backdrops): Full 8-bit combat formulas, 12 hero classes, 64 spells, and 128 monster stat profiles.
  - `data/v1/milestones.json`: Ordered 12-milestone registry for Act I (`01-create-light-warriors` through `12-defeat-garland-1`).
- **Authentic 2-Step 8-Bit Shop Interiors (`scripts/FF1MapScene.gd`)**:
  - Stepping onto a shop doorway in Coneria transitions into a dedicated black-background shop sub-scene displaying the merchant behind a wooden counter, the shop header, item prices, the pointing glove cursor, the party's gold pouch, and the four Light Warriors.
- **In-Engine Autonomous AI & HTTP Control Bridge (`scripts/PlayGameBrain.gd`, `scripts/GameControlServer.gd`)**:
  - Exposes `GET /health`, `GET /api/v1/state`, `POST /api/v1/input`, and `POST /api/v1/command` on `127.0.0.1:8090` so external test harnesses and the **RobOS Game Playthrough** desktop app can drive or inspect the game in real time.
- **7 Isolated Headless Cucumber Suites (`tests/e2e/features/`)**:
  - `01_start_new_game_and_create_party.feature`
  - `02_smoke_maps_and_transitions.feature`
  - `03_npc_dialogues.feature`
  - `04_shops_and_inn.feature`
  - `05_treasure_chests.feature`
  - `06_random_encounters_and_boss.feature`
  - `07_checkpoint_kill_garland_1.feature`

## How to Play

Launch with `godot4 --path games/fantasy-light-warriors`, pick **NEW GAME**, and confirm your four Light Warriors.

| Key | Controller | Action |
|-----|------------|--------|
| Arrow keys (hold to keep walking) | D-pad or left stick (hold to keep walking) | Walk / move cursor |
| `Z`, `Enter`, `Space` | A / Cross | Confirm, talk, open chests, enter shops |
| `X` | B / Circle | Cancel / back |
| `C` | Start or Y / Triangle | Field menu: TALK, SEARCH, STATUS, ITEM, MAGIC |

The hero glides from tile to tile with a walking stride instead of jumping, and keeps walking while a direction is held. Doors, shops and encounters still trigger on the tile you step onto (`scripts/FF1MapScene.gd`, `WALK_TILES_PER_SEC`).

**Naming your warriors.** On the creation screen, ◄► picks a class and A moves on to the name. An on-screen keyboard opens with the cursor on END, so A keeps the suggested name. Move with the D-pad, A types the highlighted letter (the first letter replaces the suggestion), X or Y deletes, and Start finishes. With a keyboard, just type: Backspace deletes, Enter finishes, Escape goes back. B steps back one screen at a time: from a name to that warrior's class, from a class to the previous warrior, and from PARTY READY to warrior 4. Check it headless with `godot4 --headless --path games/fantasy-light-warriors --script res://tests/test_party_create.gd`.

**Controllers are plug and play.** Any pad in Godot's built-in SDL controller database (Xbox, PlayStation DualShock/DualSense, Switch Pro, 8BitDo, Logitech, most generic USB pads) works the moment it is plugged in, even mid-game; a notice at the top of the screen names it. Buttons go by position, so on a Nintendo layout "A" is the right face button. `scripts/GamepadSupport.gd` turns the left stick into a 4-way D-pad and repeats held directions; check it headless with `godot4 --headless --path games/fantasy-light-warriors --script res://tests/test_gamepad.gd`.

- **Battles**: random encounters on the overworld and in the Temple of Fiends. Each living warrior picks FIGHT, MAGIC, ITEM or RUN, then the round plays out in agility order. Victory splits EXP and gold across the living party; warriors level up with their class's stat growth. Bosses (Garland) cannot be fled.
- **Battle scene**: the four Light Warriors stand on the right of a backdrop that matches the area (temple, town, castle, forest, sky). The acting warrior steps forward and lunges; the target shakes and flashes; damage, heals and "Miss" float up; spells add colored bursts (FIRE, LIT, CURE, SLEP and more) and slain enemies fade out. The party hops on victory and runs off screen on escape. Animations never hold up input, so fast play and the e2e tests are not slowed down.
- **Battle audio**: the battle theme loops for the fight, then a victory or defeat sting plays and the area's music resumes where it left off. The 18 sound effects in `assets/sfx/` (battle start/win/escape/defeat, hits, misses, hurt, enemy death, each spell, item, menu cursor) are 8-bit style and generated from code that Google Antigravity (`agy`, Gemini) wrote: regenerate them with `python3 games/fantasy-light-warriors/tools/generate_battle_sfx.py games/fantasy-light-warriors/assets/sfx` (needs numpy).
- **Shops** (Coneria): weapon, armor, white magic, black magic and item shops use **Buy → item → who** (equipment is equipped on the chosen warrior and the old piece goes to the pack; spells are learned by eligible classes). **Sell** returns half price. The **Inn** (30G) fully restores the party and **saves the game**; the **Clinic** revives fallen warriors.
- **Field MAGIC / ITEM**: cast CURE outside battle, drink HEAL Potions, or use TENT/CABIN on the overworld (both also save).
- **Game over**: a wiped party returns to the last inn save (or to Coneria with half gold if you never saved). **CONTINUE** on the title screen resumes the last save.
- Checkpoint: Coneria gear and spells are enough to beat Garland at level 1–2, but a few overworld fights make it comfortable.

## Quick Start

```bash
# 1. Regenerate 100% clean-room maps, sprites, shop counters, and chiptune MP3s
python3 games/fantasy-light-warriors/tools/generate_clean_room_assets.py

# Redraw only the 5 Act I maps. tools/ff1_map_art.py paints each cell from its
# FF1 tile ID (walls, rooms, thrones, shop signs, doors, chests, stairs), so the
# picture lines up with the collision grid.
python3 games/fantasy-light-warriors/tools/generate_clean_room_assets.py --maps-only

# 2. Launch Fantasy: Light Warriors interactively in Godot 4
godot4 --path games/fantasy-light-warriors

# 3. Run the 7 isolated headless Cucumber E2E test suites (under Xvfb :98)
cd games/fantasy-light-warriors && behave tests/e2e/features/

# 4. Run the 12-milestone stepped AI playthrough (records per-milestone MP4 + JSON checkpoints)
python3 games/fantasy-light-warriors/tests/e2e/play_full_game.py --stepped

# 5. Open the RobOS Game Playthrough viewer pointed at Fantasy: Light Warriors
npx electron packages/game-playthrough --no-sandbox --game-dir games/fantasy-light-warriors
```
