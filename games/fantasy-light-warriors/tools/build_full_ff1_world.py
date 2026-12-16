#!/usr/bin/env python3
"""
Full World Builder & Clean-Room Map Renderer for RobOS Fantasy: Light Warriors.

Builds all 61 interior maps (Towns, Castles, Caves, Shrines, Towers, Temple of Fiends Revisited)
plus the complete 256x256 Overworld map, master map_registry.json, and all clean-room 16x16
pixel-art map PNGs.
"""

from __future__ import annotations

import json
import re
import sys
from pathlib import Path
from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parent.parent
SRC_DIR = Path("/home/ndipiazza/Downloads/ff1/map_grids")
DATA_MAPS = ROOT / "data" / "maps"
ASSETS_MAPS = ROOT / "assets" / "maps"
TS = 16

sys.path.insert(0, str(Path(__file__).resolve().parent))
import ff1_map_art as art

# Existing handcrafted Act I map filenames (preserved so existing scenes & tests keep exact paths)
ACT1_IMAGE_NAMES = {
    0: "coneria.png",
    8: "coneria_castle_1f.png",
    12: "temple_of_fiends.png",
    24: "coneria_castle_2f.png",
}
ACT1_SCENE_NAMES = {
    0: "Coneria",
    8: "ConeriaCastle1F",
    12: "TempleOfFiends",
    24: "ConeriaCastle2F",
}

SPEAKER_BY_OID = {
    1: "King of Coneria",
    2: "Garland",
    3: "Princess Sara",
    4: "Bikke the Pirate",
    5: "Elf Doctor",
    6: "Elf Prince",
    7: "Astos",
    8: "Nerrick",
    9: "Smyth",
    10: "Matoya",
    11: "Dr. Unne",
    12: "Vampire",
    13: "Sarda",
    14: "Bahamut",
    15: "Lefeinish Elder",
    16: "Submarine Girl",
    17: "Robot",
    18: "Princess Sara",
    19: "Fairy",
    20: "Titan",
    21: "Lukahn",
    24: "Garland",
    25: "Garland",
    26: "Chaos",
    27: "Lich",
    28: "Kary",
    29: "Kraken",
    30: "Tiamat",
    202: "Black Orb",
}


def _slugify(name: str) -> str:
    return re.sub(r"[^a-z0-9]+", "_", name.lower()).strip("_")


def _theme_for_map(mid: int, name: str, tileset_id: int) -> tuple[str, str, int, int]:
    """Return (theme, music_path, encounter_tier, battle_backdrop_idx)."""
    nl = name.lower()
    if mid in (0, 1, 2, 3, 4, 5, 6, 7):
        return ("town", "res://assets/music/7_-_town.mp3", 0, 2)
    if mid in (8, 9, 10, 11, 24, 25, 26):
        tier = 0 if mid in (8, 9, 24) else (2 if mid == 10 else 4)
        return ("castle", "res://assets/music/3_-_cornelia_castle.mp3", tier, 4)
    if mid in (12, 52, 53, 54, 55, 56, 57, 58, 59):
        tier = 1 if mid == 12 else 8
        return ("temple", "res://assets/music/5_-_temple_of_chaos.mp3", tier, 1)
    if "volcano" in nl:
        return ("volcano", "res://assets/music/11_-_dungeon.mp3", 5, 1)
    if "ice" in nl:
        return ("ice", "res://assets/music/11_-_dungeon.mp3", 5, 1)
    if "sea shrine" in nl:
        return ("sea", "res://assets/music/11_-_dungeon.mp3", 6, 1)
    if "sky castle" in nl or "mirage" in nl:
        return ("sky", "res://assets/music/5_-_temple_of_chaos.mp3", 7, 5)
    if mid in (16, 17, 19, 20, 21, 39):
        return ("cave", "res://assets/music/7_-_town.mp3", 0, 1)
    if "marsh" in nl:
        return ("marsh", "res://assets/music/11_-_dungeon.mp3", 2, 1)
    if "earth" in nl or "titan" in nl or "waterfall" in nl:
        tier = 3 if "earth" in nl else (4 if "titan" in nl else 6)
        return ("cave", "res://assets/music/11_-_dungeon.mp3", tier, 1)
    return ("cave", "res://assets/music/11_-_dungeon.mp3", 3, 1)


# Theme palettes for fast cached dungeon tile rendering
THEME_PALETTES = {
    "cave": ((84, 68, 54, 255), (108, 88, 70, 255), (54, 42, 32, 255), (124, 96, 72, 255), (154, 122, 94, 255), (72, 52, 38, 255)),
    "marsh": ((62, 86, 68, 255), (84, 114, 90, 255), (38, 56, 44, 255), (82, 112, 86, 255), (108, 144, 112, 255), (46, 68, 50, 255)),
    "volcano": ((96, 46, 38, 255), (128, 64, 48, 255), (62, 26, 22, 255), (146, 56, 42, 255), (192, 84, 52, 255), (88, 30, 24, 255)),
    "ice": ((124, 168, 208, 255), (164, 208, 242, 255), (76, 112, 152, 255), (158, 204, 238, 255), (212, 238, 252, 255), (88, 128, 172, 255)),
    "sea": ((44, 92, 138, 255), (68, 126, 178, 255), (26, 56, 92, 255), (64, 128, 168, 255), (104, 172, 212, 255), (34, 72, 108, 255)),
    "sky": ((124, 128, 168, 255), (164, 170, 212, 255), (78, 82, 116, 255), (168, 174, 214, 255), (214, 220, 248, 255), (96, 102, 142, 255)),
}


def _render_dungeon_map_fast(mdata: dict, out_path: Path, theme: str) -> None:
    """Fast tile-cached pixel-art renderer for caves, shrines, volcanos, ice caves, sky castle."""
    grid = mdata["grid"]
    h = len(grid)
    w = len(grid[0]) if h else 0
    tdefs = {int(v.get("tileId", int(k))): v for k, v in mdata.get("tileDefinitions", {}).items()}
    tp_map = {(int(t["x"]), int(t["y"])): str(t.get("type", "")) for t in mdata.get("teleports", []) if isinstance(t, dict)}
    fl, fl_hi, fl_dk, wl, wl_hi, wl_dk = THEME_PALETTES.get(theme, THEME_PALETTES["cave"])

    floor_tiles = [art.flagstones(i, 0, fl, fl_hi, fl_dk) for i in range(4)]
    wall_tile = art.brick_wall(0, 0, wl, wl_hi, wl_dk, art.OUTLINE, floor_below=True, floor_above=False)
    void_tile = Image.new("RGBA", (TS, TS), art.BLACK)
    chest_tile = art.chest(floor_tiles[0])
    door_tile = art.door(wall_tile, locked=False)
    locked_tile = art.door(wall_tile, locked=True)
    stairs_up = art.stairs(fl, up=True)
    stairs_dn = art.stairs(fl, up=False)
    lava_tile = art.water(0, 0, (216, 72, 32, 255)) if theme == "volcano" else art.water(0, 0)

    canvas = Image.new("RGBA", (w * TS, h * TS), art.BLACK)
    for y in range(h):
        row = grid[y]
        for x in range(w):
            tid = int(row[x]) & 0x7F
            td = tdefs.get(tid, {})
            sp = str(td.get("specialType", td.get("special", "")) or "")
            tt = tp_map.get((x, y), "")
            if sp == "treasure_chest":
                im = chest_tile
            elif sp == "locked_door_mystic_key":
                im = locked_tile
            elif sp == "open_door_or_shop":
                im = door_tile
            elif tt == "normal_teleport":
                im = stairs_dn
            elif tt in ("warp_previous_floor", "exit_to_overworld"):
                im = stairs_up
            elif sp == "damage_tile" or (theme == "volcano" and tid in (0x24, 0x25, 0x26)):
                im = lava_tile
            elif bool(td.get("walkable", False)):
                im = floor_tiles[(x + y) & 3]
            elif tid == 0x3C or tid == 0x00 and not bool(td.get("walkable", True)):
                im = void_tile
            else:
                im = wall_tile
            canvas.paste(im, (x * TS, y * TS))

    out_path.parent.mkdir(parents=True, exist_ok=True)
    canvas.save(out_path)


def _render_overworld_256(ow_data: dict, out_path: Path) -> None:
    """Fast cached renderer for the full 256x256 FF1 World Map (4096x4096 px)."""
    grid = ow_data["grid"]
    h = len(grid)
    w = len(grid[0]) if h else 0
    tdefs = {int(v.get("tileId", int(k))): v for k, v in ow_data.get("tileDefinitions", {}).items()}

    # Pre-render reusable 16x16 terrain tiles for speed
    grass_v = [art.grass(i, 0) for i in range(4)]
    forest_v = [art.forest(i, 0) for i in range(2)]
    water_v = [art.water(i, 0) for i in range(4)]
    river_tile = art.water(0, 0, art.RIVER)
    mount_tile = art.mountain(0, 0)
    desert_tile = art.flagstones(0, 0, art.SAND, (244, 226, 162, 255), (192, 166, 98, 255))
    marsh_tile = art.grass(0, 0, (96, 128, 72, 255), (124, 156, 92, 255), (62, 86, 46, 255))
    road_tile = art.flagstones(0, 0, art.PATH, art.PATH_HI, art.PATH_DK)
    dock_tile = art.wood_floor(0, 0)

    # Landmark icon tiles
    town_house = grass_v[0].copy()
    td_draw = ImageDraw.Draw(town_house)
    td_draw.polygon([(1, 8), (8, 1), (15, 8)], fill=art.ROOF, outline=art.OUTLINE)
    td_draw.rectangle([3, 8, 13, 15], fill=art.HOUSE, outline=art.OUTLINE)
    td_draw.rectangle([7, 11, 9, 15], fill=art.WOOD_DK)
    td_draw.rectangle([4, 10, 5, 11], fill=art.GLASS)
    td_draw.rectangle([11, 10, 12, 11], fill=art.GLASS)

    castle_tile = grass_v[0].copy()
    cd = ImageDraw.Draw(castle_tile)
    cd.rectangle([1, 4, 14, 15], fill=art.CASTLE_W, outline=art.OUTLINE)
    cd.polygon([(2, 4), (5, 0), (8, 4)], fill=art.CASTLE_ROOF, outline=art.OUTLINE)
    cd.polygon([(8, 4), (11, 0), (14, 4)], fill=art.CASTLE_ROOF, outline=art.OUTLINE)
    cd.rectangle([6, 9, 10, 15], fill=art.OUTLINE)

    cave_tile = mount_tile.copy()
    cv = ImageDraw.Draw(cave_tile)
    cv.pieslice([3, 6, 13, 16], 180, 360, fill=art.OUTLINE)
    cv.rectangle([4, 11, 12, 15], fill=art.OUTLINE)

    temple_tile = grass_v[0].copy()
    tm = ImageDraw.Draw(temple_tile)
    tm.polygon([(1, 7), (8, 1), (15, 7)], fill=(76, 54, 108, 255), outline=art.OUTLINE)
    tm.rectangle([2, 7, 14, 15], fill=(128, 112, 152, 255), outline=art.OUTLINE)
    tm.rectangle([6, 10, 10, 15], fill=art.OUTLINE)

    bridge_tile = river_tile.copy()
    br = ImageDraw.Draw(bridge_tile)
    br.rectangle([2, 0, 13, 15], fill=art.WOOD, outline=art.OUTLINE)
    for by in range(2, 15, 3):
        br.line([(3, by), (12, by)], fill=art.WOOD_DK)

    # Map entrance coords to icon kind
    ent_kind: dict[tuple[int, int], str] = {}
    for tp in ow_data.get("teleports", []):
        tn = str(tp.get("targetMapName", "")).lower()
        pos = (int(tp["x"]), int(tp["y"]))
        if "castle" in tn or "tower" in tn:
            ent_kind[pos] = "castle"
        elif "temple" in tn or "shrine" in tn:
            ent_kind[pos] = "temple"
        elif "cave" in tn or "tunnel" in tn or "waterfall" in tn or "cardia" in tn or "bahamut" in tn or "volcano" in tn:
            ent_kind[pos] = "cave"
        else:
            ent_kind[pos] = "town"

    canvas = Image.new("RGBA", (w * TS, h * TS), art.WATER)
    for y in range(h):
        row = grid[y]
        for x in range(w):
            tid = int(row[x]) & 0x7F
            td = tdefs.get(tid, {})
            if (x, y) in ent_kind:
                k = ent_kind[(x, y)]
                im = town_house if k == "town" else (castle_tile if k == "castle" else (temple_tile if k == "temple" else cave_tile))
            elif (x, y) in ((152, 152), (153, 152)):
                im = bridge_tile
            elif bool(td.get("dock", False)):
                im = dock_tile
            elif bool(td.get("ship", False)):
                im = water_v[(x + y) & 3]
            elif bool(td.get("canoe", False)):
                im = river_tile
            elif bool(td.get("forest", False)):
                im = forest_v[(x + y) & 1]
            elif str(td.get("special", "")) in ("floater_airship", "caravan", "need_chime") or tid in (0x36, 0x37, 0x45, 0x46):
                im = desert_tile
            elif tid == 0x3D:
                im = road_tile
            elif tid in (0x54, 0x55):
                im = marsh_tile
            elif bool(td.get("walkable", False)):
                im = grass_v[(x + y) & 3]
            else:
                im = mount_tile
            canvas.paste(im, (x * TS, y * TS))

    out_path.parent.mkdir(parents=True, exist_ok=True)
    canvas.save(out_path)


def _clean_dialogue_text(text: str) -> str:
    return re.sub(r"\s+", " ", text.replace("\n", " ")).strip()


def build_all() -> None:
    DATA_MAPS.mkdir(parents=True, exist_ok=True)
    ASSETS_MAPS.mkdir(parents=True, exist_ok=True)

    # 1. Load full 256x256 overworld and build overworld_world.json
    ow_src = json.loads((SRC_DIR / "overworld_256x256.json").read_text(encoding="utf-8"))
    ow_teleports = []
    ow_exit_by_map: dict[int, tuple[int, int]] = {}
    for tp in ow_src.get("entranceTeleports", []):
        mid = int(tp["targetMapId"])
        x, y = int(tp["x"]), int(tp["y"])
        scene = ACT1_SCENE_NAMES.get(mid, "DynamicMap")
        ow_teleports.append({
            "x": x,
            "y": y,
            "type": "enter_map",
            "targetMapId": mid,
            "targetMapName": tp.get("targetMapName", ""),
            "targetScene": scene,
            "targetX": int(tp.get("targetX", 16)),
            "targetY": int(tp.get("targetY", 21)),
        })
        # Prefer first entrance's south neighbor as overworld return tile
        if mid not in ow_exit_by_map:
            ow_exit_by_map[mid] = (x, min(255, y + 1))

    # Override exact Act I return tiles (matching FF1 NES road tiles)
    ow_exit_by_map[0] = (153, 162)    # Coneria Town road
    ow_exit_by_map[8] = (153, 160)    # Coneria Castle road
    ow_exit_by_map[12] = (130, 124)   # Temple of Fiends entrance

    ow_out = {
        "name": "World Map",
        "width": ow_src["width"],
        "height": ow_src["height"],
        "tileSize": 16,
        "tileDefinitions": ow_src["tileDefinitions"],
        "teleports": ow_teleports,
        "npcs": [],
        "chests": [],
        "doorsShopsAndTriggers": [],
        "grid": ow_src["grid"],
    }
    (DATA_MAPS / "overworld_world.json").write_text(json.dumps(ow_out), encoding="utf-8")
    print(f"Wrote overworld_world.json ({ow_out['width']}x{ow_out['height']}, {len(ow_teleports)} entrances)")

    # 2. Export all 61 interior maps + build map_registry.json
    registry: dict[str, dict] = {}
    for src_path in sorted(SRC_DIR.glob("map_*.json")):
        mdata = json.loads(src_path.read_text(encoding="utf-8"))
        mid = int(mdata["mapId"])
        mname = str(mdata["name"])
        slug = _slugify(mname)
        dst_json_name = src_path.name
        dst_json = DATA_MAPS / dst_json_name
        img_name = ACT1_IMAGE_NAMES.get(mid, f"map_{mid:02d}_{slug}.png")
        dst_img = ASSETS_MAPS / img_name
        theme, music_path, enc_tier, btl_bg = _theme_for_map(mid, mname, int(mdata.get("tilesetId", 0)))

        # Preserve handcrafted Act I JSONs (0, 8, 12, 24) if already present!
        if mid in ACT1_IMAGE_NAMES and dst_json.exists():
            mdata_final = json.loads(dst_json.read_text(encoding="utf-8"))
        else:
            # Clean NPC dialogues & assign authentic speaker names
            for npc in mdata.get("npcs", []):
                oid = int(npc.get("objectId", 0))
                if "speaker" not in npc:
                    npc["speaker"] = SPEAKER_BY_OID.get(oid, "Townsfolk" if theme == "town" else ("Guard" if theme == "castle" else "Traveler"))
                cleaned = {}
                for dk, dv in npc.get("dialogues", {}).items():
                    cleaned[dk] = _clean_dialogue_text(str(dv))
                npc["dialogues"] = cleaned
            mdata_final = mdata
            dst_json.write_text(json.dumps(mdata_final), encoding="utf-8")

        # Render map PNG if not already an Act I custom-rendered map
        if not (mid in ACT1_IMAGE_NAMES and dst_img.exists()):
            if theme == "town":
                art.render_map(dst_json, dst_img, "town")
            elif theme in ("castle", "temple"):
                art.render_map(dst_json, dst_img, theme)
            else:
                _render_dungeon_map_fast(mdata_final, dst_img, theme)

        ow_ret = ow_exit_by_map.get(mid, (153, 162))
        registry[str(mid)] = {
            "mapId": mid,
            "name": mname,
            "slug": slug,
            "scene": ACT1_SCENE_NAMES.get(mid, "DynamicMap"),
            "jsonPath": f"res://data/maps/{dst_json_name}",
            "imagePath": f"res://assets/maps/{img_name}",
            "musicPath": music_path,
            "theme": theme,
            "encounterTier": enc_tier,
            "battleBackdrop": btl_bg,
            "overworldExit": [ow_ret[0], ow_ret[1]],
        }

    (DATA_MAPS / "map_registry.json").write_text(json.dumps(registry, indent=2) + "\n", encoding="utf-8")
    print(f"Exported & rendered {len(registry)} interior maps + map_registry.json")

    # 3. Render full 256x256 World Map PNG
    _render_overworld_256(ow_out, ASSETS_MAPS / "overworld_world.png")
    print("Rendered full 256x256 overworld_world.png (4096x4096)")


if __name__ == "__main__":
    build_all()
