#!/usr/bin/env python3
"""
Clean-Room 16x16 Overworld / Town / Dungeon Pixel-Art Sprite Generator for
RobOS Fantasy: Light Warriors (`games/fantasy-light-warriors`).

Generates crisp 4-frame (64x16) directional sprite sheets:
  Frame 0 (x=0..15)  : Facing Down  (walk stride alternates via horizontal flip)
  Frame 1 (x=16..31) : Facing Up    (walk stride alternates via horizontal flip)
  Frame 2 (x=32..47) : Facing Left  — idle / stride A
  Frame 3 (x=48..63) : Facing Left  — walk stride B (extended foot & arm)

Outputs:
  - assets/sprites/classes/<slug>_walk.png   (12 Light Warrior classes)
  - assets/sprites/npcs/gfx_00.png..gfx_29.png (30 distinct FF1 NPC & dungeon sprites)
  - assets/sprites/npcs/obj_to_gfx.json      (accurate Act I objectId -> gfx mapping)
"""

from __future__ import annotations

import json
from pathlib import Path
from PIL import Image

RGBA = tuple[int, int, int, int]

# Shared base colors
T: RGBA = (0, 0, 0, 0)           # Transparent
K: RGBA = (18, 14, 24, 255)      # Crisp dark outline
W: RGBA = (248, 248, 252, 255)   # Pure white
G: RGBA = (192, 198, 214, 255)   # Light steel / silver
D: RGBA = (104, 112, 134, 255)   # Dark steel / slate
S: RGBA = (248, 206, 162, 255)   # Warm skin
s: RGBA = (214, 158, 112, 255)   # Shaded skin
E: RGBA = (24, 24, 36, 255)      # Eye dark
Y: RGBA = (252, 224, 72, 255)    # Bright gold / yellow
y: RGBA = (206, 154, 36, 255)    # Shaded gold / amber
B: RGBA = (72, 48, 32, 255)      # Dark leather / boots
b: RGBA = (132, 86, 48, 255)     # Medium brown leather


def _render_grid(rows: list[str], palette: dict[str, RGBA]) -> Image.Image:
    """Render a 16x16 character grid into an RGBA Image."""
    assert len(rows) == 16, f"Expected 16 rows, got {len(rows)}"
    im = Image.new("RGBA", (16, 16), T)
    px = im.load()
    for y_idx, row in enumerate(rows):
        assert len(row) == 16, f"Row {y_idx} has length {len(row)} != 16: {row!r}"
        for x_idx, ch in enumerate(row):
            if ch != ".":
                px[x_idx, y_idx] = palette[ch]
    return im


def _make_sheet(
    down: list[str],
    up: list[str],
    side_a: list[str],
    side_b: list[str],
    palette: dict[str, RGBA],
) -> Image.Image:
    """Assemble 4 16x16 frames into a 64x16 horizontal sprite sheet."""
    sheet = Image.new("RGBA", (64, 16), T)
    for idx, grid in enumerate((down, up, side_a, side_b)):
        sheet.paste(_render_grid(grid, palette), (idx * 16, 0))
    return sheet


def _base_pal(
    hair_hi: RGBA,
    hair_lo: RGBA,
    main_hi: RGBA,
    main_lo: RGBA,
    trim_hi: RGBA,
    trim_lo: RGBA,
    extra: dict[str, RGBA] | None = None,
) -> dict[str, RGBA]:
    p: dict[str, RGBA] = {
        "K": K, "W": W, "G": G, "D": D,
        "S": S, "s": s, "E": E,
        "Y": Y, "y": y, "B": B, "b": b,
        "H": hair_hi, "h": hair_lo,
        "M": main_hi, "m": main_lo,
        "A": trim_hi, "a": trim_lo,
    }
    if extra:
        p.update(extra)
    return p


# ===========================================================================
# 1. ARCHETYPE TEMPLATES (16x16 PIXEL ART GRIDS)
# ===========================================================================

# --- Armored Warrior / Spiky-Hair Hero (Fighter, Thief, Black Belt, Master) ---
HERO_SPIKY_DOWN = [
    ".....KKKKKK.....",
    "...KKHHHHHHKK...",
    "..KHHHhHHhHHHK..",
    "..KHHKHHHHKHHK..",
    "..KHKSSSSSSKHK..",
    "...KKSEssSEKK...",
    "...KSSSSSSSSK...",
    "..KKKMMMMMMKKK..",
    ".KAAKMAmmAMKAAK.",
    ".KmmKMMMMMMKmmK.",
    ".KSSKmmYYmmKSSK.",
    "..KKKMMMMMMKKK..",
    "...KmmK..KmmK...",
    "...KBBK..KBBK...",
    "...KbbK..KbbK...",
    "....KK....KK....",
]

HERO_SPIKY_UP = [
    ".....KKKKKK.....",
    "...KKHHHHHHKK...",
    "..KHHHhHHhHHHK..",
    "..KHHHHHHHHHHK..",
    "..KhhHHHHHHhhK..",
    "...KKhhhhhhKK...",
    "...KKhHHHHhKK...",
    "..KKKMMMMMMKKK..",
    ".KAAKMMAAAMKAAK.",
    ".KmmKMMMMMMKmmK.",
    ".KmmKmmYYmmKmmK.",
    "..KKKMMMMMMKKK..",
    "...KmmK..KmmK...",
    "...KBBK..KBBK...",
    "...KbbK..KbbK...",
    "....KK....KK....",
]

HERO_SPIKY_SIDE_A = [
    ".....KKKKKK.....",
    "...KKHHHHHHK....",
    "..KHHHhHHHHHK...",
    "..KHHKHHHHHHK...",
    "..KSSKhhhhHHK...",
    "..KESSSKhhHHK...",
    "...KSSSKKKhK....",
    "...KKMMMMMKK....",
    "..KAAKMMMMKAK...",
    "..KmmKMMmmKMK...",
    "..KSSKmmYYKmK...",
    "...KKKMMMMKK....",
    "....KmmKKmmK....",
    "....KBBKKBBK....",
    "...KbbK..KbbK...",
    "....KK....KK....",
]

HERO_SPIKY_SIDE_B = [
    ".....KKKKKK.....",
    "...KKHHHHHHK....",
    "..KHHHhHHHHHK...",
    "..KHHKHHHHHHK...",
    "..KSSKhhhhHHK...",
    "..KESSSKhhHHK...",
    "...KSSSKKKhK....",
    "...KKMMMMMKK....",
    "..KmmKMMMMKAK...",
    ".KSSKMMMMmKMK...",
    "..KK.KmmYYKmK...",
    "....KKMMMMKK....",
    "...KmmK..KmmK...",
    "..KBBK....KBBK..",
    "..KbbK....KbbK..",
    "...KK......KK...",
]

# --- Martial Artist (Black Belt / Master) — headband & sleeveless gi ---
MONK_DOWN = [
    ".....KKKKKK.....",
    "...KKHHHHHHKK...",
    "..KHHHHHHHHHHK..",
    "..KAAAAAAAAAAK..",
    "..KKSSSSSSSSKK..",
    "...KSSEssESSK...",
    "...KSSSSSSSSK...",
    "..KKKMMMMMMKKK..",
    ".KSSKMSmmSMKSSK.",
    ".KSSKMMMMMMKSSK.",
    ".KssKKKKKKKKssK.",
    "..KKKMMMMMMKKK..",
    "...KmmK..KmmK...",
    "...KBBK..KBBK...",
    "...KbbK..KbbK...",
    "....KK....KK....",
]

MONK_UP = [
    ".....KKKKKK.....",
    "...KKHHHHHHKK...",
    "..KHHHHHHHHHHK..",
    "..KAAAaaaaAAAK..",
    "..KhhHHHHHHhhK..",
    "...KKhhhhhhKK...",
    "...KKSSSSSSKK...",
    "..KKKMMMMMMKKK..",
    ".KSSKMMMMMMKSSK.",
    ".KSSKMMMMMMKSSK.",
    ".KssKKKKKKKKssK.",
    "..KKKMMMMMMKKK..",
    "...KmmK..KmmK...",
    "...KBBK..KBBK...",
    "...KbbK..KbbK...",
    "....KK....KK....",
]

MONK_SIDE_A = [
    ".....KKKKKK.....",
    "...KKHHHHHHK....",
    "..KHHHHHHHHHK...",
    "..KAAAAAAAAKK...",
    "..KSSKhhhhAAK...",
    "..KESSSKhhHHK...",
    "...KSSSKKKhK....",
    "...KKMMMMMKK....",
    "..KSSKMMMMKMK...",
    "..KSSKMMmmKMK...",
    "..KssKKKKKKmK...",
    "...KKKMMMMKK....",
    "....KmmKKmmK....",
    "....KBBKKBBK....",
    "...KbbK..KbbK...",
    "....KK....KK....",
]

MONK_SIDE_B = [
    ".....KKKKKK.....",
    "...KKHHHHHHK....",
    "..KHHHHHHHHHK...",
    "..KAAAAAAAAKK...",
    "..KSSKhhhhAAK...",
    "..KESSSKhhHHK...",
    "...KSSSKKKhK....",
    "...KKMMMMMKK....",
    ".KSSKMMMMMKMK...",
    ".KssKMMMMmKMK...",
    "..KK.KKKKKKmK...",
    "....KKMMMMKK....",
    "...KmmK..KmmK...",
    "..KBBK....KBBK..",
    "..KbbK....KbbK..",
    "...KK......KK...",
]

# --- Feathered Hat Mage (Red Mage / Red Wizard / Bard) ---
REDMAGE_DOWN = [
    "......KKKK......",
    "....KKMMMMKKW...",
    "..KKMMMMMMMMKW..",
    ".KmmMMMMMMMMmK..",
    "..KKHSSSSSSHK...",
    "...KHSEssSEHK...",
    "...KHSSSSSSHK...",
    "..KKAAAMMMAAKK..",
    ".KmmKMAYYAMKmmK.",
    ".KMMKMMMMMMKMMK.",
    ".KSSKmmAAmmKSSK.",
    "..KKKMMMMMMKKK..",
    "...KmmK..KmmK...",
    "...KBBK..KBBK...",
    "...KbbK..KbbK...",
    "....KK....KK....",
]

REDMAGE_UP = [
    "......KKKK......",
    "....KKMMMMKKW...",
    "..KKMMMMMMMMKW..",
    ".KmmMMMMMMMMmK..",
    "..KKHHHHHHHHK...",
    "...KhhhhhhhhK...",
    "...KAAAMMMAAK...",
    "..KKMMMMMMMMKK..",
    ".KmmKMMMMMMKmmK.",
    ".KMMKMMMMMMKMMK.",
    ".KmmKmmAAmmKmmK.",
    "..KKKMMMMMMKKK..",
    "...KmmK..KmmK...",
    "...KBBK..KBBK...",
    "...KbbK..KbbK...",
    "....KK....KK....",
]

REDMAGE_SIDE_A = [
    ".....KKKK.......",
    "...KKMMMMKKWW...",
    ".KKMMMMMMMMKWW..",
    ".KmmMMMMMMMMmK..",
    "..KSSKHHHHHHK...",
    "..KESSSKhhhhK...",
    "...KSSSKAAAK....",
    "...KKMMMMMMKK...",
    "..KMMKMMMMKmK...",
    "..KmmKMMYYKmK...",
    "..KSSKmmAAKmK...",
    "...KKKMMMMKK....",
    "....KmmKKmmK....",
    "....KBBKKBBK....",
    "...KbbK..KbbK...",
    "....KK....KK....",
]

REDMAGE_SIDE_B = [
    ".....KKKK.......",
    "...KKMMMMKKWW...",
    ".KKMMMMMMMMKWW..",
    ".KmmMMMMMMMMmK..",
    "..KSSKHHHHHHK...",
    "..KESSSKhhhhK...",
    "...KSSSKAAAK....",
    "...KKMMMMMMKK...",
    ".KMMKMMMMMKmK...",
    ".KSSKMMMYYKmK...",
    "..KK.KmmAAKmK...",
    "....KKMMMMKK....",
    "...KmmK..KmmK...",
    "..KBBK....KBBK..",
    "..KbbK....KbbK..",
    "...KK......KK...",
]

# --- Hooded Cleric (White Mage) ---
WHITEMAGE_DOWN = [
    "....KKKKKKKK....",
    "...KMMMMMMMMK...",
    "..KMMmMMMMmMMK..",
    "..KMMKHHHHKMMK..",
    "..KMMKSSSSKMMK..",
    "..KMMKESSEKMMK..",
    "..KmmKSSSSKmmK..",
    "..KKAMMMMMMAKK..",
    ".KMMKMMAAAMKMMK.",
    ".KMMKMMMMMMKMMK.",
    ".KSSKmmMMmmKSSK.",
    "..KKMAMAAMAMKK..",
    "..KMMAAmmAAMMK..",
    "...KKBBKKBBKK...",
    "....Kbb..bbK....",
    ".....KK..KK.....",
]

WHITEMAGE_UP = [
    "....KKKKKKKK....",
    "...KMMMMMMMMK...",
    "..KMMmMMMMmMMK..",
    "..KMMMMMMMMMMK..",
    "..KmmMMMMMMmmK..",
    "..KmmMMMMMMmmK..",
    "..KKmMMMMMMmKK..",
    "..KKAMMMMMMAKK..",
    ".KMMKMMMMMMKMMK.",
    ".KMMKMMMMMMKMMK.",
    ".KmmKmmMMmmKmmK.",
    "..KKMAMAAMAMKK..",
    "..KMMAAmmAAMMK..",
    "...KKBBKKBBKK...",
    "....Kbb..bbK....",
    ".....KK..KK.....",
]

WHITEMAGE_SIDE_A = [
    "....KKKKKKK.....",
    "...KMMMMMMMK....",
    "..KMMmMMMMMMK...",
    "..KHHKMMMMMMK...",
    "..KSSKmmMMMMK...",
    "..KESSSKmmMMK...",
    "...KSSSKmMMK....",
    "...KKAMMMMMKK...",
    "..KMMKMMMMKmK...",
    "..KMMKMMAAKmK...",
    "..KSSKmmMMKmK...",
    "...KKMAAMAMKK...",
    "...KMMAAmmMK....",
    "....KBBKKBBK....",
    "...KbbK..KbbK...",
    "....KK....KK....",
]

WHITEMAGE_SIDE_B = [
    "....KKKKKKK.....",
    "...KMMMMMMMK....",
    "..KMMmMMMMMMK...",
    "..KHHKMMMMMMK...",
    "..KSSKmmMMMMK...",
    "..KESSSKmmMMK...",
    "...KSSSKmMMK....",
    "...KKAMMMMMKK...",
    ".KMMKMMMMMKmK...",
    ".KSSKMMMAAKmK...",
    "..KK.KmmMMKmK...",
    "...KKMAAMAMKK...",
    "...KMMAAmmMK....",
    "..KBBK....KBBK..",
    "..KbbK....KbbK..",
    "...KK......KK...",
]

# --- Pointed Hat Black Mage / Black Wizard ---
BLACKMAGE_DOWN = [
    ".......KK.......",
    ".....KKAAKK.....",
    "....KAAaaAAK....",
    "..KKAAAAAAAAKK..",
    ".KaaAAAAAAAAaaK.",
    "..KKKKKKKKKKKK..",
    "...KKYKKKKYKK...",
    "..KKKMMMMMMKKK..",
    ".KMMKMMAAMMKKMK.",
    ".KMMKMMMMMMKMMK.",
    ".KmmKmmAAmmKmmK.",
    "..KKMMMMMMMMKK..",
    "..KmmMMMMMMmmK..",
    "...KKBBKKBBKK...",
    "....Kbb..bbK....",
    ".....KK..KK.....",
]

BLACKMAGE_UP = [
    ".......KK.......",
    ".....KKAAKK.....",
    "....KAAaaAAK....",
    "..KKAAAAAAAAKK..",
    ".KaaAAAAAAAAaaK.",
    "..KKaaAAAAaaKK..",
    "...KKKKKKKKKK...",
    "..KKKMMMMMMKKK..",
    ".KMMKMMMMMMKMMK.",
    ".KMMKMMMMMMKMMK.",
    ".KmmKmmAAmmKmmK.",
    "..KKMMMMMMMMKK..",
    "..KmmMMMMMMmmK..",
    "...KKBBKKBBKK...",
    "....Kbb..bbK....",
    ".....KK..KK.....",
]

BLACKMAGE_SIDE_A = [
    ".......KK.......",
    ".....KKAAKK.....",
    "....KAAaaAAK....",
    ".KKAAAAAAAAAAK..",
    ".KaaAAAAAAAAaaK.",
    "..KKKKKKKKKKK...",
    "..KKYKKKKKKK....",
    "...KKMMMMMMKK...",
    "..KMMKMMMMKmK...",
    "..KMMKMMAAKmK...",
    "..KmmKmmMMKmK...",
    "...KKMMMMMMKK...",
    "...KmmMMMMmmK...",
    "....KBBKKBBK....",
    "...KbbK..KbbK...",
    "....KK....KK....",
]

BLACKMAGE_SIDE_B = [
    ".......KK.......",
    ".....KKAAKK.....",
    "....KAAaaAAK....",
    ".KKAAAAAAAAAAK..",
    ".KaaAAAAAAAAaaK.",
    "..KKKKKKKKKKK...",
    "..KKYKKKKKKK....",
    "...KKMMMMMMKK...",
    ".KMMKMMMMMKmK...",
    ".KmmKMMMAAKmK...",
    "..KK.KmmMMKmK...",
    "...KKMMMMMMKK...",
    "...KmmMMMMmmK...",
    "..KBBK....KBBK..",
    "..KbbK....KbbK..",
    "...KK......KK...",
]

# --- Winged-Helm Knight ---
KNIGHT_DOWN = [
    "..K..KKKKKK..K..",
    ".KAKKGGGGGGKKAK.",
    ".KAAKGGWWGGKAAK.",
    "..KKGKKKKKKGKK..",
    "...KGSSSSSSGK...",
    "...KGSEssSEGK...",
    "...KKSSSSSSKK...",
    "..KKGMMMMMMGKK..",
    ".KGGKMAYYAMKGGK.",
    ".KmmKMMMMMMKmmK.",
    ".KGGKmmGGmmKGGK.",
    "..KKKMMMMMMKKK..",
    "...KGGK..KGGK...",
    "...KDDK..KDDK...",
    "...KBBK..KBBK...",
    "....KK....KK....",
]

KNIGHT_UP = [
    "..K..KKKKKK..K..",
    ".KAKKGGGGGGKKAK.",
    ".KAAKGGGGGGKAAK.",
    "..KKGGGGGGGGKK..",
    "...KGGDDDDGGK...",
    "...KKDDDDDDKK...",
    "..KKAAAAAAAAKK..",
    ".KGGKAAAAAAKGGK.",
    ".KGGKAAaaAAKGGK.",
    ".KmmKAAAAAAKmmK.",
    ".KGGKAAaaAAKGGK.",
    "..KKKAAAAAAKKK..",
    "...KGGK..KGGK...",
    "...KDDK..KDDK...",
    "...KBBK..KBBK...",
    "....KK....KK....",
]

KNIGHT_SIDE_A = [
    ".....KKKKKK.K...",
    "...KKGGGGGGKAK..",
    "..KGGWWGGGGAAK..",
    "..KGGKGGGGGGKK..",
    "..KSSKDDDDGGK...",
    "..KESSSKDDGGK...",
    "...KSSSKKKAK....",
    "...KKMMMMMAAK...",
    "..KGGKMMMMKAK...",
    "..KmmKMMYYKaK...",
    "..KGGKmmGGKaK...",
    "...KKKMMMMKAK...",
    "....KGGKKGGK....",
    "....KDDKKDDK....",
    "...KBBK..KBBK...",
    "....KK....KK....",
]

KNIGHT_SIDE_B = [
    ".....KKKKKK.K...",
    "...KKGGGGGGKAK..",
    "..KGGWWGGGGAAK..",
    "..KGGKGGGGGGKK..",
    "..KSSKDDDDGGK...",
    "..KESSSKDDGGK...",
    "...KSSSKKKAK....",
    "...KKMMMMMAAK...",
    ".KGGKMMMMMKAK...",
    ".KmmKMMMYYKaK...",
    "..KK.KmmGGKaK...",
    "....KKMMMMKAK...",
    "...KGGK..KGGK...",
    "..KDDK....KDDK..",
    "..KBBK....KBBK..",
    "...KK......KK...",
]

# --- Hooded Shinobi (Ninja) ---
NINJA_DOWN = [
    "....KKKKKKKK....",
    "...KMMMMMMMMK...",
    "..KMMmMMMMmMMK..",
    "..KMMKKKKKKMMK..",
    "..KMMKSESESMMK..",
    "..KmmKMMMMKmmK..",
    "...KKmMMMMmKK...",
    "..KKKAAAAAAKKK..",
    ".KMMKAAmmAAKMMK.",
    ".KmmKMMMMMMKmmK.",
    ".KSSKmmAAmmKSSK.",
    "..KKKAAAAAAKKK..",
    "...KmmK..KmmK...",
    "...KBBK..KBBK...",
    "...KDDK..KDDK...",
    "....KK....KK....",
]

NINJA_UP = [
    "....KKKKKKKK....",
    "...KMMMMMMMMK...",
    "..KMMmMMMMmMMK..",
    "..KMMMMMMMMMMK..",
    "..KmmMMMMMMmmK..",
    "..KmmMMMMMMmmK..",
    "...KKmMMMMmKK...",
    "..KKKAAAAAAKKK..",
    ".KMMKAAAAAAKMMK.",
    ".KmmKMMMMMMKmmK.",
    ".KmmKmmAAmmKmmK.",
    "..KKKAAAAAAKKK..",
    "...KmmK..KmmK...",
    "...KBBK..KBBK...",
    "...KDDK..KDDK...",
    "....KK....KK....",
]

NINJA_SIDE_A = [
    "....KKKKKKK.....",
    "...KMMMMMMMK....",
    "..KMMmMMMMMMK...",
    "..KMMKMMMMMMK...",
    "..KSEKKmmMMMK...",
    "..KMMMKmmMMMK...",
    "...KMMMKmMMK....",
    "...KKAAAAAAKK...",
    "..KMMKAAAAKmK...",
    "..KmmKMMmmKmK...",
    "..KSSKmmAAKmK...",
    "...KKKAAAAKK....",
    "....KmmKKmmK....",
    "....KBBKKBBK....",
    "...KDDK..KDDK...",
    "....KK....KK....",
]

NINJA_SIDE_B = [
    "....KKKKKKK.....",
    "...KMMMMMMMK....",
    "..KMMmMMMMMMK...",
    "..KMMKMMMMMMK...",
    "..KSEKKmmMMMK...",
    "..KMMMKmmMMMK...",
    "...KMMMKmMMK....",
    "...KKAAAAAAKK...",
    ".KMMKAAAAAKmK...",
    ".KSSKMMMmmKmK...",
    "..KK.KmmAAKmK...",
    "....KKAAAAKK....",
    "...KmmK..KmmK...",
    "..KBBK....KBBK..",
    "..KDDK....KDDK..",
    "...KK......KK...",
]

# --- Flowing Hair Robed Hero / Princess / White Wizard / Lady ---
ROBE_LONGHAIR_DOWN = [
    "....KKKKKKKK....",
    "...KHHHHHHHHK...",
    "..KHHhHHHHhHHK..",
    "..KHHKSSSSKHHK..",
    "..KHHKESSEKHHK..",
    "..KhhKSSSSKhhK..",
    "..KKhKAAAAKhKK..",
    "..KKAMMMMMMAKK..",
    ".KMMKMMAAAMKMMK.",
    ".KMMKMMMMMMKMMK.",
    ".KSSKmmAAmmKSSK.",
    "..KKMMMMMMMMKK..",
    "..KMMAAmmAAMMK..",
    "...KKBBKKBBKK...",
    "....Kbb..bbK....",
    ".....KK..KK.....",
]

ROBE_LONGHAIR_UP = [
    "....KKKKKKKK....",
    "...KHHHHHHHHK...",
    "..KHHhHHHHhHHK..",
    "..KHHHHHHHHHHK..",
    "..KhhHHHHHHhhK..",
    "..KhhHHHHHHhhK..",
    "..KKhHHHHHHhKK..",
    "..KKAAAAAAAAKK..",
    ".KMMKAAAAAAKMMK.",
    ".KMMKAAaaAAKMMK.",
    ".KmmKAAAAAAKmmK.",
    "..KKMMMMMMMMKK..",
    "..KMMAAmmAAMMK..",
    "...KKBBKKBBKK...",
    "....Kbb..bbK....",
    ".....KK..KK.....",
]

ROBE_LONGHAIR_SIDE_A = [
    "....KKKKKKK.....",
    "...KHHHHHHHK....",
    "..KHHhHHHHHHK...",
    "..KSSKHHHHHHK...",
    "..KESSSKhhHHK...",
    "...KSSSKhhHHK...",
    "...KKAKKhhhK....",
    "...KKMMMMMAAK...",
    "..KMMKMMMMKAK...",
    "..KMMKMMAAKaK...",
    "..KSSKmmMMKaK...",
    "...KKMMMMMKAK...",
    "...KMMAAmmMK....",
    "....KBBKKBBK....",
    "...KbbK..KbbK...",
    "....KK....KK....",
]

ROBE_LONGHAIR_SIDE_B = [
    "....KKKKKKK.....",
    "...KHHHHHHHK....",
    "..KHHhHHHHHHK...",
    "..KSSKHHHHHHK...",
    "..KESSSKhhHHK...",
    "...KSSSKhhHHK...",
    "...KKAKKhhhK....",
    "...KKMMMMMAAK...",
    ".KMMKMMMMMKAK...",
    ".KSSKMMMAAKaK...",
    "..KK.KmmMMKaK...",
    "...KKMMMMMKAK...",
    "...KMMAAmmMK....",
    "..KBBK....KBBK..",
    "..KbbK....KbbK..",
    "...KK......KK...",
]


# ===========================================================================
# 2. SPECIAL NPC TEMPLATES (KING, PRINCESS, GARLAND, GUARD, SAGE, DWARF, BAT, ORB, etc.)
# ===========================================================================

# --- King of Coneria (Golden Crown, Beard, Crimson Cape, Royal Tunic) ---
KING_DOWN = [
    "...K..K..K..K...",
    "...KYKYYKYKYK...",
    "...KYYYYYYYYK...",
    "...KKSSSSSSKK...",
    "...KSSEssESSK...",
    "...KSSWWWWSSK...",
    "..KKAWWWWWWA.K..".replace(".", "K")[:16],
    ".KAAKMMMMMMKAAK.",
    ".KAAKMMAAMMKAAK.",
    ".KaaKMMMMMMKaaK.",
    ".KSSKmmYYmmKSSK.",
    "..KKKMMMMMMKKK..",
    "..KaaKmmmmKaaK..",
    "...KKBBKKBBKK...",
    "....Kbb..bbK....",
    ".....KK..KK.....",
]
KING_DOWN[6] = "..KKAWWWWWWAKK.."

KING_UP = [
    "...K..K..K..K...",
    "...KYKYYKYKYK...",
    "...KYYYYYYYYK...",
    "...KKHHHHHHKK...",
    "...KhhhhhhhhK...",
    "...KKhhhhhhKK...",
    "..KKAAAAAAAAKK..",
    ".KAAKAAAAAAKAAK.",
    ".KAAKAAaaAAKAAK.",
    ".KaaKAAAAAAKaaK.",
    ".KaaKAAaaAAKaaK.",
    "..KKAAAAAAAAKK..",
    "..KaaAAAAAAaaK..",
    "...KKBBKKBBKK...",
    "....Kbb..bbK....",
    ".....KK..KK.....",
]

KING_SIDE_A = [
    "....K..K..K.....",
    "....KYKYYKYK....",
    "...KYYYYYYYYK...",
    "...KSSKhhhhK....",
    "..KESSSKhhhK....",
    "..KWWWWKhhhK....",
    "...KWWWKAAAK....",
    "...KKMMMMMAAK...",
    "..KMMKMMMMKAK...",
    "..KaaKMMYYKaK...",
    "..KSSKmmMMKaK...",
    "...KKMMMMMKAK...",
    "...KmmMMMMKaK...",
    "....KBBKKBBK....",
    "...KbbK..KbbK...",
    "....KK....KK....",
]

KING_SIDE_B = [
    "....K..K..K.....",
    "....KYKYYKYK....",
    "...KYYYYYYYYK...",
    "...KSSKhhhhK....",
    "..KESSSKhhhK....",
    "..KWWWWKhhhK....",
    "...KWWWKAAAK....",
    "...KKMMMMMAAK...",
    ".KMMKMMMMMKAK...",
    ".KSSKMMMYYKaK...",
    "..KK.KmmMMKaK...",
    "...KKMMMMMKAK...",
    "...KmmMMMMKaK...",
    "..KBBK....KBBK..",
    "..KbbK....KbbK..",
    "...KK......KK...",
]

# --- Princess Sara (Tiara, Flowing Hair, Royal Gown) ---
PRINCESS_DOWN = [
    ".....K.KK.K.....",
    "....KYYYYYYK....",
    "...KHHHHHHHHK...",
    "..KHHKSSSSKHHK..",
    "..KHHKESSEKHHK..",
    "..KhhKSSSSKhhK..",
    "..KKhKAAAAKhKK..",
    "..KKMMMMMMMMKK..",
    ".KMMKMMAAMMKMMK.",
    ".KSSKMMMMMMKSSK.",
    "..KKMAMAAMAMKK..",
    "..KMMMMMMMMMMK..",
    ".KmmMMMMMMMMmmK.",
    "..KKAAmmmmAAKK..",
    "....Kbb..bbK....",
    ".....KK..KK.....",
]

PRINCESS_UP = [
    ".....K.KK.K.....",
    "....KYYYYYYK....",
    "...KHHHHHHHHK...",
    "..KHHHHHHHHHHK..",
    "..KhhHHHHHHhhK..",
    "..KhhHHHHHHhhK..",
    "..KKhHHHHHHhKK..",
    "..KKMMMMMMMMKK..",
    ".KMMKMMMMMMKMMK.",
    ".KmmKMMMMMMKmmK.",
    "..KKMMMMMMMMKK..",
    "..KMMMMMMMMMMK..",
    ".KmmMMMMMMMMmmK.",
    "..KKAAmmmmAAKK..",
    "....Kbb..bbK....",
    ".....KK..KK.....",
]

PRINCESS_SIDE_A = [
    ".....K.KK.......",
    "....KYYYYYK.....",
    "...KHHHHHHHK....",
    "..KSSKHHHHHHK...",
    "..KESSSKhhHHK...",
    "...KSSSKhhHHK...",
    "...KKAKKhhhK....",
    "...KKMMMMMMKK...",
    "..KMMKMMMMKmK...",
    "..KSSKMMAAKmK...",
    "...KKMMMMMMKK...",
    "..KMMMMMMMMMMK..",
    "..KmmMMMMMMmmK..",
    "...KKAAmmAAKK...",
    "...KbbK..KbbK...",
    "....KK....KK....",
]

PRINCESS_SIDE_B = [
    ".....K.KK.......",
    "....KYYYYYK.....",
    "...KHHHHHHHK....",
    "..KSSKHHHHHHK...",
    "..KESSSKhhHHK...",
    "...KSSSKhhHHK...",
    "...KKAKKhhhK....",
    "...KKMMMMMMKK...",
    ".KMMKMMMMMKmK...",
    ".KSSKMMMAAKmK...",
    "...KKMMMMMMKK...",
    "..KMMMMMMMMMMK..",
    "..KmmMMMMMMmmK..",
    "..KAAK....KAAK..",
    "..KbbK....KbbK..",
    "...KK......KK...",
]

# --- Garland (Imposing Horned Dark Knight) ---
GARLAND_DOWN = [
    ".K...KKKKKK...K.",
    ".KYKKDDDDDDKKYK.",
    ".KYYKDDGGDDKYYK.",
    "..KKDKKKKKKDKK..",
    "...KDKYKKYKDK...",
    "...KDDKKKKDDK...",
    "..KKAMMMMMMAKK..",
    ".KDDKMAaaAMKDDK.",
    "KDDDKMMMMMMKDDDK",
    "KmmDKmmYYmmKDmmK",
    ".KDDKMMMMMMKDDK.",
    "..KKKmmKKmmKKK..",
    "..KDDK....KDDK..",
    "..KGGK....KGGK..",
    "..KDDK....KDDK..",
    "...KK......KK...",
]

GARLAND_UP = [
    ".K...KKKKKK...K.",
    ".KYKKDDDDDDKKYK.",
    ".KYYKDDDDDDKYYK.",
    "..KKDDDDDDDDKK..",
    "...KDDGGGGDDK...",
    "...KKDDDDDDKK...",
    "..KKAAAAAAAAKK..",
    ".KDDKAAAAAAKDDK.",
    "KDDDKAAaaAAKDDDK",
    "KmmDKAAAAAAKDmmK",
    ".KDDKAAaaAAKDDK.",
    "..KKKAAAAAAKKK..",
    "..KDDK....KDDK..",
    "..KGGK....KGGK..",
    "..KDDK....KDDK..",
    "...KK......KK...",
]

GARLAND_SIDE_A = [
    "...K.KKKKKK.....",
    "..KYKDDDDDDK....",
    "..KYYKDDGGDDK...",
    "...KKDKDDDDDK...",
    "...KYKKDDDDDK...",
    "...KDDKKDDDK....",
    "...KKMMMMMAAK...",
    "..KDDKMMMMKAK...",
    "..KDDKMMYYKaK...",
    "..KmmKmmMMKaK...",
    "...KKKMMMMKAK...",
    "...KDDKDDKKAK...",
    "...KGGK..KGGK...",
    "...KDDK..KDDK...",
    "..KDDK....KDDK..",
    "...KK......KK...",
]

GARLAND_SIDE_B = [
    "...K.KKKKKK.....",
    "..KYKDDDDDDK....",
    "..KYYKDDGGDDK...",
    "...KKDKDDDDDK...",
    "...KYKKDDDDDK...",
    "...KDDKKDDDK....",
    "...KKMMMMMAAK...",
    ".KDDKMMMMMKAK...",
    ".KmmKMMMYYKaK...",
    "..KK.KmmMMKaK...",
    "...KKKMMMMKAK...",
    "..KDDK....KDDK..",
    "..KGGK....KGGK..",
    "..KDDK....KDDK..",
    "..KDDK....KDDK..",
    "...KK......KK...",
]

# --- Castle Guard (Helmeted Soldier with Spear/Crest) ---
GUARD_DOWN = [
    "......KKKK......",
    ".....KAAAAK.....",
    "...KKGGGGGGKK...",
    "..KGGWWGGWWGGK..",
    "..KGGKSSSSKGGK..",
    "...KKKESSEKKK...",
    "...KKSSSSSSKK...",
    "..KKGMMMMMMGKK..",
    ".KGGKMAYYAMKGGK.",
    ".KmmKMMMMMMKmmK.",
    ".KSSKmmGGmmKSSK.",
    "..KKKMMMMMMKKK..",
    "...KGGK..KGGK...",
    "...KDDK..KDDK...",
    "...KBBK..KBBK...",
    "....KK....KK....",
]

GUARD_UP = [
    "......KKKK......",
    ".....KAAAAK.....",
    "...KKGGGGGGKK...",
    "..KGGGGGGGGGGK..",
    "..KGGDDDDDDGGK..",
    "...KKDDDDDDKK...",
    "...KKGGGGGGKK...",
    "..KKGMMMMMMGKK..",
    ".KGGKMMMMMMKGGK.",
    ".KmmKMMMMMMKmmK.",
    ".KmmKmmGGmmKmmK.",
    "..KKKMMMMMMKKK..",
    "...KGGK..KGGK...",
    "...KDDK..KDDK...",
    "...KBBK..KBBK...",
    "....KK....KK....",
]

GUARD_SIDE_A = [
    "......KKKK......",
    ".....KAAAAK.....",
    "...KKGGGGGGK....",
    "..KGGWWGGGGGK...",
    "..KSSKDDDDGGK...",
    "..KESSSKDDGGK...",
    "...KSSSKKKGK....",
    "...KKMMMMMMKK...",
    "..KGGKMMMMKmK...",
    "..KmmKMMYYKmK...",
    "..KSSKmmGGKmK...",
    "...KKKMMMMKK....",
    "....KGGKKGGK....",
    "....KDDKKDDK....",
    "...KBBK..KBBK...",
    "....KK....KK....",
]

GUARD_SIDE_B = [
    "......KKKK......",
    ".....KAAAAK.....",
    "...KKGGGGGGK....",
    "..KGGWWGGGGGK...",
    "..KSSKDDDDGGK...",
    "..KESSSKDDGGK...",
    "...KSSSKKKGK....",
    "...KKMMMMMMKK...",
    ".KGGKMMMMMKmK...",
    ".KSSKMMMYYKmK...",
    "..KK.KmmGGKmK...",
    "....KKMMMMKK....",
    "...KGGK..KGGK...",
    "..KDDK....KDDK..",
    "..KBBK....KBBK..",
    "...KK......KK...",
]

# --- Old Sage / Lukahn (White Beard, Robes, Staff) ---
SAGE_DOWN = [
    "....KKKKKKKK....",
    "...KWWWWWWWWK...",
    "..KWWGWWWWGWWK..",
    "..KWWKSSSSKWWK..",
    "..KWWKESSEKWWK..",
    "...KSSWWWWSSK...",
    "...KKWWWWWWKK...",
    "..KKAMMMMMMAKK..",
    ".KMMKMMWWMMKMMK.",
    ".KMMKMMMMMMKMMK.",
    ".KSSKmmAAmmKSSK.",
    "..KKMMMMMMMMKK..",
    "..KmmMMMMMMmmK..",
    "...KKBBKKBBKK...",
    "....Kbb..bbK....",
    ".....KK..KK.....",
]

SAGE_UP = [
    "....KKKKKKKK....",
    "...KWWWWWWWWK...",
    "..KWWGWWWWGWWK..",
    "..KWWWWWWWWWWK..",
    "..KGGWWWWWWGGK..",
    "...KKGGGGGGKK...",
    "...KKAAAAAAKK...",
    "..KKAMMMMMMAKK..",
    ".KMMKMMMMMMKMMK.",
    ".KMMKMMMMMMKMMK.",
    ".KmmKmmAAmmKmmK.",
    "..KKMMMMMMMMKK..",
    "..KmmMMMMMMmmK..",
    "...KKBBKKBBKK...",
    "....Kbb..bbK....",
    ".....KK..KK.....",
]

SAGE_SIDE_A = [
    "....KKKKKKK.....",
    "...KWWWWWWWK....",
    "..KWWGWWWWWWK...",
    "..KSSKWWWWWWK...",
    "..KESSSKGGWWK...",
    "..KWWWWKGGWWK...",
    "...KWWWKAAAK....",
    "...KKMMMMMMKK...",
    "..KMMKMMMMKmK...",
    "..KMMKMMAAKmK...",
    "..KSSKmmMMKmK...",
    "...KKMMMMMMKK...",
    "...KmmMMMMmmK...",
    "....KBBKKBBK....",
    "...KbbK..KbbK...",
    "....KK....KK....",
]

SAGE_SIDE_B = [
    "....KKKKKKK.....",
    "...KWWWWWWWK....",
    "..KWWGWWWWWWK...",
    "..KSSKWWWWWWK...",
    "..KESSSKGGWWK...",
    "..KWWWWKGGWWK...",
    "...KWWWKAAAK....",
    "...KKMMMMMMKK...",
    ".KMMKMMMMMKmK...",
    ".KSSKMMMAAKmK...",
    "..KK.KmmMMKmK...",
    "...KKMMMMMMKK...",
    "...KmmMMMMmmK...",
    "..KBBK....KBBK..",
    "..KbbK....KbbK..",
    "...KK......KK...",
]

# --- Dwarf (Stout, Pointed Cap, Big Beard) ---
DWARF_DOWN = [
    "................",
    ".....KKKKKK.....",
    "...KKAAAAAAKK...",
    "..KAAaaAAaaAAK..",
    "..KKKSSSSSSKKK..",
    "...KSSESSEsSK...",
    "..KSSHHHHHHSSK..",
    "..KHHHHHHHHHHK..",
    ".KMMKhhHHhhKMMK.",
    ".KMMKMMMMMMKMMK.",
    ".KSSKmmYYmmKSSK.",
    "..KKKMMMMMMKKK..",
    "...KmmK..KmmK...",
    "...KBBK..KBBK...",
    "...KbbK..KbbK...",
    "....KK....KK....",
]

DWARF_UP = [
    "................",
    ".....KKKKKK.....",
    "...KKAAAAAAKK...",
    "..KAAaaAAaaAAK..",
    "..KAAAAAAAAAAK..",
    "...KKaaAAaaKK...",
    "..KKHHHHHHHHKK..",
    "..KhhhhhhhhhhK..",
    ".KMMKMMMMMMKMMK.",
    ".KMMKMMMMMMKMMK.",
    ".KmmKmmYYmmKmmK.",
    "..KKKMMMMMMKKK..",
    "...KmmK..KmmK...",
    "...KBBK..KBBK...",
    "...KbbK..KbbK...",
    "....KK....KK....",
]

DWARF_SIDE_A = [
    "................",
    ".....KKKKKK.....",
    "...KKAAAAAAK....",
    "..KAAaaAAAAAK...",
    "..KSSKaaAAAAK...",
    "..KESSSKhhhhK...",
    "..KHHHHKhhhhK...",
    "...KHHHKMMMKK...",
    "..KMMKMMMMKmK...",
    "..KMMKMMYYKmK...",
    "..KSSKmmMMKmK...",
    "...KKKMMMMKK....",
    "....KmmKKmmK....",
    "....KBBKKBBK....",
    "...KbbK..KbbK...",
    "....KK....KK....",
]

DWARF_SIDE_B = [
    "................",
    ".....KKKKKK.....",
    "...KKAAAAAAK....",
    "..KAAaaAAAAAK...",
    "..KSSKaaAAAAK...",
    "..KESSSKhhhhK...",
    "..KHHHHKhhhhK...",
    "...KHHHKMMMKK...",
    ".KMMKMMMMMKmK...",
    ".KSSKMMMYYKmK...",
    "..KK.KmmMMKmK...",
    "....KKMMMMKK....",
    "...KmmK..KmmK...",
    "..KBBK....KBBK..",
    "..KbbK....KbbK..",
    "...KK......KK...",
]

# --- Cave Bat (2-frame flapping animation for Temple of Fiends!) ---
BAT_UP_WING = [
    "................",
    "................",
    ".KK..........KK.",
    "KMMK........KMMK",
    "KmmMK..KK..KMmmK",
    "KmmMMKKMMKKMMmmK",
    ".KmmMMMMMMMMmmK.",
    "..KKKMYKKYMKKK..",
    "....KMMMMMMK....",
    ".....KKWWKK.....",
    "......KKKK......",
    "................",
    "................",
    "................",
    "................",
    "................",
]

BAT_DOWN_WING = [
    "................",
    "................",
    "................",
    "................",
    "......KKKK......",
    "....KKMMMMKK....",
    "...KMMYKKYMMK...",
    "..KMMMMMMMMMMK..",
    ".KmmMMMMMMMMmmK.",
    "KmmMMKMMMMKMMmmK",
    "KmmMK.KWWK.KMmmK",
    "KMMK..KKKK..KMMK",
    ".KK..........KK.",
    "................",
    "................",
    "................",
]

# --- Enchanted Broom (Matoya's Cave) ---
BROOM_A = [
    ".......KK.......",
    "......KbbK......",
    "......KbbK......",
    "......KbbK......",
    "......KbbK......",
    "......KbbK......",
    ".....KKbbKK.....",
    "....KAAAAAAK....",
    "...KKYYYYYYKK...",
    "..KYYyYYYYyYYK..",
    "..KYYyYYYYyYYK..",
    ".KYYyYYyYYyYYYK.",
    ".KyyYyyYyyYyyyK.",
    ".KYYyYYyYYyYYYK.",
    "..KKK.KKKK.KKK..",
    "................",
]

BROOM_B = [
    ".......KK.......",
    "......KbbK......",
    "......KbbK......",
    "......KbbK......",
    "......KbbK......",
    "......KbbK......",
    ".....KKbbKK.....",
    "....KAAAAAAK....",
    "...KKYYYYYYKK...",
    "..KYYyYYYYyYYK..",
    ".KYYyYYYYYYyYYK.",
    ".KyyYyyYYyyYyyK.",
    "KYYyYYyYYyYYyYYK",
    ".KKK.KK..KK.KKK.",
    "................",
    "................",
]

# --- Black Orb / Time Shrine Pedestal (Temple of Fiends oid=202) ---
ORB_A = [
    ".....KKKKKK.....",
    "...KKmmmmmmKK...",
    "..KmmMMMMMMmmK..",
    ".KmMMAAWWAAmmMK.",
    ".KmMAWWMMWWAmMK.",
    ".KmMMMMmmMMMMmK.",
    ".KmmMMMMMMMMmmK.",
    "..KmmMMMMMMmmK..",
    "...KKmmmmmmKK...",
    "....KKGGGGKK....",
    "...KGGDDDDGGK...",
    "..KGGDDDDDDGGK..",
    "..KDDDDDDDDDDK..",
    ".KGGDDDDDDDDGGK.",
    ".KKKKKKKKKKKKKK.",
    "................",
]

ORB_B = [
    ".....KKKKKK.....",
    "...KKmmmmmmKK...",
    "..KmmMMMMMMmmK..",
    ".KmMMWWAAWWmmMK.",
    ".KmMWWMMMMWWmMK.",
    ".KmMMAAmmAAMMmK.",
    ".KmmMMMMMMMMmmK.",
    "..KmmMMMMMMmmK..",
    "...KKmmmmmmKK...",
    "....KKGGGGKK....",
    "...KGGDDDDGGK...",
    "..KGGDDDDDDGGK..",
    "..KDDDDDDDDDDK..",
    ".KGGDDDDDDDDGGK.",
    ".KKKKKKKKKKKKKK.",
    "................",
]

# --- Winged Fairy ---
FAIRY_A = [
    "................",
    ".....KKKKKK.....",
    ".KK.KHHHHHHK.KK.",
    "KWWKKHSSSSHKWWWK",
    "KAAWKHSESESKWAAK",
    ".KWWKKSSSSKKWWK.",
    "..KKKMMMMMMKKK..",
    "..KWWKMAAMKWWK..",
    "...KKKMMMMKKK...",
    "....KmmMMmmK....",
    "....KMMMMMMK....",
    ".....KSSSSK.....",
    ".....KSS.SK.....",
    "......KK.K......",
    "................",
    "................",
]

FAIRY_B = [
    "................",
    ".....KKKKKK.....",
    "....KHHHHHHK....",
    "..KKKHSSSSHK.KK.",
    ".KWWKHSESESKWWWK",
    "KAAWKKSSSSKKWAAK",
    ".KWWKMMMMMMKWWK.",
    "..KK.KMAAMK.KK..",
    "....KKMMMMKK....",
    "....KmmMMmmK....",
    "....KMMMMMMK....",
    ".....KSSSSK.....",
    ".....KS.SSK.....",
    ".....K..KK......",
    "................",
    "................",
]

# --- Dragon / Bahamut Mini Overworld ---
DRAGON_A = [
    "..K..........K..",
    ".KAK.KKKKKK.KAK.",
    "KAAKKMMMMMMKKAAK",
    "KaaMKMYKKYMKMaaK",
    "KaaMKMMMMMMKMaaK",
    ".KaaKmmWWmmKaaK.",
    "..KKKMMMMMMKKK..",
    "..KMMKYYYYKMMK..",
    ".KmmMKYYYYKMmmK.",
    "..KKKMMMMMMKKK..",
    "...KmmK..KmmK...",
    "...KMMK..KMMK...",
    "..KWWWK..KWWWK..",
    "...KKK....KKK...",
    "................",
    "................",
]

DRAGON_B = [
    ".....KKKKKK.....",
    "...KKMMMMMMKK...",
    "..KMMMYKKYMMMK..",
    ".KAAKMMMMMMKAAK.",
    "KaaAKmmWWmmKAaaK",
    "KaaAKMMMMMMKAaaK",
    "KAAKKMYYYYKMKKAK",
    ".KK.KMMYYMMK.KK.",
    "....KMMMMMMK....",
    "...KmmK..KmmK...",
    "...KMMK..KMMK...",
    "..KWWWK..KWWWK..",
    "...KKK....KKK...",
    "................",
    "................",
    "................",
]


# ===========================================================================
# 3. 12 LIGHT WARRIOR CLASS DEFINITIONS (INSPIRED BY FF1 NES + GBA)
# ===========================================================================

CLASS_SPRITE_SPECS: dict[str, tuple[tuple[list[str], list[str], list[str], list[str]], dict[str, RGBA]]] = {
    "fighter": (
        (HERO_SPIKY_DOWN, HERO_SPIKY_UP, HERO_SPIKY_SIDE_A, HERO_SPIKY_SIDE_B),
        _base_pal(
            hair_hi=(232, 82, 36, 255), hair_lo=(168, 42, 18, 255),
            main_hi=(216, 48, 44, 255), main_lo=(142, 24, 28, 255),
            trim_hi=(220, 226, 240, 255), trim_lo=(142, 152, 174, 255),
        ),
    ),
    "thief": (
        (HERO_SPIKY_DOWN, HERO_SPIKY_UP, HERO_SPIKY_SIDE_A, HERO_SPIKY_SIDE_B),
        _base_pal(
            hair_hi=(68, 176, 232, 255), hair_lo=(36, 112, 176, 255),
            main_hi=(54, 156, 112, 255), main_lo=(32, 98, 72, 255),
            trim_hi=(244, 212, 84, 255), trim_lo=(182, 134, 42, 255),
        ),
    ),
    "black_belt": (
        (MONK_DOWN, MONK_UP, MONK_SIDE_A, MONK_SIDE_B),
        _base_pal(
            hair_hi=(196, 132, 48, 255), hair_lo=(128, 76, 24, 255),
            main_hi=(188, 116, 48, 255), main_lo=(124, 68, 24, 255),
            trim_hi=(216, 52, 44, 255), trim_lo=(148, 28, 28, 255),
        ),
    ),
    "red_mage": (
        (REDMAGE_DOWN, REDMAGE_UP, REDMAGE_SIDE_A, REDMAGE_SIDE_B),
        _base_pal(
            hair_hi=(236, 236, 244, 255), hair_lo=(168, 174, 192, 255),
            main_hi=(216, 42, 56, 255), main_lo=(146, 22, 34, 255),
            trim_hi=(248, 244, 248, 255), trim_lo=(204, 198, 212, 255),
        ),
    ),
    "white_mage": (
        (WHITEMAGE_DOWN, WHITEMAGE_UP, WHITEMAGE_SIDE_A, WHITEMAGE_SIDE_B),
        _base_pal(
            hair_hi=(244, 198, 76, 255), hair_lo=(186, 134, 34, 255),
            main_hi=(244, 244, 252, 255), main_lo=(196, 202, 222, 255),
            trim_hi=(224, 44, 52, 255), trim_lo=(156, 24, 32, 255),
        ),
    ),
    "black_mage": (
        (BLACKMAGE_DOWN, BLACKMAGE_UP, BLACKMAGE_SIDE_A, BLACKMAGE_SIDE_B),
        _base_pal(
            hair_hi=(24, 20, 32, 255), hair_lo=(16, 12, 24, 255),
            main_hi=(54, 88, 214, 255), main_lo=(32, 52, 148, 255),
            trim_hi=(248, 206, 58, 255), trim_lo=(192, 136, 28, 255),
        ),
    ),
    "knight": (
        (KNIGHT_DOWN, KNIGHT_UP, KNIGHT_SIDE_A, KNIGHT_SIDE_B),
        _base_pal(
            hair_hi=(232, 82, 36, 255), hair_lo=(168, 42, 18, 255),
            main_hi=(224, 56, 48, 255), main_lo=(152, 28, 32, 255),
            trim_hi=(248, 208, 64, 255), trim_lo=(196, 144, 32, 255),
        ),
    ),
    "ninja": (
        (NINJA_DOWN, NINJA_UP, NINJA_SIDE_A, NINJA_SIDE_B),
        _base_pal(
            hair_hi=(44, 48, 68, 255), hair_lo=(26, 28, 44, 255),
            main_hi=(196, 40, 52, 255), main_lo=(128, 22, 32, 255),
            trim_hi=(68, 76, 108, 255), trim_lo=(40, 44, 68, 255),
        ),
    ),
    "master": (
        (MONK_DOWN, MONK_UP, MONK_SIDE_A, MONK_SIDE_B),
        _base_pal(
            hair_hi=(248, 212, 82, 255), hair_lo=(192, 142, 36, 255),
            main_hi=(236, 168, 48, 255), main_lo=(172, 106, 24, 255),
            trim_hi=(64, 96, 216, 255), trim_lo=(36, 58, 148, 255),
        ),
    ),
    "red_wizard": (
        (REDMAGE_DOWN, REDMAGE_UP, REDMAGE_SIDE_A, REDMAGE_SIDE_B),
        _base_pal(
            hair_hi=(244, 244, 252, 255), hair_lo=(182, 188, 208, 255),
            main_hi=(232, 46, 68, 255), main_lo=(158, 24, 42, 255),
            trim_hi=(252, 214, 68, 255), trim_lo=(198, 148, 32, 255),
        ),
    ),
    "white_wizard": (
        (ROBE_LONGHAIR_DOWN, ROBE_LONGHAIR_UP, ROBE_LONGHAIR_SIDE_A, ROBE_LONGHAIR_SIDE_B),
        _base_pal(
            hair_hi=(248, 206, 76, 255), hair_lo=(192, 138, 32, 255),
            main_hi=(248, 248, 254, 255), main_lo=(198, 204, 224, 255),
            trim_hi=(224, 44, 52, 255), trim_lo=(156, 24, 32, 255),
        ),
    ),
    "black_wizard": (
        (BLACKMAGE_DOWN, BLACKMAGE_UP, BLACKMAGE_SIDE_A, BLACKMAGE_SIDE_B),
        _base_pal(
            hair_hi=(24, 20, 32, 255), hair_lo=(16, 12, 24, 255),
            main_hi=(72, 108, 240, 255), main_lo=(42, 66, 176, 255),
            trim_hi=(252, 220, 74, 255), trim_lo=(206, 152, 32, 255),
        ),
    ),
}


# ===========================================================================
# 4. 30 DISTINCT NPC / DUNGEON SPRITES (gfx_00 .. gfx_29)
# ===========================================================================

NPC_SPRITE_SPECS: list[tuple[tuple[list[str], list[str], list[str], list[str]], dict[str, RGBA]]] = [
    # gfx_00: Princess Sara (golden-blonde hair, tiara, royal rose-pink & white lace gown)
    (
        (PRINCESS_DOWN, PRINCESS_UP, PRINCESS_SIDE_A, PRINCESS_SIDE_B),
        _base_pal(
            hair_hi=(248, 212, 92, 255), hair_lo=(194, 146, 42, 255),
            main_hi=(244, 118, 168, 255), main_lo=(186, 68, 118, 255),
            trim_hi=(248, 244, 252, 255), trim_lo=(208, 186, 224, 255),
        ),
    ),
    # gfx_01: King of Coneria (golden crown, white beard, crimson cape, royal blue tunic)
    (
        (KING_DOWN, KING_UP, KING_SIDE_A, KING_SIDE_B),
        _base_pal(
            hair_hi=(224, 226, 236, 255), hair_lo=(162, 168, 184, 255),
            main_hi=(56, 98, 216, 255), main_lo=(34, 62, 148, 255),
            trim_hi=(216, 44, 52, 255), trim_lo=(146, 24, 32, 255),
        ),
    ),
    # gfx_02: Coneria Castle Guard (steel helmet, blue armor, red plume)
    (
        (GUARD_DOWN, GUARD_UP, GUARD_SIDE_A, GUARD_SIDE_B),
        _base_pal(
            hair_hi=(168, 174, 192, 255), hair_lo=(108, 116, 138, 255),
            main_hi=(64, 126, 224, 255), main_lo=(38, 78, 158, 255),
            trim_hi=(224, 52, 48, 255), trim_lo=(152, 28, 28, 255),
        ),
    ),
    # gfx_03: Royal Throne Guard (gold/crimson elite armor)
    (
        (GUARD_DOWN, GUARD_UP, GUARD_SIDE_A, GUARD_SIDE_B),
        _base_pal(
            hair_hi=(244, 206, 76, 255), hair_lo=(188, 142, 36, 255),
            main_hi=(204, 48, 56, 255), main_lo=(136, 24, 32, 255),
            trim_hi=(252, 218, 72, 255), trim_lo=(196, 148, 32, 255),
        ),
    ),
    # gfx_04: Coneria Villager Man (brown hair, emerald tunic)
    (
        (HERO_SPIKY_DOWN, HERO_SPIKY_UP, HERO_SPIKY_SIDE_A, HERO_SPIKY_SIDE_B),
        _base_pal(
            hair_hi=(158, 96, 44, 255), hair_lo=(98, 56, 24, 255),
            main_hi=(64, 168, 84, 255), main_lo=(38, 112, 54, 255),
            trim_hi=(224, 186, 86, 255), trim_lo=(158, 118, 42, 255),
        ),
    ),
    # gfx_05: Coneria Villager Woman (rose-pink hair, coral dress)
    (
        (ROBE_LONGHAIR_DOWN, ROBE_LONGHAIR_UP, ROBE_LONGHAIR_SIDE_A, ROBE_LONGHAIR_SIDE_B),
        _base_pal(
            hair_hi=(244, 134, 168, 255), hair_lo=(186, 78, 114, 255),
            main_hi=(224, 88, 96, 255), main_lo=(158, 48, 56, 255),
            trim_hi=(248, 236, 224, 255), trim_lo=(208, 182, 162, 255),
        ),
    ),
    # gfx_06: Coneria Town Dancer (vibrant blue hair, bright magenta/cyan outfit)
    (
        (ROBE_LONGHAIR_DOWN, ROBE_LONGHAIR_UP, ROBE_LONGHAIR_SIDE_A, ROBE_LONGHAIR_SIDE_B),
        _base_pal(
            hair_hi=(72, 128, 244, 255), hair_lo=(42, 74, 178, 255),
            main_hi=(228, 72, 168, 255), main_lo=(158, 38, 108, 255),
            trim_hi=(82, 228, 228, 255), trim_lo=(44, 158, 168, 255),
        ),
    ),
    # gfx_07: Old Sage / Lukahn (white beard, forest-green robe)
    (
        (SAGE_DOWN, SAGE_UP, SAGE_SIDE_A, SAGE_SIDE_B),
        _base_pal(
            hair_hi=(244, 244, 250, 255), hair_lo=(182, 188, 204, 255),
            main_hi=(58, 156, 98, 255), main_lo=(34, 98, 62, 255),
            trim_hi=(236, 198, 78, 255), trim_lo=(172, 132, 36, 255),
        ),
    ),
    # gfx_08: Purple Robed Wizard / Scholar
    (
        (SAGE_DOWN, SAGE_UP, SAGE_SIDE_A, SAGE_SIDE_B),
        _base_pal(
            hair_hi=(236, 236, 246, 255), hair_lo=(174, 178, 196, 255),
            main_hi=(148, 72, 204, 255), main_lo=(94, 40, 142, 255),
            trim_hi=(244, 206, 78, 255), trim_lo=(186, 138, 36, 255),
        ),
    ),
    # gfx_09: Elf Villager (silver-blonde hair, emerald & gold tunic)
    (
        (HERO_SPIKY_DOWN, HERO_SPIKY_UP, HERO_SPIKY_SIDE_A, HERO_SPIKY_SIDE_B),
        _base_pal(
            hair_hi=(244, 226, 128, 255), hair_lo=(188, 164, 68, 255),
            main_hi=(56, 178, 118, 255), main_lo=(32, 118, 74, 255),
            trim_hi=(248, 244, 236, 255), trim_lo=(186, 184, 172, 255),
        ),
    ),
    # gfx_10: Elf Noble / Prince (golden hair, sky-blue mantle)
    (
        (ROBE_LONGHAIR_DOWN, ROBE_LONGHAIR_UP, ROBE_LONGHAIR_SIDE_A, ROBE_LONGHAIR_SIDE_B),
        _base_pal(
            hair_hi=(248, 214, 88, 255), hair_lo=(192, 146, 36, 255),
            main_hi=(72, 152, 236, 255), main_lo=(42, 96, 168, 255),
            trim_hi=(248, 218, 84, 255), trim_lo=(192, 148, 36, 255),
        ),
    ),
    # gfx_11: Dwarf (bushy orange beard, green cap, red mining tunic)
    (
        (DWARF_DOWN, DWARF_UP, DWARF_SIDE_A, DWARF_SIDE_B),
        _base_pal(
            hair_hi=(216, 124, 48, 255), hair_lo=(146, 74, 24, 255),
            main_hi=(196, 64, 52, 255), main_lo=(128, 36, 32, 255),
            trim_hi=(64, 168, 76, 255), trim_lo=(38, 108, 46, 255),
        ),
    ),
    # gfx_12: Pirate (Bikke / Pravoka Crew — red bandana, navy coat)
    (
        (MONK_DOWN, MONK_UP, MONK_SIDE_A, MONK_SIDE_B),
        _base_pal(
            hair_hi=(96, 62, 36, 255), hair_lo=(56, 36, 20, 255),
            main_hi=(54, 82, 158, 255), main_lo=(32, 48, 104, 255),
            trim_hi=(224, 48, 48, 255), trim_lo=(148, 24, 28, 255),
        ),
    ),
    # gfx_13: Merchant / Shopkeeper (warm amber vest, green tunic, friendly cap)
    (
        (DWARF_DOWN, DWARF_UP, DWARF_SIDE_A, DWARF_SIDE_B),
        _base_pal(
            hair_hi=(142, 86, 44, 255), hair_lo=(88, 50, 24, 255),
            main_hi=(216, 156, 52, 255), main_lo=(152, 102, 28, 255),
            trim_hi=(64, 156, 108, 255), trim_lo=(38, 102, 68, 255),
        ),
    ),
    # gfx_14: Town Youth / Boy (teal-blue tunic, chestnut hair)
    (
        (HERO_SPIKY_DOWN, HERO_SPIKY_UP, HERO_SPIKY_SIDE_A, HERO_SPIKY_SIDE_B),
        _base_pal(
            hair_hi=(176, 112, 52, 255), hair_lo=(116, 66, 28, 255),
            main_hi=(64, 168, 216, 255), main_lo=(38, 108, 152, 255),
            trim_hi=(236, 212, 148, 255), trim_lo=(176, 144, 88, 255),
        ),
    ),
    # gfx_15: Castle Lady / Maiden (golden hair, emerald & cream gown)
    (
        (ROBE_LONGHAIR_DOWN, ROBE_LONGHAIR_UP, ROBE_LONGHAIR_SIDE_A, ROBE_LONGHAIR_SIDE_B),
        _base_pal(
            hair_hi=(244, 198, 72, 255), hair_lo=(186, 136, 32, 255),
            main_hi=(74, 176, 116, 255), main_lo=(44, 118, 74, 255),
            trim_hi=(248, 244, 226, 255), trim_lo=(204, 194, 164, 255),
        ),
    ),
    # gfx_16: Witch / Matoya (deep violet hooded cloak)
    (
        (WHITEMAGE_DOWN, WHITEMAGE_UP, WHITEMAGE_SIDE_A, WHITEMAGE_SIDE_B),
        _base_pal(
            hair_hi=(196, 196, 212, 255), hair_lo=(128, 128, 148, 255),
            main_hi=(128, 56, 178, 255), main_lo=(76, 30, 116, 255),
            trim_hi=(216, 168, 64, 255), trim_lo=(152, 108, 32, 255),
        ),
    ),
    # gfx_17: Enchanted Broom (Matoya's Cave)
    (
        (BROOM_A, BROOM_B, BROOM_A, BROOM_B),
        _base_pal(
            hair_hi=Y, hair_lo=y,
            main_hi=(176, 114, 52, 255), main_lo=(116, 68, 28, 255),
            trim_hi=(216, 52, 52, 255), trim_lo=(146, 28, 28, 255),
        ),
    ),
    # gfx_18: Garland (Horned Dark Plate Knight — Temple of Fiends Boss!)
    (
        (GARLAND_DOWN, GARLAND_UP, GARLAND_SIDE_A, GARLAND_SIDE_B),
        _base_pal(
            hair_hi=(96, 86, 128, 255), hair_lo=(56, 48, 82, 255),
            main_hi=(132, 48, 168, 255), main_lo=(78, 26, 108, 255),
            trim_hi=(196, 42, 56, 255), trim_lo=(126, 22, 34, 255),
        ),
    ),
    # gfx_19: Cave Bat (Temple of Fiends flapping bat!)
    (
        (BAT_UP_WING, BAT_DOWN_WING, BAT_UP_WING, BAT_DOWN_WING),
        _base_pal(
            hair_hi=(76, 52, 108, 255), hair_lo=(44, 28, 68, 255),
            main_hi=(86, 56, 124, 255), main_lo=(48, 32, 74, 255),
            trim_hi=(248, 68, 68, 255), trim_lo=(186, 32, 32, 255),
            extra={"Y": (252, 68, 68, 255)},
        ),
    ),
    # gfx_20: Dark Elf King Astos (dark cloak, pale face, crown)
    (
        (KING_DOWN, KING_UP, KING_SIDE_A, KING_SIDE_B),
        _base_pal(
            hair_hi=(168, 178, 204, 255), hair_lo=(104, 114, 142, 255),
            main_hi=(64, 54, 138, 255), main_lo=(36, 30, 88, 255),
            trim_hi=(148, 48, 176, 255), trim_lo=(92, 26, 116, 255),
            extra={"S": (208, 214, 232, 255), "s": (152, 162, 188, 255), "W": (148, 156, 178, 255)},
        ),
    ),
    # gfx_21: Winged Fairy
    (
        (FAIRY_A, FAIRY_B, FAIRY_A, FAIRY_B),
        _base_pal(
            hair_hi=(248, 222, 92, 255), hair_lo=(196, 156, 36, 255),
            main_hi=(92, 214, 244, 255), main_lo=(48, 148, 188, 255),
            trim_hi=(192, 248, 252, 255), trim_lo=(124, 212, 236, 255),
        ),
    ),
    # gfx_22: Mermaid / Water Maiden
    (
        (ROBE_LONGHAIR_DOWN, ROBE_LONGHAIR_UP, ROBE_LONGHAIR_SIDE_A, ROBE_LONGHAIR_SIDE_B),
        _base_pal(
            hair_hi=(248, 198, 84, 255), hair_lo=(192, 134, 34, 255),
            main_hi=(64, 196, 186, 255), main_lo=(36, 132, 128, 255),
            trim_hi=(244, 128, 158, 255), trim_lo=(186, 76, 108, 255),
        ),
    ),
    # gfx_23: Royal Chancellor / Noble (indigo & gold court robe)
    (
        (SAGE_DOWN, SAGE_UP, SAGE_SIDE_A, SAGE_SIDE_B),
        _base_pal(
            hair_hi=(212, 216, 228, 255), hair_lo=(148, 154, 172, 255),
            main_hi=(56, 86, 186, 255), main_lo=(34, 52, 124, 255),
            trim_hi=(248, 212, 74, 255), trim_lo=(188, 144, 34, 255),
        ),
    ),
    # gfx_24: Coneria Townsman (dark hair, blue shirt, tan vest)
    (
        (HERO_SPIKY_DOWN, HERO_SPIKY_UP, HERO_SPIKY_SIDE_A, HERO_SPIKY_SIDE_B),
        _base_pal(
            hair_hi=(76, 62, 54, 255), hair_lo=(44, 34, 28, 255),
            main_hi=(68, 118, 206, 255), main_lo=(42, 74, 142, 255),
            trim_hi=(212, 174, 108, 255), trim_lo=(152, 116, 64, 255),
        ),
    ),
    # gfx_25: Coneria Townswoman (chestnut hair, teal & white dress)
    (
        (ROBE_LONGHAIR_DOWN, ROBE_LONGHAIR_UP, ROBE_LONGHAIR_SIDE_A, ROBE_LONGHAIR_SIDE_B),
        _base_pal(
            hair_hi=(168, 98, 48, 255), hair_lo=(108, 58, 26, 255),
            main_hi=(56, 168, 176, 255), main_lo=(34, 112, 122, 255),
            trim_hi=(248, 244, 240, 255), trim_lo=(198, 192, 184, 255),
        ),
    ),
    # gfx_26: Traveling Bard (plumed crimson cap, forest cloak)
    (
        (REDMAGE_DOWN, REDMAGE_UP, REDMAGE_SIDE_A, REDMAGE_SIDE_B),
        _base_pal(
            hair_hi=(218, 168, 72, 255), hair_lo=(156, 112, 34, 255),
            main_hi=(68, 148, 86, 255), main_lo=(42, 96, 56, 255),
            trim_hi=(236, 196, 72, 255), trim_lo=(174, 132, 34, 255),
        ),
    ),
    # gfx_27: Black Orb / Time Shrine Pedestal (Temple of Fiends oid=202)
    (
        (ORB_A, ORB_B, ORB_A, ORB_B),
        _base_pal(
            hair_hi=G, hair_lo=D,
            main_hi=(112, 54, 188, 255), main_lo=(56, 24, 104, 255),
            trim_hi=(196, 134, 252, 255), trim_lo=(136, 74, 212, 255),
        ),
    ),
    # gfx_28: Dragon / Bahamut (Overworld Mini Dragon)
    (
        (DRAGON_A, DRAGON_B, DRAGON_A, DRAGON_B),
        _base_pal(
            hair_hi=Y, hair_lo=y,
            main_hi=(186, 62, 82, 255), main_lo=(118, 32, 48, 255),
            trim_hi=(228, 112, 68, 255), trim_lo=(158, 62, 34, 255),
        ),
    ),
    # gfx_29: Ancient Robot / Construct (Sky Castle)
    (
        (GUARD_DOWN, GUARD_UP, GUARD_SIDE_A, GUARD_SIDE_B),
        _base_pal(
            hair_hi=(188, 206, 224, 255), hair_lo=(118, 134, 156, 255),
            main_hi=(132, 168, 204, 255), main_lo=(78, 106, 142, 255),
            trim_hi=(82, 236, 244, 255), trim_lo=(42, 156, 174, 255),
            extra={"S": (148, 188, 214, 255), "E": (252, 76, 76, 255)},
        ),
    ),
]


def build_obj_to_gfx_map() -> dict[str, int]:
    """Map FF1 NES object IDs to our 30 distinct NPC sprite slots."""
    obj_map = {str(k): (k % 28) for k in range(216)}

    # Key Act I-VIII Story Characters & Bosses
    obj_map["1"] = 1     # King of Coneria (Coneria Castle 2F)
    obj_map["2"] = 18    # Garland (Temple of Fiends)
    obj_map["3"] = 0     # Princess Sara (Temple of Fiends)
    obj_map["4"] = 12    # Bikke the Pirate (Pravoka)
    obj_map["5"] = 9     # Elf Doctor (Elfland Castle)
    obj_map["6"] = 10    # Elf Prince (Elfland Castle)
    obj_map["7"] = 20    # Astos, Dark Elf King (Northwest Castle)
    obj_map["8"] = 11    # Nerrick the Dwarf (Dwarf Cave)
    obj_map["9"] = 11    # Smyth the Dwarf (Dwarf Cave)
    obj_map["10"] = 16   # Matoya the Witch (Matoya's Cave)
    obj_map["11"] = 7    # Dr. Unne (Melmond)
    obj_map["12"] = 20   # Vampire (Earth Cave B3)
    obj_map["13"] = 7    # Sarda the Sage (Sarda's Cave)
    obj_map["14"] = 28   # Bahamut, King of Dragons (Bahamut's Room B2)
    obj_map["15"] = 8    # Lefeinish Elder (Lefein)
    obj_map["16"] = 22   # Submarine Girl (Onrac)
    obj_map["17"] = 29   # Robot (Waterfall Cave)
    obj_map["18"] = 0    # Princess Sara (Coneria Castle 2F)
    obj_map["19"] = 21   # Fairy (Gaia Spring)
    obj_map["20"] = 11   # Titan (Titan's Tunnel)
    obj_map["21"] = 7    # Lukahn / Circle of Sages (Crescent Lake)
    obj_map["24"] = 18   # Garland / Chaos (ToFR B5)
    obj_map["25"] = 18   # Garland / Chaos (ToFR B5)
    obj_map["26"] = 18   # Chaos (ToFR B5)
    obj_map["27"] = 20   # Lich, Fiend of Earth (Earth Cave B5)
    obj_map["28"] = 18   # Kary, Fiend of Fire (Gurgu Volcano B5)
    obj_map["29"] = 20   # Kraken, Fiend of Water (Sea Shrine B5)
    obj_map["30"] = 28   # Tiamat, Fiend of Wind (Sky Castle 5F)

    # Coneria Castle 1F & 2F NPCs
    obj_map["32"] = 2    # Honor Guard of Castle Coneria
    obj_map["34"] = 7    # Castle Scholar / Sage
    obj_map["35"] = 15   # Castle Lady
    obj_map["37"] = 2    # Castle Guard
    obj_map["38"] = 2    # Castle Guard
    obj_map["41"] = 0    # Queen Jane of Coneria
    obj_map["42"] = 15   # Princess Sara's Sister
    obj_map["43"] = 3    # Royal Throne Guard (2F)
    obj_map["44"] = 7    # Treasury Sage
    obj_map["46"] = 2    # Treasury Guard
    obj_map["48"] = 3    # Royal Throne Guard (2F)

    # Coneria Town NPCs
    obj_map["49"] = 24   # Coneria Townsman (Lukahn's prophecy)
    obj_map["50"] = 25   # Coneria Townswoman (Go to the King)
    obj_map["52"] = 7    # Coneria Old Sage (Lukahn left for Crescent Lake)
    obj_map["53"] = 6    # Arylon, the Dancer!
    obj_map["54"] = 4    # Coneria Townsman (This is Coneria, the dream city)
    obj_map["55"] = 5    # Coneria Townswoman (Matoya hint)
    obj_map["56"] = 13   # Coneria Townsman (Matoya's Crystal hint)
    obj_map["57"] = 26   # Traveler from Pravoka

    # Temple of Fiends NPCs (Bats & Black Orb Pedestal)
    for bat_oid in ("58", "59", "60", "61", "62"):
        obj_map[bat_oid] = 19
    obj_map["202"] = 27  # Black Orb / Time Shrine Altar

    return obj_map


def render_merchant_sprite_16x16() -> Image.Image:
    """Return the 16x16 front-facing merchant sprite for shop interior counters."""
    grids, pal = NPC_SPRITE_SPECS[13]
    return _render_grid(grids[0], pal)


# ===========================================================================
# 5. OVERWORLD VEHICLE SPRITES (16x16: SHIP, CANOE, AIRSHIP)
# ===========================================================================

SHIP_GRID = [
    ".......KK.......",
    "......KAAK......",
    ".....KWWWWK.....",
    "....KWWWWWAK....",
    "...KWWWWWWAAK...",
    "...KWWWWWAAAK...",
    "....KWWWWWKK....",
    ".......KbK......",
    ".KKKKKKKbKKKKKK.",
    "KbbbbbbbbbbbbbbK",
    ".KBBBBbbbbBBBBK.",
    "..KBBBBBBBBBBK..",
    "...KKKKKKKKKK...",
    "..MMMMMMMMMMMM..",
    "................",
    "................",
]

CANOE_GRID = [
    "................",
    "................",
    "......KKKK......",
    ".....KHHHHK.....",
    ".....KSSSSK.....",
    ".....KMMMMK.....",
    ".KKKKKMMMMKKKKK.",
    "KbbbbbbbbbbbbbbK",
    ".KBBBBbbbbBBBBK.",
    "..KBBBBBBBBBBK..",
    "...KKKKKKKKKK...",
    "..AAAAAAAAAAAA..",
    "................",
    "................",
    "................",
    "................",
]

AIRSHIP_GRID = [
    ".....KKKKKK.....",
    "...KKYYYYYYKK...",
    "..KYYWWWWWWYYK..",
    ".KYWWAAAAAAWWYK.",
    ".KWWAAAAAAAAWWK.",
    "KKWAAYYYYYYAAWKK",
    "KGGKAAAAAAAAKGGK",
    ".KKKbbbbbbbbKKK.",
    "..KbbbbYYbbbbK..",
    "...KBBBBBBBBK...",
    "....KKKKKKKK....",
    "................",
    ".....KKKKKK.....",
    "....KDDDDDDK....",
    ".....KKKKKK.....",
    "................",
]


def generate_vehicle_sprites(assets_dir: Path) -> None:
    """Generate 16x16 overworld sprites for Ship, Canoe, and Airship."""
    veh_dir = assets_dir / "sprites" / "vehicles"
    veh_dir.mkdir(parents=True, exist_ok=True)

    ship_pal = _base_pal(
        hair_hi=Y, hair_lo=y,
        main_hi=(108, 184, 248, 255), main_lo=(52, 118, 224, 255),
        trim_hi=(224, 52, 52, 255), trim_lo=(156, 28, 32, 255),
    )
    _render_grid(SHIP_GRID, ship_pal).save(veh_dir / "ship.png")

    canoe_pal = _base_pal(
        hair_hi=(232, 82, 36, 255), hair_lo=(168, 42, 18, 255),
        main_hi=(216, 48, 44, 255), main_lo=(142, 24, 28, 255),
        trim_hi=(128, 204, 252, 255), trim_lo=(52, 128, 228, 255),
    )
    _render_grid(CANOE_GRID, canoe_pal).save(veh_dir / "canoe.png")

    airship_pal = _base_pal(
        hair_hi=Y, hair_lo=y,
        main_hi=(196, 206, 224, 255), main_lo=(116, 128, 152, 255),
        trim_hi=(216, 56, 52, 255), trim_lo=(148, 32, 32, 255),
    )
    _render_grid(AIRSHIP_GRID, airship_pal).save(veh_dir / "airship.png")


def generate_walk_and_npc_sprites(assets_dir: Path) -> None:
    """Generate all 12 class walk sheets (64x16), 30 NPC sheets (64x16), vehicles, and obj_to_gfx.json."""
    cls_dir = assets_dir / "sprites" / "classes"
    npc_dir = assets_dir / "sprites" / "npcs"
    cls_dir.mkdir(parents=True, exist_ok=True)
    npc_dir.mkdir(parents=True, exist_ok=True)

    for slug, (grids, pal) in CLASS_SPRITE_SPECS.items():
        sheet = _make_sheet(*grids, pal)
        sheet.save(cls_dir / f"{slug}_walk.png")

    for idx, (grids, pal) in enumerate(NPC_SPRITE_SPECS):
        sheet = _make_sheet(*grids, pal)
        sheet.save(npc_dir / f"gfx_{idx:02d}.png")

    generate_vehicle_sprites(assets_dir)

    obj_map = build_obj_to_gfx_map()
    (npc_dir / "obj_to_gfx.json").write_text(json.dumps(obj_map, indent=2), encoding="utf-8")


if __name__ == "__main__":
    root = Path(__file__).resolve().parent.parent
    generate_walk_and_npc_sprites(root / "assets")
    print("Generated 12 Light Warrior walk sheets and 30 NPC sheets in", root / "assets" / "sprites")
