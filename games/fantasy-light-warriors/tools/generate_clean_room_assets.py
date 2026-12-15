#!/usr/bin/env python3
"""
Procedural Clean-Room Pixel Art & Chiptune Audio Generator for
RobOS Fantasy: Light Warriors (WIP) (`games/fantasy-light-warriors`).

Generates 100% original, copyright-free 8-bit assets directly from semantic
game data (`data/maps/*.json`, `data/bestiary_stats.json`, `data/hero_classes.json`):
  1. Five 1024x1024 (`64x64` tiles of `16x16` px) Act I maps:
     - `assets/maps/coneria.png`
     - `assets/maps/coneria_castle_1f.png`
     - `assets/maps/coneria_castle_2f.png`
     - `assets/maps/temple_of_fiends.png`
     - `assets/maps/overworld_coneria.png`
  2. 12 Hero Class battle (`32x48`) & 3-frame walk (`48x16`) sprite sheets:
     - `assets/sprites/classes/<slug>_battle.png`
     - `assets/sprites/classes/<slug>_walk.png`
  3. 28 NPC sprites (`assets/sprites/npcs/gfx_00.png`..`gfx_27.png` + `obj_to_gfx.json`)
  4. Enemy battle sprites (`assets/sprites/enemies/*.png`: `imp.png`, `garland.png`, etc.)
  5. Authentic 2-step 8-bit Shop interior counters & pointing glove cursor:
     - `assets/sprites/shops/weapon_counter.png`
     - `assets/sprites/shops/item_counter.png`
     - `assets/sprites/shops/hand_cursor.png`
  6. 14 Chiptune BGM & fanfare MP3 tracks (`assets/music/*.mp3`)
  7. Project `icon.svg`
"""

from __future__ import annotations

import json
import math
import shutil
import struct
import subprocess
import tempfile
import wave
from pathlib import Path
from PIL import Image, ImageDraw, ImageFont

ROOT = Path(__file__).resolve().parent.parent
DATA_DIR = ROOT / "data"
ASSETS_DIR = ROOT / "assets"


# ---------------------------------------------------------------------------
# 1. 64x64 ACT I MAPS (tile-ID renderer in ff1_map_art.py)
# ---------------------------------------------------------------------------

def generate_maps() -> None:
    """Render the Act I maps tile for tile from their FF1 tile IDs (see ff1_map_art.py)."""
    import sys
    sys.path.insert(0, str(Path(__file__).resolve().parent))
    from ff1_map_art import render_act1_maps

    render_act1_maps()


# ---------------------------------------------------------------------------
# 2. CLEAN-ROOM CLASS, NPC, ENEMY & SHOP SPRITE GENERATOR
# ---------------------------------------------------------------------------

CLASS_PALETTES: dict[str, tuple[tuple[int, int, int], tuple[int, int, int], tuple[int, int, int]]] = {
    "fighter": ((216, 52, 44), (244, 196, 148), (168, 178, 196)),
    "thief": ((56, 138, 218), (244, 196, 148), (92, 68, 44)),
    "black_belt": ((196, 118, 48), (244, 196, 148), (42, 42, 52)),
    "red_mage": ((208, 44, 68), (244, 196, 148), (242, 238, 248)),
    "white_mage": ((238, 238, 246), (244, 196, 148), (212, 48, 56)),
    "black_mage": ((48, 76, 196), (32, 28, 44), (228, 184, 52)),
    "knight": ((236, 76, 56), (244, 196, 148), (218, 226, 242)),
    "ninja": ((188, 44, 56), (244, 196, 148), (44, 48, 68)),
    "master": ((232, 164, 56), (244, 196, 148), (242, 242, 248)),
    "red_wizard": ((224, 52, 76), (244, 196, 148), (248, 216, 72)),
    "white_wizard": ((244, 244, 252), (244, 196, 148), (224, 56, 64)),
    "black_wizard": ((72, 96, 224), (44, 36, 62), (244, 198, 68)),
}


def _draw_char_16x16(
    tunic: tuple[int, int, int],
    skin: tuple[int, int, int],
    trim: tuple[int, int, int],
    facing: str = "down",
    hat: bool = False,
) -> Image.Image:
    im = Image.new("RGBA", (16, 16), (0, 0, 0, 0))
    d = ImageDraw.Draw(im)
    outline = (16, 16, 24, 255)
    # Head / Hat
    if hat:
        d.polygon([(2, 5), (8, 1), (14, 5)], fill=(*trim, 255), outline=outline)
    else:
        d.rectangle([4, 1, 11, 5], fill=(*tunic, 255), outline=outline)
    # Face
    d.rectangle([4, 4, 11, 8], fill=(*skin, 255), outline=outline)
    if facing == "down":
        im.putpixel((6, 6), outline)
        im.putpixel((9, 6), outline)
    elif facing == "side":
        im.putpixel((5, 6), outline)
    # Torso
    d.rectangle([3, 8, 12, 13], fill=(*tunic, 255), outline=outline)
    d.line([(4, 10), (11, 10)], fill=(*trim, 255))
    # Boots
    d.rectangle([4, 13, 7, 15], fill=outline)
    d.rectangle([8, 13, 11, 15], fill=outline)
    return im


def generate_class_and_npc_sprites() -> None:
    cls_dir = ASSETS_DIR / "sprites" / "classes"
    npc_dir = ASSETS_DIR / "sprites" / "npcs"
    cls_dir.mkdir(parents=True, exist_ok=True)
    npc_dir.mkdir(parents=True, exist_ok=True)

    for slug, (tunic, skin, trim) in CLASS_PALETTES.items():
        has_hat = "mage" in slug or "wizard" in slug
        f_down = _draw_char_16x16(tunic, skin, trim, "down", has_hat)
        f_up = _draw_char_16x16(tunic, skin, trim, "up", has_hat)
        f_side = _draw_char_16x16(tunic, skin, trim, "side", has_hat)

        walk = Image.new("RGBA", (48, 16), (0, 0, 0, 0))
        walk.paste(f_down, (0, 0))
        walk.paste(f_up, (16, 0))
        walk.paste(f_side, (32, 0))
        walk.save(cls_dir / f"{slug}_walk.png")

        # Prefer AI-generated clean-room sprite in assets/generated/class-sprite/ if present
        ai_spr = ASSETS_DIR / "generated" / "class-sprite" / f"class-sprite-{slug.replace("_", "-")}.png"
        if ai_spr.exists():
            ai_im = Image.open(ai_spr).convert("RGBA").resize((32, 48), Image.Resampling.NEAREST)
            ai_im.save(cls_dir / f"{slug}_battle.png")
        else:
            battle = Image.new("RGBA", (32, 48), (0, 0, 0, 0))
            scaled = f_side.resize((32, 32), Image.Resampling.NEAREST)
            battle.paste(scaled, (0, 10))
            bd = ImageDraw.Draw(battle)
            bd.rectangle([2, 4, 5, 24], fill=(224, 232, 246, 255), outline=(20, 20, 28, 255))
            battle.save(cls_dir / f"{slug}_battle.png")

    # 28 NPC sprites (gfx_00..gfx_27)
    npc_palettes = [
        ((196, 68, 56), (244, 196, 148), (236, 204, 68)),
        ((64, 142, 216), (244, 196, 148), (196, 208, 224)),
        ((72, 176, 92), (244, 196, 148), (218, 184, 72)),
        ((164, 82, 196), (244, 196, 148), (244, 218, 92)),
        ((224, 168, 48), (244, 196, 148), (248, 244, 220)),
        ((108, 118, 142), (244, 196, 148), (220, 64, 64)),
    ]
    for i in range(30):
        tunic, skin, trim = npc_palettes[i % len(npc_palettes)]
        spr = _draw_char_16x16(tunic, skin, trim, "down", hat=(i % 4 == 3))
        spr.save(npc_dir / f"gfx_{i:02d}.png")

    obj_map = {str(k): (k % 28) for k in range(216)}
    obj_map["2"] = 18   # Garland
    obj_map["3"] = 0    # Princess Sara
    obj_map["18"] = 4   # King of Coneria
    (npc_dir / "obj_to_gfx.json").write_text(json.dumps(obj_map, indent=2), encoding="utf-8")


def _draw_enemy_sprite(slug: str) -> Image.Image:
    is_boss = slug in ("garland", "bikke", "astos", "lich", "kary", "kraken", "tiamat", "chaos")
    sz = (64, 64) if is_boss else (48, 48)
    im = Image.new("RGBA", sz, (0, 0, 0, 0))
    d = ImageDraw.Draw(im)
    w, h = sz

    if slug == "garland":
        # Horned dark-plate knight with broadsword
        d.polygon([(14, 18), (8, 4), (22, 14)], fill=(218, 188, 68, 255), outline=(20, 16, 24, 255))
        d.polygon([(50, 18), (56, 4), (42, 14)], fill=(218, 188, 68, 255), outline=(20, 16, 24, 255))
        d.rectangle([20, 10, 44, 28], fill=(92, 64, 148, 255), outline=(20, 16, 24, 255))
        d.rectangle([24, 17, 29, 21], fill=(248, 64, 64, 255))
        d.rectangle([35, 17, 40, 21], fill=(248, 64, 64, 255))
        d.rectangle([14, 28, 50, 52], fill=(148, 44, 68, 255), outline=(20, 16, 24, 255))
        d.rectangle([6, 16, 12, 50], fill=(212, 220, 236, 255), outline=(20, 16, 24, 255))
        d.rectangle([18, 52, 28, 62], fill=(64, 52, 88, 255), outline=(20, 16, 24, 255))
        d.rectangle([36, 52, 46, 62], fill=(64, 52, 88, 255), outline=(20, 16, 24, 255))
    else:
        # Winged goblin / imp / monster silhouette
        body = (168, 88, 44, 255) if "imp" in slug else (92, 148, 72, 255)
        wing = (124, 52, 96, 255)
        d.polygon([(4, 16), (16, 22), (8, 36)], fill=wing, outline=(20, 16, 24, 255))
        d.polygon([(w - 4, 16), (w - 16, 22), (w - 8, 36)], fill=wing, outline=(20, 16, 24, 255))
        d.ellipse([14, 8, w - 14, h - 10], fill=body, outline=(20, 16, 24, 255))
        d.rectangle([19, 16, 22, 19], fill=(252, 224, 64, 255))
        d.rectangle([w - 22, 16, w - 19, 19], fill=(252, 224, 64, 255))
    return im


def generate_enemy_and_shop_sprites() -> None:
    en_dir = ASSETS_DIR / "sprites" / "enemies"
    sh_dir = ASSETS_DIR / "sprites" / "shops"
    en_dir.mkdir(parents=True, exist_ok=True)
    sh_dir.mkdir(parents=True, exist_ok=True)

    for slug in (
        "imp", "grimp", "wolf", "grwolf", "wrwolf", "frwolf", "iguana", "agx",
        "sauria", "giant", "frgiant", "rgiant", "sahag", "rsahag", "wzrd",
        "pirate", "kyzoku", "shark", "grshark", "bigeye", "bone", "rbone",
        "creep", "crawl", "hyena", "cerebus", "ogre", "grogre", "wzogre",
        "asp", "cobra", "seasnake", "scorp", "lobster", "bull", "zombull",
        "troll", "seatroll", "shadow", "image", "wraith", "ghost", "zombie",
        "ghoul", "geist", "specter", "worm", "sand_w", "lava_w", "eye",
        "phantom", "medusa", "grmedusa", "catman", "mancat", "pedede",
        "grpedede", "tiger", "saber_t", "vampire", "wzvamp", "gargoyle",
        "r_goyle", "earth", "fire", "frost_d", "red_d", "zombie_d", "scum",
        "muck", "ooze", "slime", "spider", "arachnid", "manticor", "sphinx",
        "r_ankylo", "ankylo", "mummy", "wzmummy", "coctrice", "perilisk",
        "wyvern", "wyrm", "tyro", "t_rex", "caribe", "rcaribe", "gator",
        "frgator", "ochu", "neochu", "hydra", "r_hydra", "guard", "sentry",
        "water", "air", "naga", "grnaga", "chimera", "jimera", "wizard",
        "sorcerer", "garland", "gas_d", "blue_d", "mudgol", "rockgol",
        "irongol", "badman", "evilman", "astos", "mage", "fighter", "madpony",
        "nitemare", "warmech", "lich", "lich2", "kary", "kary2", "kraken",
        "kraken2", "tiamat", "tiamat2", "bikke", "chaos",
    ):
        _draw_enemy_sprite(slug).save(en_dir / f"{slug}.png")

    # Shop counters (168x152)
    for fname, rack_col in (("weapon_counter.png", (196, 68, 56, 255)), ("item_counter.png", (64, 156, 112, 255))):
        im = Image.new("RGBA", (168, 152), (12, 16, 36, 255))
        d = ImageDraw.Draw(im)
        d.rectangle([4, 4, 163, 147], outline=(236, 240, 252, 255), width=2)
        # Back shelf displays
        for sx in (18, 66, 114):
            d.rectangle([sx, 16, sx + 34, 52], fill=rack_col, outline=(228, 196, 84, 255))
        # Merchant sprite behind counter
        clerk = _draw_char_16x16((72, 156, 92), (244, 196, 148), (236, 204, 68), "down").resize((48, 48), Image.Resampling.NEAREST)
        im.paste(clerk, (60, 44), clerk)
        # Wooden counter bar
        d.rectangle([12, 92, 155, 128], fill=(156, 96, 42, 255), outline=(244, 208, 124, 255), width=2)
        im.save(sh_dir / fname)

    # White pointing glove cursor (36x32)
    cur = Image.new("RGBA", (36, 32), (0, 0, 0, 0))
    cd = ImageDraw.Draw(cur)
    cd.rectangle([4, 8, 22, 24], fill=(248, 248, 252, 255), outline=(20, 20, 28, 255))
    cd.rectangle([20, 10, 33, 16], fill=(248, 248, 252, 255), outline=(20, 20, 28, 255))
    cur.save(sh_dir / "hand_cursor.png")


# ---------------------------------------------------------------------------
# 3. CHIPTUNE AUDIO SYNTHESIS (MP3) & ICON.SVG
# ---------------------------------------------------------------------------

def _synth_notes_to_wav(notes: list[tuple[float, float, str]], wav_path: Path, sample_rate: int = 22050) -> None:
    samples = bytearray()
    for freq, dur, wtype in notes:
        n_frames = max(1, int(sample_rate * dur))
        for i in range(n_frames):
            t = i / sample_rate
            env = min(1.0, i / 100.0) * max(0.0, 1.0 - (i / n_frames) * 0.35)
            if freq <= 0.0:
                val = 0.0
            elif wtype == "triangle":
                p = (freq * t) % 1.0
                val = (4.0 * p - 1.0 if p < 0.5 else 3.0 - 4.0 * p) * 0.34
            else:
                val = 0.30 if math.sin(2.0 * math.pi * freq * t) >= 0 else -0.30
            s16 = max(-32767, min(32767, int(val * env * 32767)))
            samples += struct.pack("<h", s16)

    with wave.open(str(wav_path), "wb") as wf:
        wf.setnchannels(1)
        wf.setsampwidth(2)
        wf.setframerate(sample_rate)
        wf.writeframes(bytes(samples))


def generate_music_and_icon() -> None:
    mus_dir = ASSETS_DIR / "music"
    mus_dir.mkdir(parents=True, exist_ok=True)

    C4, D4, E4, F4, G4, A4, B4 = 261.63, 293.66, 329.63, 349.23, 392.00, 440.00, 493.88
    C5, D5, E5, F5, G5 = 523.25, 587.33, 659.25, 698.46, 783.99

    tracks: dict[str, list[tuple[float, float, str]]] = {
        "1_-_the_prelude": [(C4, 0.14, "triangle"), (D4, 0.14, "triangle"), (E4, 0.14, "triangle"), (G4, 0.14, "triangle"), (C5, 0.14, "triangle"), (E5, 0.14, "triangle"), (C5, 0.14, "triangle"), (G4, 0.14, "triangle")] * 3,
        "2_-_opening_theme": [(C4, 0.25, "square"), (G4, 0.25, "square"), (C5, 0.45, "square"), (B4, 0.25, "square"), (A4, 0.25, "square"), (G4, 0.45, "square")] * 2,
        "3_-_cornelia_castle": [(F4, 0.25, "triangle"), (A4, 0.25, "triangle"), (C5, 0.4, "square"), (B4, 0.25, "square"), (G4, 0.4, "triangle")] * 2,
        "4_-_main_theme": [(E4, 0.25, "square"), (G4, 0.25, "square"), (A4, 0.4, "square"), (C5, 0.4, "square"), (B4, 0.3, "triangle"), (G4, 0.45, "triangle")] * 2,
        "5_-_temple_of_chaos": [(D4, 0.22, "triangle"), (F4, 0.22, "triangle"), (A4, 0.35, "square"), (G4, 0.22, "triangle"), (E4, 0.4, "triangle")] * 2,
        "7_-_town": [(G4, 0.25, "triangle"), (B4, 0.25, "triangle"), (D5, 0.35, "triangle"), (C5, 0.25, "triangle"), (B4, 0.4, "triangle")] * 2,
        "8_-_shop": [(C5, 0.18, "square"), (A4, 0.18, "square"), (F4, 0.18, "square"), (G4, 0.32, "square")] * 3,
        "11_-_dungeon": [(E4, 0.28, "triangle"), (F4, 0.28, "triangle"), (D4, 0.4, "triangle")] * 3,
        "12_-_menu_screen": [(A4, 0.2, "triangle"), (C5, 0.2, "triangle"), (E5, 0.35, "triangle")] * 3,
        "16_-_battle_scene": [(E4, 0.12, "square"), (G4, 0.12, "square"), (A4, 0.18, "square"), (B4, 0.12, "square"), (C5, 0.24, "square")] * 4,
        "17_-_victory": [(C5, 0.12, "square"), (C5, 0.12, "square"), (C5, 0.12, "square"), (C5, 0.35, "square"), (G4, 0.22, "square"), (A4, 0.22, "square"), (C5, 0.45, "square")],
        "19_-_dead_music": [(E4, 0.3, "triangle"), (D4, 0.3, "triangle"), (C4, 0.5, "triangle")],
        "20_-_save_music": [(C5, 0.15, "triangle"), (E5, 0.15, "triangle"), (G5, 0.35, "triangle")],
        "22_-_in_the_treasure_chest...": [(G4, 0.14, "square"), (B4, 0.14, "square"), (D5, 0.14, "square"), (G5, 0.35, "square")],
    }

    ffmpeg_bin = shutil.which("ffmpeg") or "/usr/bin/ffmpeg"
    with tempfile.TemporaryDirectory() as tmpdir:
        tmp = Path(tmpdir)
        for name, notes in tracks.items():
            wav_file = tmp / f"{name}.wav"
            mp3_file = mus_dir / f"{name}.mp3"
            _synth_notes_to_wav(notes, wav_file)
            subprocess.run(
                [ffmpeg_bin, "-y", "-loglevel", "error", "-i", str(wav_file), "-codec:a", "libmp3lame", "-qscale:a", "6", str(mp3_file)],
                check=True,
            )

    icon_svg = """<svg xmlns="http://www.w3.org/2000/svg" width="64" height="64" viewBox="0 0 64 64">
  <rect width="64" height="64" rx="12" fill="#0b1536"/>
  <polygon points="32,6 50,26 32,58 14,26" fill="#38bdf8" stroke="#facc15" stroke-width="3"/>
  <polygon points="32,6 42,26 32,58" fill="#0284c7" opacity="0.65"/>
  <circle cx="26" cy="22" r="3" fill="#ffffff"/>
</svg>
"""
    (ROOT / "icon.svg").write_text(icon_svg, encoding="utf-8")


def main() -> None:
    import sys

    if "--maps-only" in sys.argv[1:]:
        print("Rendering the 5 Act I maps from data/maps/*.json...")
        generate_maps()
        return
    print("[1/4] Generating 5 clean-room 64x64 pixel-art maps from data/maps/*.json...")
    generate_maps()
    print("[2/4] Generating 12 hero classes (walk + battle) and 28 NPC sprites...")
    generate_class_and_npc_sprites()
    print("[3/4] Generating 128 clean-room enemy sprites and 2-step shop counters...")
    generate_enemy_and_shop_sprites()
    print("[4/4] Synthesizing 14 clean-room 8-bit chiptune MP3 tracks & icon.svg...")
    generate_music_and_icon()
    print("Done! All assets in games/fantasy-light-warriors/assets/ are 100% clean-room.")


if __name__ == "__main__":
    main()
