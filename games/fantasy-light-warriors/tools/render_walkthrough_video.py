#!/usr/bin/env python3
"""
Fast Pixel-Perfect Walkthrough Video & Storyboard Renderer for
Fantasy: Light Warriors (`games/fantasy-light-warriors`).

Reads `tests/e2e/reports/walkthrough_no_battles_trace.json` produced by the
headless `test_walkthrough_full_game.gd` run and renders:
  1. `tests/e2e/reports/videos/full_walkthrough_no_battles.mp4` (1024x960, 15fps)
  2. `tests/e2e/reports/walkthrough_no_battles_storyboard.png` (5x5 milestone grid)
"""

from __future__ import annotations

import json
import shutil
import subprocess
import tempfile
from pathlib import Path
from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parent.parent
TRACE_PATH = ROOT / "tests" / "e2e" / "reports" / "walkthrough_no_battles_trace.json"
OUT_MP4 = ROOT / "tests" / "e2e" / "reports" / "videos" / "full_walkthrough_no_battles.mp4"
OUT_BOARD = ROOT / "tests" / "e2e" / "reports" / "walkthrough_no_battles_storyboard.png"

VW, VH = 512, 480  # 16x15 tiles at 2x (32px/tile) -> matches FF1MapScene.gd


def main() -> None:
    trace = json.loads(TRACE_PATH.read_text(encoding="utf-8"))
    reg = json.loads((ROOT / "data" / "maps" / "map_registry.json").read_text(encoding="utf-8"))
    obj_to_gfx = json.loads((ROOT / "assets" / "sprites" / "npcs" / "obj_to_gfx.json").read_text(encoding="utf-8"))

    map_cache: dict[int, Image.Image] = {}
    npc_cache: dict[int, Image.Image] = {}
    hero_cache: dict[str, Image.Image] = {}
    veh_cache = {
        v: Image.open(ROOT / f"assets/sprites/vehicles/{v}.png").convert("RGBA")
        for v in ("ship", "canoe", "airship")
    }

    def get_npc_spr(gid: int) -> Image.Image:
        gid = gid % 30
        if gid not in npc_cache:
            npc_cache[gid] = Image.open(ROOT / f"assets/sprites/npcs/gfx_{gid:02d}.png").convert("RGBA").crop((0, 0, 16, 16))
        return npc_cache[gid]

    def get_hero_spr(slug: str) -> Image.Image:
        if slug not in hero_cache:
            hero_cache[slug] = Image.open(ROOT / f"assets/sprites/classes/{slug}_walk.png").convert("RGBA").crop((0, 0, 16, 16))
        return hero_cache[slug]

    def get_map_img(mid: int) -> Image.Image:
        if mid in map_cache:
            return map_cache[mid]
        if mid == -1:
            im = Image.open(ROOT / "assets/maps/overworld_world.png").convert("RGBA")
        else:
            entry = reg[str(mid)]
            img_rel = entry["imagePath"].replace("res://", "")
            json_rel = entry["jsonPath"].replace("res://", "")
            im = Image.open(ROOT / img_rel).convert("RGBA").copy()
            mdata = json.loads((ROOT / json_rel).read_text(encoding="utf-8"))
            for npc in mdata.get("npcs", []):
                oid = int(npc.get("objectId", 0))
                if oid == 0:
                    continue
                gid = int(obj_to_gfx.get(str(oid), oid % 30)) % 30
                ns = get_npc_spr(gid)
                im.paste(ns, (int(npc["x"]) * 16, int(npc["y"]) * 16), ns)
        map_cache[mid] = im
        return im

    frames = trace.get("trace_frames", [])
    milestone_imgs: list[tuple[str, Image.Image]] = []
    OUT_MP4.parent.mkdir(parents=True, exist_ok=True)

    with tempfile.TemporaryDirectory() as tmpdir:
        tmp = Path(tmpdir)
        idx = 0
        for fr in frames:
            mid = int(fr["map_id"])
            hx, hy = int(fr["x"]), int(fr["y"])
            veh = str(fr.get("veh", "walk"))
            slug = str(fr.get("slug", "fighter"))
            banner = str(fr.get("banner", ""))
            hold = int(fr.get("hold", 1))
            mname = str(fr.get("map", "")).upper().replace("_", " ")
            steps = int(fr.get("steps", 0))
            orbs = int(fr.get("orbs", 0))

            m_im = get_map_img(mid)
            mw, mh = m_im.size
            # Crop 256x240 centered on hero (16x15 tiles at 16px), then scale 2x to 512x480
            cx = hx * 16 + 8
            cy = hy * 16 + 8
            x0, y0 = cx - 128, cy - 120
            view = Image.new("RGBA", (256, 240), (0, 0, 0, 255))
            src_x0 = max(0, x0)
            src_y0 = max(0, y0)
            src_x1 = min(mw, x0 + 256)
            src_y1 = min(mh, y0 + 240)
            if src_x1 > src_x0 and src_y1 > src_y0:
                crop = m_im.crop((src_x0, src_y0, src_x1, src_y1))
                view.paste(crop, (src_x0 - x0, src_y0 - y0))

            spr = veh_cache[veh] if veh in veh_cache else get_hero_spr(slug)
            view.paste(spr, (128 - 8, 120 - 8), spr)
            big = view.resize((VW, VH), Image.Resampling.NEAREST)
            d = ImageDraw.Draw(big)

            # Top NES HUD bar
            d.rectangle([8, 8, VW - 9, 36], fill=(0, 20, 108, 235), outline=(248, 248, 252, 255), width=2)
            d.text((16, 16), f"{mname[:24]}  |  STEPS: {steps}  |  ORBS: {orbs}/4  |  {veh.upper()}", fill=(248, 248, 252, 255))

            if banner:
                d.rectangle([12, VH - 56, VW - 13, VH - 12], fill=(0, 20, 108, 240), outline=(252, 224, 72, 255), width=2)
                d.text((22, VH - 42), banner[:62], fill=(252, 224, 72, 255))
                milestone_imgs.append((banner, big.copy()))

            fpath = tmp / f"f_{idx:05d}.png"
            big.convert("RGB").save(fpath)
            idx += 1
            for _ in range(hold - 1):
                shutil.copyfile(fpath, tmp / f"f_{idx:05d}.png")
                idx += 1

        ffmpeg_bin = shutil.which("ffmpeg") or "/usr/bin/ffmpeg"
        subprocess.run(
            [
                ffmpeg_bin, "-y", "-loglevel", "error",
                "-framerate", "15",
                "-i", str(tmp / "f_%05d.png"),
                "-vf", "scale=1024:960:flags=neighbor",
                "-c:v", "libx264", "-pix_fmt", "yuv420p", "-crf", "20",
                str(OUT_MP4),
            ],
            check=True,
        )

    # Save 5x5 milestone storyboard contact sheet
    if milestone_imgs:
        tw, th = 256, 240
        cols, rows = 5, (len(milestone_imgs) + 4) // 5
        board = Image.new("RGB", (cols * tw, rows * th), (10, 14, 28))
        for i, (_, im) in enumerate(milestone_imgs):
            r, c = divmod(i, cols)
            board.paste(im.resize((tw, th), Image.Resampling.NEAREST).convert("RGB"), (c * tw, r * th))
        board.save(OUT_BOARD)

    print(f"Encoded {idx} frames -> {OUT_MP4} ({OUT_MP4.stat().st_size // 1024} KB)")
    print(f"Saved {len(milestone_imgs)}-milestone storyboard -> {OUT_BOARD}")


if __name__ == "__main__":
    main()
