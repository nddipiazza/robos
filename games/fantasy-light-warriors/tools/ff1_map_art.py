#!/usr/bin/env python3
"""
Tile-ID aware clean-room map renderer for Fantasy: Light Warriors.

The map grids in `data/maps/*.json` hold the original tile IDs of each map's
tileset (town = 0, castle = 1, temple = 5, plus the overworld), so a wall
corner, a room floor, a throne, a pillar and a shop sign each have their own
ID. This module paints an original 16x16 tile for each ID role and composes the
overworld landmarks (Coneria Castle, the walled town, the Temple of Fiends),
so the picture matches the collision grid tile for tile.

Used by `generate_clean_room_assets.py`; it can also be run on its own:

    python3 tools/ff1_map_art.py            # re-render the five Act I maps
"""

from __future__ import annotations

import json
import random
from pathlib import Path

from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parent.parent
TS = 16

# --- palette (NES-like) ------------------------------------------------------
BLACK = (0, 0, 0, 255)
OUTLINE = (24, 24, 32, 255)
GRASS = (64, 156, 52, 255)
GRASS_HI = (112, 204, 80, 255)
GRASS_DK = (36, 112, 36, 255)
FOREST_BG = (20, 84, 32, 255)
FOREST = (40, 128, 44, 255)
FOREST_HI = (96, 184, 68, 255)
TRUNK = (92, 56, 28, 255)
WATER = (36, 92, 212, 255)
WATER_HI = (108, 164, 248, 255)
WATER_DK = (24, 60, 164, 255)
FOAM = (216, 236, 255, 255)
RIVER = (52, 120, 228, 255)
SAND = (228, 204, 132, 255)
MOUNT_BG = (108, 80, 44, 255)
MOUNT = (164, 116, 64, 255)
MOUNT_HI = (216, 176, 112, 255)
MOUNT_DK = (72, 48, 24, 255)
SNOW = (240, 240, 248, 255)
PATH = (196, 164, 112, 255)
PATH_DK = (156, 124, 80, 255)
PATH_HI = (224, 200, 152, 255)
CFLOOR = (96, 98, 116, 255)
CFLOOR_HI = (124, 126, 146, 255)
CFLOOR_DK = (66, 68, 84, 255)
CWALL = (176, 178, 192, 255)
CWALL_HI = (220, 222, 232, 255)
CWALL_DK = (112, 114, 132, 255)
CWALL_SH = (64, 66, 82, 255)
WOOD = (132, 76, 40, 255)
WOOD_DK = (88, 48, 24, 255)
WOOD_HI = (172, 112, 60, 255)
GOLD = (236, 188, 60, 255)
GOLD_DK = (164, 116, 28, 255)
CARPET = (180, 32, 44, 255)
CARPET_DK = (120, 16, 28, 255)
ROOF = (188, 64, 40, 255)
ROOF_HI = (232, 112, 72, 255)
ROOF_DK = (120, 32, 24, 255)
HOUSE = (232, 214, 172, 255)
HOUSE_DK = (176, 152, 108, 255)
GLASS = (88, 152, 232, 255)
TFLOOR = (88, 74, 106, 255)
TFLOOR_HI = (116, 100, 136, 255)
TFLOOR_DK = (58, 48, 72, 255)
TWALL = (122, 98, 146, 255)
TWALL_HI = (156, 132, 182, 255)
TWALL_DK = (70, 54, 90, 255)
SANCTUM = (120, 38, 52, 255)
SANCTUM_DK = (80, 20, 32, 255)
DEADGRASS = (82, 96, 52, 255)
DEADGRASS_DK = (58, 68, 36, 255)
CASTLE_W = (224, 224, 232, 255)
CASTLE_SH = (156, 156, 176, 255)
CASTLE_ROOF = (52, 88, 204, 255)
CASTLE_ROOF_HI = (108, 148, 244, 255)
FLAG = (220, 40, 48, 255)


def _rng(x: int, y: int, salt: int = 0) -> random.Random:
    return random.Random((x * 73856093) ^ (y * 19349663) ^ (salt * 83492791))


def _tile(bg) -> tuple[Image.Image, ImageDraw.ImageDraw]:
    im = Image.new("RGBA", (TS, TS), bg)
    return im, ImageDraw.Draw(im)


# --- natural terrain ---------------------------------------------------------

def grass(x: int, y: int, base=GRASS, hi=GRASS_HI, dk=GRASS_DK) -> Image.Image:
    im, d = _tile(base)
    r = _rng(x, y, 1)
    for _ in range(4):
        px, py = r.randrange(1, 14), r.randrange(2, 15)
        d.point([(px, py - 1), (px + 2, py - 1)], fill=hi)
        d.point([(px + 1, py)], fill=dk)
    return im


def forest(x: int, y: int) -> Image.Image:
    im, d = _tile(FOREST_BG)
    off = (x + y) % 2
    for cx, cy in ((4, 4 + off), (12, 3 + off), (8, 10 - off), (0, 12), (16, 11)):
        d.ellipse([cx - 5, cy - 5, cx + 4, cy + 4], fill=FOREST, outline=FOREST_BG)
        d.point([(cx - 2, cy - 2), (cx - 1, cy - 3), (cx - 3, cy - 1)], fill=FOREST_HI)
    return im


def water(x: int, y: int, base=WATER) -> Image.Image:
    im, d = _tile(base)
    o = 4 if (x + y) % 2 else 0
    d.line([(1 + o, 4), (5 + o, 4)], fill=WATER_HI)
    d.line([(8 - o, 11), (12 - o, 11)], fill=WATER_HI)
    d.point([(6 + o, 5), (13 - o, 12)], fill=WATER_DK)
    return im


def mountain(x: int, y: int) -> Image.Image:
    im, d = _tile(MOUNT_BG)
    r = _rng(x, y, 3)
    peak = r.randrange(5, 11)
    d.polygon([(0, 15), (peak, 1), (15, 15)], fill=MOUNT, outline=MOUNT_DK)
    d.polygon([(peak, 1), (1, 15), (peak - 1, 15)], fill=MOUNT_HI)
    d.polygon([(peak, 1), (peak - 2, 5), (peak + 2, 5)], fill=SNOW)
    d.line([(peak + 2, 8), (peak + 5, 14)], fill=MOUNT_DK)
    return im


def cave(x: int, y: int) -> Image.Image:
    im = mountain(x, y)
    d = ImageDraw.Draw(im)
    d.pieslice([4, 7, 12, 19], 180, 360, fill=OUTLINE)
    return im


def dock(x: int, y: int) -> Image.Image:
    im = water(x, y)
    d = ImageDraw.Draw(im)
    d.rectangle([2, 0, 13, 15], fill=WOOD)
    for py in range(1, 16, 4):
        d.line([(2, py), (13, py)], fill=WOOD_DK)
    d.line([(2, 0), (2, 15)], fill=WOOD_HI)
    return im


# --- shared interior pieces --------------------------------------------------

def flagstones(x: int, y: int, base, hi, dk) -> Image.Image:
    im, d = _tile(base)
    row_off = 4 if y % 2 else 0
    d.line([(0, 0), (15, 0)], fill=dk)
    d.line([(0, 8), (15, 8)], fill=dk)
    for bx in (row_off, row_off + 8):
        d.line([(bx % 16, 1), (bx % 16, 7)], fill=dk)
        d.line([((bx + 4) % 16, 9), ((bx + 4) % 16, 15)], fill=dk)
    r = _rng(x, y, 5)
    for _ in range(3):
        d.point([(r.randrange(1, 15), r.randrange(1, 15))], fill=hi)
    return im


def brick_wall(x: int, y: int, face, hi, dk, sh, floor_below: bool, floor_above: bool) -> Image.Image:
    im, d = _tile(face)
    for row, py in enumerate(range(0, 16, 4)):
        d.line([(0, py), (15, py)], fill=dk)
        off = 0 if (row + y) % 2 == 0 else 4
        for bx in range(off, 16, 8):
            d.line([(bx, py), (bx, py + 3)], fill=dk)
        d.line([(0, py + 1), (15, py + 1)], fill=hi)
    if floor_above:
        d.rectangle([0, 0, 15, 1], fill=hi)
    if floor_below:
        d.rectangle([0, 13, 15, 15], fill=sh)
    return im


def wood_floor(x: int, y: int) -> Image.Image:
    im, d = _tile(WOOD)
    for py in (3, 7, 11, 15):
        d.line([(0, py), (15, py)], fill=WOOD_DK)
    off = 5 if y % 2 else 11
    for i, py in enumerate((0, 4, 8, 12)):
        bx = (off + i * 6) % 16
        d.line([(bx, py), (bx, py + 2)], fill=WOOD_DK)
    d.point([(2, 1), (9, 5), (4, 9), (12, 13)], fill=WOOD_HI)
    return im


def carpet(x: int, y: int, left: bool, right: bool, top: bool, bottom: bool) -> Image.Image:
    im, d = _tile(CARPET)
    for py in range(2, 16, 4):
        for px in range(2 + (py // 4) % 2 * 2, 16, 4):
            d.point([(px, py)], fill=CARPET_DK)
    if left:
        d.rectangle([0, 0, 1, 15], fill=GOLD)
    if right:
        d.rectangle([14, 0, 15, 15], fill=GOLD)
    if top:
        d.rectangle([0, 0, 15, 1], fill=GOLD)
    if bottom:
        d.rectangle([0, 14, 15, 15], fill=GOLD)
    return im


def door(bg: Image.Image, locked: bool) -> Image.Image:
    im = bg.copy()
    d = ImageDraw.Draw(im)
    d.rectangle([2, 3, 13, 15], fill=CWALL_DK)
    d.pieslice([2, 0, 13, 9], 180, 360, fill=CWALL_DK)
    d.rectangle([3, 5, 12, 15], fill=WOOD)
    d.pieslice([3, 1, 12, 9], 180, 360, fill=WOOD)
    for px in (6, 9):
        d.line([(px, 3), (px, 15)], fill=WOOD_DK)
    if locked:
        for py in (6, 11):
            d.line([(3, py), (12, py)], fill=CWALL_SH)
        d.rectangle([6, 8, 9, 11], fill=GOLD, outline=GOLD_DK)
        d.point([(7, 9), (8, 9), (7, 10)], fill=OUTLINE)
    else:
        d.point([(10, 10), (10, 11)], fill=GOLD)
    return im


def stairs(bg_color, up: bool) -> Image.Image:
    im, d = _tile(OUTLINE)
    steps = 5
    for i in range(steps):
        shade = 200 - i * 28 if up else 80 + i * 28
        col = (shade, shade, min(255, shade + 16), 255)
        py = i * 3
        d.rectangle([1, py + 1, 14, py + 3], fill=col)
    d.rectangle([0, 0, 15, 15], outline=bg_color)
    return im


def chest(bg: Image.Image) -> Image.Image:
    im = bg.copy()
    d = ImageDraw.Draw(im)
    d.rectangle([2, 5, 13, 14], fill=WOOD, outline=OUTLINE)
    d.rectangle([2, 5, 13, 8], fill=WOOD_HI, outline=OUTLINE)
    d.line([(5, 5), (5, 14)], fill=GOLD)
    d.line([(10, 5), (10, 14)], fill=GOLD)
    d.rectangle([7, 8, 8, 10], fill=GOLD, outline=GOLD_DK)
    return im


def pillar(bg: Image.Image) -> Image.Image:
    im = bg.copy()
    d = ImageDraw.Draw(im)
    d.ellipse([3, 12, 12, 15], fill=CWALL_SH)
    d.rectangle([4, 2, 11, 13], fill=CWALL)
    d.rectangle([4, 2, 6, 13], fill=CWALL_HI)
    d.rectangle([10, 2, 11, 13], fill=CWALL_DK)
    d.rectangle([3, 0, 12, 2], fill=CWALL_HI, outline=CWALL_SH)
    d.rectangle([3, 12, 12, 14], fill=CWALL_DK, outline=CWALL_SH)
    return im


def throne(bg: Image.Image) -> Image.Image:
    im = bg.copy()
    d = ImageDraw.Draw(im)
    d.rectangle([3, 0, 12, 12], fill=GOLD, outline=GOLD_DK)
    d.rectangle([5, 2, 10, 9], fill=CARPET)
    d.rectangle([2, 8, 13, 14], fill=GOLD, outline=GOLD_DK)
    d.rectangle([4, 9, 11, 12], fill=CARPET)
    d.point([(7, 0), (8, 0), (3, 0), (12, 0)], fill=SNOW)
    return im


def statue(bg: Image.Image, flip: bool = False) -> Image.Image:
    im = bg.copy()
    d = ImageDraw.Draw(im)
    d.rectangle([3, 11, 12, 15], fill=CWALL_DK, outline=CWALL_SH)
    d.ellipse([5, 2, 10, 7], fill=CWALL, outline=CWALL_SH)
    d.rectangle([5, 6, 10, 11], fill=CWALL, outline=CWALL_SH)
    wing = [(4, 4), (1, 1), (2, 8)] if not flip else [(11, 4), (14, 1), (13, 8)]
    d.polygon(wing, fill=CWALL_HI, outline=CWALL_SH)
    d.point([(7, 4), (8, 4)], fill=FLAG)
    return im


def table(bg: Image.Image, part: str) -> Image.Image:
    im = bg.copy()
    d = ImageDraw.Draw(im)
    if part == "top":
        d.rectangle([1, 4, 14, 15], fill=WOOD_HI, outline=WOOD_DK)
        d.rectangle([6, 7, 9, 10], fill=SNOW)
    else:
        d.rectangle([1, 0, 14, 10], fill=WOOD_HI, outline=WOOD_DK)
        d.rectangle([2, 10, 3, 14], fill=WOOD_DK)
        d.rectangle([12, 10, 13, 14], fill=WOOD_DK)
    return im


def candelabra(bg: Image.Image) -> Image.Image:
    im = bg.copy()
    d = ImageDraw.Draw(im)
    d.rectangle([7, 4, 8, 14], fill=GOLD)
    d.line([(3, 6), (12, 6)], fill=GOLD)
    d.rectangle([5, 13, 10, 14], fill=GOLD_DK)
    for px in (3, 7, 12):
        d.point([(px, 2), (px, 3)], fill=(255, 200, 64, 255))
        d.point([(px, 4), (px, 5)], fill=SNOW)
    return im


# --- town pieces --------------------------------------------------------------

def dirt_path(x: int, y: int) -> Image.Image:
    im, d = _tile(PATH)
    r = _rng(x, y, 7)
    for _ in range(5):
        px, py = r.randrange(1, 15), r.randrange(1, 15)
        d.point([(px, py)], fill=PATH_DK)
        d.point([(px - 1, py - 1)], fill=PATH_HI)
    return im


def roof(x: int, y: int, ridge: bool) -> Image.Image:
    im, d = _tile(ROOF)
    for py in range(0, 16, 4):
        off = 0 if (py // 4) % 2 == 0 else 2
        for px in range(off, 16, 4):
            d.arc([px - 2, py - 2, px + 2, py + 3], 0, 180, fill=ROOF_DK)
            d.point([(px, py + 1)], fill=ROOF_HI)
    if ridge:
        d.rectangle([0, 0, 15, 2], fill=ROOF_DK)
        d.line([(0, 3), (15, 3)], fill=ROOF_HI)
    return im


def house_wall(x: int, y: int, window: bool) -> Image.Image:
    im, d = _tile(HOUSE)
    d.line([(0, 0), (15, 0)], fill=ROOF_DK)
    d.line([(0, 15), (15, 15)], fill=HOUSE_DK)
    d.line([(0, 1), (0, 15)], fill=HOUSE_DK)
    if window:
        d.rectangle([4, 4, 11, 11], fill=GLASS, outline=WOOD_DK)
        d.line([(7, 4), (7, 11)], fill=WOOD_DK)
        d.line([(4, 7), (11, 7)], fill=WOOD_DK)
    else:
        d.line([(8, 1), (8, 15)], fill=HOUSE_DK)
    return im


def shop_door(x: int, y: int) -> Image.Image:
    im = house_wall(x, y, False)
    d = ImageDraw.Draw(im)
    d.rectangle([3, 2, 12, 15], fill=WOOD_DK)
    d.rectangle([4, 3, 11, 15], fill=WOOD)
    d.line([(7, 3), (7, 15)], fill=WOOD_DK)
    d.point([(10, 9)], fill=GOLD)
    return im


def _icon(d: ImageDraw.ImageDraw, kind: str) -> None:
    if kind == "WPN":
        d.line([(4, 11), (11, 4)], fill=SNOW, width=2)
        d.line([(4, 8), (7, 11)], fill=GOLD, width=2)
    elif kind == "ARM":
        d.polygon([(4, 4), (11, 4), (11, 8), (8, 12), (4, 8)], fill=GLASS, outline=SNOW)
    elif kind == "WHT":
        d.ellipse([4, 4, 11, 11], fill=SNOW, outline=GOLD)
    elif kind == "BLK":
        d.ellipse([4, 4, 11, 11], fill=OUTLINE, outline=(160, 96, 232, 255))
    elif kind == "CLN":
        d.rectangle([6, 3, 9, 12], fill=FLAG)
        d.rectangle([3, 6, 12, 9], fill=FLAG)
    elif kind == "INN":
        d.rectangle([3, 7, 12, 10], fill=SNOW)
        d.rectangle([3, 5, 5, 10], fill=GLASS)
        d.line([(3, 11), (12, 11)], fill=WOOD_DK)
    elif kind == "ITM":
        d.rectangle([7, 3, 8, 5], fill=WOOD_DK)
        d.ellipse([4, 5, 11, 12], fill=(72, 200, 112, 255), outline=SNOW)
    else:
        d.rectangle([5, 5, 10, 10], fill=GOLD)


def shop_sign(x: int, y: int, kind: str, base: Image.Image) -> Image.Image:
    im = base.copy()
    d = ImageDraw.Draw(im)
    d.rectangle([1, 2, 14, 14], fill=WOOD_DK)
    d.rectangle([2, 3, 13, 13], fill=(244, 228, 184, 255))
    _icon(d, kind)
    return im


def tree(x: int, y: int, bg: Image.Image, pine: bool) -> Image.Image:
    im = bg.copy()
    d = ImageDraw.Draw(im)
    if pine:
        d.polygon([(8, 0), (1, 12), (15, 12)], fill=FOREST, outline=FOREST_BG)
        d.polygon([(8, 0), (3, 9), (8, 9)], fill=FOREST_HI)
        d.rectangle([7, 12, 8, 15], fill=TRUNK)
    else:
        d.rectangle([7, 10, 8, 15], fill=TRUNK)
        d.ellipse([1, 0, 14, 12], fill=FOREST, outline=FOREST_BG)
        d.ellipse([3, 2, 8, 6], fill=FOREST_HI)
    return im


def flowers(x: int, y: int, bg: Image.Image) -> Image.Image:
    im = bg.copy()
    d = ImageDraw.Draw(im)
    d.ellipse([1, 3, 14, 14], fill=FOREST, outline=FOREST_BG)
    r = _rng(x, y, 9)
    for _ in range(6):
        px, py = r.randrange(3, 12), r.randrange(5, 12)
        d.point([(px, py)], fill=r.choice([FLAG, GOLD, SNOW]))
    return im


def well(x: int, y: int, bg: Image.Image) -> Image.Image:
    im = bg.copy()
    d = ImageDraw.Draw(im)
    d.ellipse([1, 3, 14, 15], fill=CWALL, outline=CWALL_SH)
    d.ellipse([4, 6, 11, 12], fill=WATER_DK)
    d.line([(2, 2), (13, 2)], fill=WOOD_DK)
    d.line([(2, 2), (2, 8)], fill=WOOD_DK)
    d.line([(13, 2), (13, 8)], fill=WOOD_DK)
    return im


def fountain(x: int, y: int, bg: Image.Image) -> Image.Image:
    im = bg.copy()
    d = ImageDraw.Draw(im)
    d.ellipse([0, 4, 15, 15], fill=CWALL, outline=CWALL_SH)
    d.ellipse([2, 6, 13, 13], fill=WATER)
    d.rectangle([7, 2, 8, 9], fill=CWALL_HI)
    d.point([(5, 1), (10, 1), (4, 3), (11, 3), (7, 0), (8, 0)], fill=FOAM)
    return im


def bridge(x: int, y: int, horizontal_planks: bool) -> Image.Image:
    im = water(x, y)
    d = ImageDraw.Draw(im)
    if horizontal_planks:
        d.rectangle([2, 0, 13, 15], fill=WOOD)
        for py in range(1, 16, 3):
            d.line([(2, py), (13, py)], fill=WOOD_DK)
        d.line([(1, 0), (1, 15)], fill=WOOD_DK)
        d.line([(14, 0), (14, 15)], fill=WOOD_DK)
    else:
        d.rectangle([0, 2, 15, 13], fill=WOOD)
        for px in range(1, 16, 3):
            d.line([(px, 2), (px, 13)], fill=WOOD_DK)
        d.line([(0, 1), (15, 1)], fill=WOOD_DK)
        d.line([(0, 14), (15, 14)], fill=WOOD_DK)
    return im


# --- map context ---------------------------------------------------------------

class MapCtx:
    def __init__(self, mdata: dict) -> None:
        self.w = int(mdata.get("width", 64))
        self.h = int(mdata.get("height", 64))
        self.grid = mdata.get("grid", [])
        self.tdefs: dict[int, dict] = {}
        raw = mdata.get("tileDefinitions", {})
        if isinstance(raw, dict):
            for k, v in raw.items():
                if isinstance(v, dict):
                    self.tdefs[int(v.get("tileId", int(str(k))))] = v
        self.triggers = {
            (int(t.get("x", 0)), int(t.get("y", 0))): t
            for t in mdata.get("doorsShopsAndTriggers", []) if isinstance(t, dict)
        }

    def tid(self, x: int, y: int) -> int:
        if 0 <= y < len(self.grid) and 0 <= x < len(self.grid[y]):
            return int(self.grid[y][x])
        return -1

    def td(self, x: int, y: int) -> dict:
        return self.tdefs.get(self.tid(x, y), {})

    def walkable(self, x: int, y: int) -> bool:
        return bool(self.td(x, y).get("walkable", False))


SHOP_KINDS = {1: "WPN", 11: "ARM", 21: "WHT", 31: "BLK", 41: "CLN", 51: "INN", 61: "ITM"}


# --- castle (tileset 1) ---------------------------------------------------------

ROOM_WALL_IDS = {0x00, 0x01, 0x02, 0x03, 0x05, 0x06, 0x08}
CASTLE_WALL_IDS = {0x30, 0x32, 0x33, 0x34, 0x35}
RUG_IDS = {0x0F, 0x10, 0x11, 0x12, 0x1C}


def _castle_floorish(ctx: MapCtx, x: int, y: int) -> bool:
    t = ctx.tid(x, y)
    return ctx.walkable(x, y) and t not in (0x21, 0x39, 0x3C)


def castle_tile(ctx: MapCtx, x: int, y: int, temple: bool = False) -> Image.Image:
    t = ctx.tid(x, y)
    td = ctx.tdefs.get(t, {})
    special = td.get("specialType")
    tele = td.get("teleportType")
    if temple:
        floor = lambda: flagstones(x, y, TFLOOR, TFLOOR_HI, TFLOOR_DK)
        wall_args = (TWALL, TWALL_HI, TWALL_DK, TFLOOR_DK)
    else:
        floor = lambda: flagstones(x, y, CFLOOR, CFLOOR_HI, CFLOOR_DK)
        wall_args = (CWALL, CWALL_HI, CWALL_DK, CWALL_SH)

    def wall() -> Image.Image:
        return brick_wall(x, y, *wall_args,
                          floor_below=_castle_floorish(ctx, x, y + 1),
                          floor_above=_castle_floorish(ctx, x, y - 1))

    if special == "treasure_chest":
        return chest(wood_floor(x, y))
    if special == "locked_door_mystic_key":
        return door(wall(), locked=True)
    if special == "open_door_or_shop":
        return door(wall(), locked=False)
    if special == "close_door":
        im = floor()
        ImageDraw.Draw(im).line([(0, 0), (15, 0)], fill=OUTLINE)
        return im
    if tele == "normal_teleport":
        up = ctx.tid(x, y) != 0x49 and not temple
        return stairs(CFLOOR if not temple else TFLOOR, up=up)
    if tele == "exit_to_overworld":
        return dirt_path(x, y)

    if t == 0x3C:
        return Image.new("RGBA", (TS, TS), BLACK)
    if t == 0x39:
        return grass(x, y, DEADGRASS, GRASS_DK, DEADGRASS_DK) if temple else grass(x, y)
    if t == 0x21:
        return grass(x, y)
    if t in CASTLE_WALL_IDS or t in ROOM_WALL_IDS:
        return wall()
    if t == 0x38:
        return pillar(floor())
    if t == 0x31:
        return floor()
    if t == 0x04 or t == 0x07:
        im = wood_floor(x, y)
        if t == 0x07:
            ImageDraw.Draw(im).line([(0, 15), (15, 15)], fill=WOOD_DK)
        return im
    if temple:
        if t in (0x55, 0x20):
            return floor()
        if t == 0x53:
            return flagstones(x, y, SANCTUM, (156, 64, 76, 255), SANCTUM_DK)
        if t == 0x40:
            im = flagstones(x, y, SANCTUM, (156, 64, 76, 255), SANCTUM_DK)
            d = ImageDraw.Draw(im)
            d.ellipse([1, 1, 14, 14], outline=GOLD)
            d.polygon([(8, 2), (3, 13), (14, 6), (2, 6), (13, 13)], outline=(255, 120, 72, 255))
            return im
        if t in (0x10, 0x11, 0x12, 0x14):
            base = flagstones(x, y, SANCTUM, (156, 64, 76, 255), SANCTUM_DK)
            return statue(base, flip=t in (0x11, 0x14))
        if ctx.walkable(x, y):
            return floor()
        return wall()
    if t in RUG_IDS:
        rug = lambda xx, yy: ctx.tid(xx, yy) in RUG_IDS
        return carpet(x, y, not rug(x - 1, y), not rug(x + 1, y), not rug(x, y - 1), not rug(x, y + 1))
    if t in (0x18, 0x1F):
        return throne(wood_floor(x, y))
    if t in (0x19, 0x1A, 0x1E, 0x20):
        return statue(wood_floor(x, y), flip=t in (0x1A, 0x20))
    if t in (0x1B, 0x1D):
        return candelabra(wood_floor(x, y))
    if t == 0x15:
        return table(wood_floor(x, y), "top")
    if t == 0x17:
        return table(wood_floor(x, y), "bottom")
    if ctx.walkable(x, y):
        return wood_floor(x, y)
    return candelabra(wood_floor(x, y))


# --- town (tileset 0) -----------------------------------------------------------

TOWN_WALL_IDS = {0x03, 0x04, 0x05, 0x0A, 0x0B, 0x0C}
TOWN_PATH_IDS = {0x10, 0x11, 0x13, 0x14, 0x38}
TOWN_WATER_IDS = {0x27, 0x28, 0x29}


def town_tile(ctx: MapCtx, x: int, y: int) -> Image.Image:
    t = ctx.tid(x, y)
    td = ctx.tdefs.get(t, {})
    special = td.get("specialType")
    g = grass(x, y)

    if special == "open_door_or_shop":
        return shop_door(x, y)
    if special == "close_door" or t in TOWN_PATH_IDS:
        return dirt_path(x, y)
    below = ctx.triggers.get((x, y + 1))
    if below and below.get("type") == "open_door_or_shop" and t not in (0x17, 0x18):
        kind = SHOP_KINDS.get(int(below.get("shopId") or 0), "SHP")
        return shop_sign(x, y, kind, house_wall(x, y, False))
    if t in (0x00, 0x47) or td.get("teleportType") == "warp_previous_floor":
        return g
    if t in (0x01, 0x02):
        im = g.copy()
        ImageDraw.Draw(im).rectangle([0, 0, 3, 15], fill=GRASS_DK)
        return im
    if t in TOWN_WALL_IDS:
        return brick_wall(x, y, CWALL, CWALL_HI, CWALL_DK, CWALL_SH,
                          floor_below=ctx.walkable(x, y + 1), floor_above=ctx.walkable(x, y - 1))
    if t == 0x0E:
        return tree(x, y, g, pine=False)
    if t == 0x0F:
        return tree(x, y, g, pine=True)
    if t == 0x17:
        return roof(x, y, ridge=True)
    if t == 0x18:
        return roof(x, y, ridge=False)
    if t in (0x19, 0x1B):
        im = roof(x, y, ridge=t == 0x19)
        d = ImageDraw.Draw(im)
        if t == 0x19:
            d.rectangle([6, 2, 9, 15], fill=CWALL)
            d.rectangle([7, 0, 8, 5], fill=GOLD)
            d.line([(5, 2), (10, 2)], fill=GOLD)
        return im
    if t == 0x1A:
        return shop_sign(x, y, "CLN", roof(x, y, ridge=False))
    if t in (0x1C, 0x1D):
        return house_wall(x, y, window=t == 0x1C)
    if 0x20 <= t <= 0x26:
        return house_wall(x, y, window=True)
    if t in TOWN_WATER_IDS:
        return water(x, y)
    if t in (0x2A, 0x2B):
        vertical_water = ctx.tid(x, y - 1) in TOWN_WATER_IDS or ctx.tid(x, y + 1) in TOWN_WATER_IDS
        return bridge(x, y, horizontal_planks=not vertical_water)
    if t == 0x2E:
        return fountain(x, y, dirt_path(x, y))
    if t == 0x30:
        return flowers(x, y, g)
    if t == 0x31:
        return well(x, y, g)
    if ctx.walkable(x, y):
        return g
    return tree(x, y, g, pine=False)


# --- overworld ------------------------------------------------------------------

OW_CASTLE_IDS = {0x01, 0x02, 0x09, 0x0A, 0x19, 0x1A, 0x2C, 0x2E, 0x3B, 0x3C, 0x3E, 0x3F}
OW_TOWN_WALL_L = {0x4B, 0x5B, 0x6B}
OW_TOWN_WALL_R = {0x4F, 0x5F, 0x6F}
OW_TOWN_IDS = {0x49, 0x3D, 0x7B, 0x7D, 0x7E, 0x7F} | OW_TOWN_WALL_L | OW_TOWN_WALL_R
OW_TEMPLE_IDS = {0x47, 0x48, 0x57, 0x58}
OW_DOCK_IDS = {0x0F, 0x1F, 0x77, 0x78, 0x79}


def _ow_is_water(ctx: MapCtx, x: int, y: int) -> bool:
    td = ctx.td(x, y)
    if ctx.tid(x, y) < 0:
        return True
    return bool(td.get("ship") or td.get("canoe")) and not td.get("walkable")


def overworld_tile(ctx: MapCtx, x: int, y: int) -> Image.Image:
    t = ctx.tid(x, y)
    td = ctx.tdefs.get(t, {})
    if t in OW_DOCK_IDS:
        return dock(x, y)
    if td.get("canoe") and not td.get("walkable"):
        return water(x, y, RIVER)
    if _ow_is_water(ctx, x, y):
        im = water(x, y)
        d = ImageDraw.Draw(im)
        if not _ow_is_water(ctx, x, y - 1):
            d.rectangle([0, 0, 15, 1], fill=FOAM)
        if not _ow_is_water(ctx, x, y + 1):
            d.rectangle([0, 14, 15, 15], fill=FOAM)
        if not _ow_is_water(ctx, x - 1, y):
            d.rectangle([0, 0, 1, 15], fill=FOAM)
        if not _ow_is_water(ctx, x + 1, y):
            d.rectangle([14, 0, 15, 15], fill=FOAM)
        return im
    if t == 0x32:
        return cave(x, y)
    if td.get("forest"):
        return forest(x, y)
    if t in OW_CASTLE_IDS or t in OW_TOWN_IDS or t in OW_TEMPLE_IDS:
        return grass(x, y)
    if not td.get("walkable"):
        return mountain(x, y)
    im = grass(x, y)
    d = ImageDraw.Draw(im)
    if _ow_is_water(ctx, x, y - 1):
        d.rectangle([0, 0, 15, 1], fill=SAND)
    if _ow_is_water(ctx, x, y + 1):
        d.rectangle([0, 14, 15, 15], fill=SAND)
    if _ow_is_water(ctx, x - 1, y):
        d.rectangle([0, 0, 1, 15], fill=SAND)
    if _ow_is_water(ctx, x + 1, y):
        d.rectangle([14, 0, 15, 15], fill=SAND)
    return im


def _find(ctx: MapCtx, ids: set[int]) -> list[tuple[int, int, int]]:
    return [(x, y, ctx.tid(x, y)) for y in range(ctx.h) for x in range(ctx.w) if ctx.tid(x, y) in ids]


def _tower(d: ImageDraw.ImageDraw, cx: int, top: int, bottom: int, half: int, flag: bool) -> None:
    d.rectangle([cx - half, top + 6, cx + half, bottom], fill=CASTLE_W, outline=OUTLINE)
    d.rectangle([cx + half - 2, top + 7, cx + half - 1, bottom - 1], fill=CASTLE_SH)
    d.polygon([(cx - half - 2, top + 7), (cx, top - 3), (cx + half + 2, top + 7)], fill=CASTLE_ROOF, outline=OUTLINE)
    d.line([(cx - 1, top - 1), (cx - half, top + 6)], fill=CASTLE_ROOF_HI)
    d.rectangle([cx - 1, top + 10, cx, top + 13], fill=OUTLINE)
    if flag:
        d.line([(cx, top - 9), (cx, top - 3)], fill=OUTLINE)
        d.polygon([(cx + 1, top - 9), (cx + 6, top - 7), (cx + 1, top - 5)], fill=FLAG)


def draw_overworld_landmarks(canvas: Image.Image, ctx: MapCtx) -> None:
    d = ImageDraw.Draw(canvas)

    # Coneria Castle: the two-tile gate (0x01, 0x02) sits at the bottom centre.
    gate = [(x, y) for x, y, t in _find(ctx, {0x01})]
    for gx, gy in gate:
        px, py = gx * TS, gy * TS
        left, right = px - TS, px + 3 * TS
        # curtain wall with crenellations across row gy
        d.rectangle([left, py + 2, right - 1, py + 15], fill=CASTLE_W, outline=OUTLINE)
        for cx in range(left, right, 4):
            d.rectangle([cx, py - 1, cx + 1, py + 2], fill=CASTLE_W, outline=OUTLINE)
        d.line([(left + 1, py + 13), (right - 2, py + 13)], fill=CASTLE_SH)
        # keep on row gy-1
        d.rectangle([px, py - TS + 2, px + 2 * TS - 1, py + 2], fill=CASTLE_W, outline=OUTLINE)
        for wx in (px + 6, px + 14, px + 22):
            d.rectangle([wx, py - 9, wx + 2, py - 5], fill=OUTLINE)
        # two tall central towers on row gy-2
        _tower(d, px + 7, py - 2 * TS + 2, py - TS + 4, 5, flag=True)
        _tower(d, px + 24, py - 2 * TS + 2, py - TS + 4, 5, flag=True)
        # corner towers on rows gy-1..gy
        _tower(d, left + 7, py - TS + 4, py + 15, 6, flag=False)
        _tower(d, right - 8, py - TS + 4, py + 15, 6, flag=False)
        # gate arch
        d.rectangle([px + 9, py + 6, px + 22, py + 15], fill=OUTLINE)
        d.pieslice([px + 9, py + 2, px + 22, py + 12], 180, 360, fill=OUTLINE)
        for lx in range(px + 11, px + 22, 3):
            d.line([(lx, py + 5), (lx, py + 15)], fill=CASTLE_SH)

    # Coneria town: walled lane south of the castle, houses on the 0x49 tiles.
    for x, y, t in _find(ctx, OW_TOWN_IDS):
        px, py = x * TS, y * TS
        if t == 0x3D:
            canvas.paste(flagstones(x, y, PATH, PATH_HI, PATH_DK), (px, py))
        elif t in OW_TOWN_WALL_L or t in OW_TOWN_WALL_R or t in (0x7B, 0x7F):
            canvas.paste(grass(x, y), (px, py))
            inner = px + 10 if t in OW_TOWN_WALL_L or t == 0x7B else px
            d.rectangle([inner, py, inner + 5, py + 15], fill=CWALL, outline=OUTLINE)
            d.line([(inner + 1, py + 8), (inner + 4, py + 8)], fill=CWALL_DK)
            if t in (0x7B, 0x7F):
                d.rectangle([px, py + 9, px + 15, py + 15], fill=CWALL, outline=OUTLINE)
        elif t in (0x7D, 0x7E):
            canvas.paste(grass(x, y), (px, py))
            d.rectangle([px, py + 9, px + 15, py + 15], fill=CWALL, outline=OUTLINE)
            post = px + 12 if t == 0x7D else px
            d.rectangle([post, py + 3, post + 3, py + 15], fill=CWALL_HI, outline=OUTLINE)
        elif t == 0x49:
            canvas.paste(grass(x, y), (px, py))
            d.polygon([(px + 1, py + 8), (px + 8, py + 1), (px + 15, py + 8)], fill=ROOF, outline=OUTLINE)
            d.rectangle([px + 3, py + 8, px + 13, py + 15], fill=HOUSE, outline=OUTLINE)
            d.rectangle([px + 7, py + 11, px + 9, py + 15], fill=WOOD_DK)
            d.rectangle([px + 4, py + 10, px + 5, py + 11], fill=GLASS)
            d.rectangle([px + 11, py + 10, px + 12, py + 11], fill=GLASS)

    # Temple of Fiends: dark ruined shrine over the 0x47/0x48 + 0x57/0x58 block.
    for tx, ty, _ in _find(ctx, {0x47}):
        px, py = tx * TS, ty * TS
        roof_col = (64, 48, 88, 255)
        stone = (120, 104, 140, 255)
        d.polygon([(px - 2, py + 12), (px + TS, py + 1), (px + 2 * TS + 1, py + 12)], fill=roof_col, outline=OUTLINE)
        d.rectangle([px, py + 12, px + 2 * TS - 1, py + 15], fill=stone, outline=OUTLINE)
        d.rectangle([px, py + TS, px + 2 * TS - 1, py + 2 * TS - 1], fill=stone, outline=OUTLINE)
        for cx in (px + 2, px + 9, px + 20, px + 27):
            d.rectangle([cx, py + TS + 1, cx + 2, py + 2 * TS - 2], fill=(168, 152, 188, 255))
        d.rectangle([px + 12, py + TS + 3, px + 19, py + 2 * TS - 1], fill=OUTLINE)
        d.ellipse([px + 13, py + 4, px + 18, py + 9], fill=(232, 72, 64, 255), outline=OUTLINE)


# --- entry points ---------------------------------------------------------------

def render_map(map_json_path: Path, out_png_path: Path, theme: str) -> None:
    mdata = json.loads(Path(map_json_path).read_text(encoding="utf-8"))
    ctx = MapCtx(mdata)
    canvas = Image.new("RGBA", (ctx.w * TS, ctx.h * TS), BLACK)
    for y in range(ctx.h):
        for x in range(ctx.w):
            if theme == "overworld":
                im = overworld_tile(ctx, x, y)
            elif theme == "town":
                im = town_tile(ctx, x, y)
            else:
                im = castle_tile(ctx, x, y, temple=theme == "temple")
            canvas.paste(im, (x * TS, y * TS))
    if theme == "overworld":
        draw_overworld_landmarks(canvas, ctx)
    out_png_path = Path(out_png_path)
    out_png_path.parent.mkdir(parents=True, exist_ok=True)
    canvas.save(out_png_path)


ACT1_MAPS = [
    ("map_00_coneria.json", "coneria.png", "town"),
    ("map_08_coneria_castle_1f.json", "coneria_castle_1f.png", "castle"),
    ("map_24_coneria_castle_2f.json", "coneria_castle_2f.png", "castle"),
    ("map_12_temple_of_fiends_present.json", "temple_of_fiends.png", "temple"),
    ("overworld_coneria.json", "overworld_coneria.png", "overworld"),
]


def render_act1_maps() -> None:
    for src, dst, theme in ACT1_MAPS:
        src_path = ROOT / "data" / "maps" / src
        if src_path.exists():
            render_map(src_path, ROOT / "assets" / "maps" / dst, theme)


if __name__ == "__main__":
    render_act1_maps()
    print("Rendered", ", ".join(dst for _, dst, _ in ACT1_MAPS))
