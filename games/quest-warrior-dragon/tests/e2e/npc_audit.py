#!/usr/bin/env python3
"""NPC audit: talk to every NPC in every relevant game state and compare with the original.

Boots this game (Quest: Warrior Dragon) and the original project it was built from
(github.com/nddipiazza/dragon-warrior, checked out with --orig) under Xvfb. For each scene
and game state it:

  1. finds every NPC by teleporting the camera across the map and reading GET /screen,
  2. stands next to each NPC (or across its counter), turns to face it with a key press,
     opens the command menu and picks TALK with real inputs,
  3. reads every dialogue page (choosing NO at YES/NO prompts, closing shops) and
     screenshots the first page.

It then matches NPCs between the two games by speaker and dialogue, checks the
state-specific rules (Gwaelin rescued, Dragonlord defeated, King's first audience) and
writes reports/npc_audit/report.md + report.html with side-by-side screenshots.

    python3 tests/e2e/npc_audit.py                       # everything
    python3 tests/e2e/npc_audit.py --scenes Brecconary,Kol --states default

Exit code 1 when an NPC cannot be talked to, an original NPC is missing from this game,
or a state rule fails.
"""
from __future__ import annotations

import argparse
import html
import json
import os
import queue
import re
import shutil
import signal
import subprocess
import sys
import threading
import time
import traceback
import urllib.error
import urllib.request
from pathlib import Path

GAME_DIR = Path(__file__).resolve().parents[2]
DEFAULT_ORIG = Path.home() / "source" / "dragon-warrior"
DEFAULT_OUT = GAME_DIR / "tests" / "e2e" / "reports" / "npc_audit"

SCENE_MAP_KEYS = {
    "ThroneRoom": "tantegel-castle-2f",
    "Castle1F": "tantegel-castle-1f",
    "TantegelBasement": "tantegel-castle-b1",
    "Brecconary": "brecconary-1f",
    "Garinham": "garinham-1f",
    "Kol": "kol-1f",
    "Rimuldar": "rimuldar-1f",
    "Cantlin": "cantlin-1f",
    "Hauksness": "hauksness-1f",
    "SwampCave": "swamp-cave-b1",
    "CharlockThroneRoom": "charlock-castle-b7",
    "StaffOfRainCave": "northern-cave-b1",
    "RainbowDropCave": "southern-cave-b1",
}
TOWNS = ["Brecconary", "Garinham", "Kol", "Rimuldar", "Cantlin", "Hauksness"]

# state -> (games it runs in, scenes, flags set through set_game_state before the scene loads)
STATES = {
    "default": (("orig", "cur"), list(SCENE_MAP_KEYS), {}),
    "king_intro": (("orig", "cur"), ["ThroneRoom"], None),
    "gwaelin_rescued": (("orig", "cur"), ["ThroneRoom", "SwampCave"],
                        {"gwaelin_rescued": True, "gwaelin_returned": False}),
    "dragonlord_defeated": (("cur",), TOWNS + ["Castle1F", "ThroneRoom", "CharlockThroneRoom"],
                            {"dragonlord_defeated": True}),
}

DIRS = {"up": (0, -1), "down": (0, 1), "left": (-1, 0), "right": (1, 0)}
OPPOSITE = {"up": "down", "down": "up", "left": "right", "right": "left"}
COUNTER_TILES = {8, 64, 66}
SHOP_TEXT = "WHAT DOST THOU WANT?"
NO_ONE = "There is no one there."
VIEW_W, VIEW_H = 18, 16


# ── HTTP ────────────────────────────────────────────────────────────────────────

def _req(port: int, path: str, body: dict | None = None, timeout: float = 10.0):
    data = None if body is None else json.dumps(body).encode()
    req = urllib.request.Request(f"http://127.0.0.1:{port}{path}", data=data,
                                 headers={"Content-Type": "application/json"},
                                 method="GET" if body is None else "POST")
    try:
        with urllib.request.urlopen(req, timeout=timeout) as r:
            return json.loads(r.read().decode() or "{}")
    except urllib.error.HTTPError as exc:
        detail = exc.read().decode(errors="replace")[:200]
        raise RuntimeError(f"{path} {json.dumps(body) if body else ''} -> HTTP {exc.code}: {detail}") from None


class Game:
    """One Godot process on its own Xvfb display."""

    def __init__(self, kind: str, project: Path, display: int, port: int, log_dir: Path):
        self.kind, self.project, self.display, self.port = kind, project, display, port
        self.log_dir = log_dir
        self.proc: subprocess.Popen | None = None
        self.scene = ""

    def launch(self, scene: str, intro_done: bool = True, tile: tuple | None = None) -> None:
        self.scene = scene
        # Dummy audio driver: silent for both games (the original has no --mute flag).
        args = ["godot4", "--audio-driver", "Dummy", "--path", str(self.project), "--position", "0,0",
                "res://scenes/DebugLaunch.tscn", "--", "--scene", scene,
                f"--web-service-port={self.port}", "--hero-name", "Hero"]
        if self.kind == "cur":
            args.append("--mute")
        if intro_done:
            args.append("--king-intro-done")
        if tile:
            args += ["--tile", f"{tile[0]},{tile[1]}"]
        env = dict(os.environ, DISPLAY=f":{self.display}")
        log = open(self.log_dir / f"{self.kind}-{scene}.log", "a")
        self.proc = subprocess.Popen(args, env=env, stdout=log, stderr=subprocess.STDOUT,
                                     start_new_session=True)
        for _ in range(80):
            try:
                if _req(self.port, "/health", timeout=1).get("status") == "ok":
                    break
            except Exception:
                pass
            time.sleep(0.25)
        else:
            raise RuntimeError(f"{self.kind} {scene}: web service never came up")
        self.wait_scene(scene)

    def in_scene(self, scene: str) -> bool:
        st = self.state()
        return ((st.get("scene_shown") or {}).get("path", "").endswith(f"/{scene}.tscn")
                and not (st.get("battle") or {}).get("is_battle"))

    def ensure_scene(self) -> None:
        """Walking onto an edge tile or a stair leaves the map; come back before going on."""
        if self.scene and not self.in_scene(self.scene):
            self.command("load_scene", path=f"res://scenes/{self.scene}.tscn")
            time.sleep(0.8)
            self.wait_scene(self.scene)

    def wait_scene(self, scene: str, timeout: float = 15.0) -> None:
        end = time.time() + timeout
        while time.time() < end:
            try:
                st = self.state()
                path = (st.get("scene_shown") or {}).get("path", "")
                if path.endswith(f"/{scene}.tscn") and st.get("hero_position"):
                    time.sleep(1.2)
                    return
            except Exception:
                pass
            time.sleep(0.25)
        raise RuntimeError(f"{self.kind}: scene {scene} never loaded")

    def stop(self) -> None:
        if self.proc and self.proc.poll() is None:
            try:
                os.killpg(self.proc.pid, signal.SIGTERM)
                self.proc.wait(timeout=5)
            except Exception:
                try:
                    os.killpg(self.proc.pid, signal.SIGKILL)
                except Exception:
                    pass
        self.proc = None

    def state(self) -> dict:
        return _req(self.port, "/state")

    def screen(self) -> dict:
        return _req(self.port, "/screen")

    def command(self, cmd: str, **args) -> dict:
        return _req(self.port, "/command", {"command": cmd, "args": args})

    def press(self, action: str, settle: float = 0.15) -> None:
        _req(self.port, "/input", {"action": action})
        time.sleep(settle)

    def screenshot(self, out: Path) -> None:
        raw = out.with_suffix(".raw.png")
        subprocess.run(["ffmpeg", "-loglevel", "error", "-y", "-f", "x11grab",
                        "-video_size", "1024x960", "-i", f":{self.display}",
                        "-frames:v", "1", "-vf", "scale=512:480", str(raw)], check=False)
        if raw.exists():
            raw.replace(out)

    def screenshot_settled(self, out: Path, max_wait: float = 9.0) -> None:
        """Screenshot once the typewriter is done: the frame stops changing, apart from small
        blinking cursors. The typewriter adds one character per frame and Xvfb renders slowly,
        so a fixed delay cuts long pages off."""
        try:
            from PIL import Image, ImageChops
        except ImportError:
            time.sleep(3.0)
            self.screenshot(out)
            return
        end = time.time() + max_wait
        prev = None
        while True:
            self.screenshot(out)
            if not out.exists():
                return
            cur = Image.open(out).convert("RGB")
            if prev is not None:
                box = ImageChops.difference(prev, cur).getbbox()
                if box is None or (box[2] - box[0]) * (box[3] - box[1]) < 1200:
                    return
            if time.time() > end:
                return
            prev = cur
            time.sleep(0.6)


# ── NPC discovery and talking ──────────────────────────────────────────────────

class MapData:
    """Grid, walkable tile ids and stair tiles of one map, read from the project's data files."""

    def __init__(self, project: Path, scene: str):
        data = project / "data" / "v1"
        self.cols, self.rows, self.grid = 32, 32, None
        self.walkable: set[int] = set()
        self.stairs: set[tuple] = set()
        key = SCENE_MAP_KEYS.get(scene, "")
        try:
            m = json.loads((data / "map_grids.json").read_text())["maps"][key]
            self.cols, self.rows, self.grid = int(m["cols"]), int(m["rows"]), m["grid"]
            self.walkable = set(json.loads((data / "tile_walkability.json").read_text())["walkable"])
            for s in json.loads((data / "stair_registry.json").read_text()).get(key, []):
                self.stairs.add((s["tile"]["col"], s["tile"]["row"]))
        except Exception:
            pass

    def safe(self, p: tuple) -> bool:
        """Walkable, not a stair and away from the edge (stepping off the edge leaves the map)."""
        x, y = p
        if self.grid is None or not (1 <= x < self.cols - 1 and 1 <= y < self.rows - 1):
            return False
        return self.grid[y][x] in self.walkable and p not in self.stairs


def script_tiles(project: Path, scene: str, md: MapData) -> dict:
    """Tiles for scenes whose /screen fails. The original's ThroneRoom calls _is_walkable with the
    wrong arguments there, so its NPCs come from NPC_DIALOGS (keys are col*100+row) instead."""
    tiles: dict[tuple, dict] = {}
    if md.grid is None:
        return tiles
    for y in range(md.rows):
        for x in range(md.cols):
            tid = md.grid[y][x]
            tiles[(x, y)] = {"col": x, "row": y, "tile_id": tid, "walkable": tid in md.walkable,
                             "stairs": (x, y) in md.stairs, "npc": None}
    try:
        src = (project / "scripts" / f"{scene}.gd").read_text()
        block = src[src.index("const NPC_DIALOGS"):]
        block = block[:block.index("\n}\n")]
    except (OSError, ValueError):
        return tiles
    for key, speaker in re.findall(r'(\d+):\s*\{\s*"speaker":\s*"([^"]*)"', block):
        k = (int(key) // 100, int(key) % 100)
        if k in tiles:
            tiles[k]["npc"] = {"speaker": speaker, "sprite_id": "", "facing": "down", "pages": []}
            tiles[k]["walkable"] = False
    return tiles


def hero_at(game: Game) -> tuple:
    pos = game.state().get("hero_position", {})
    return pos.get("x"), pos.get("y")


def wait_for(check, timeout: float = 1.5, every: float = 0.15) -> bool:
    end = time.time() + timeout
    while True:
        if check():
            return True
        if time.time() > end:
            return False
        time.sleep(every)


def step_onto(game: Game, target: tuple, can_stand) -> bool:
    """Put the hero on target. The original's teleport leaves its camera behind, so there
    the hero is teleported next to target and takes one real step, which moves the camera."""
    game.ensure_scene()
    game.command("teleport", x=target[0], y=target[1])
    if game.kind != "orig":
        return True
    for d, (dx, dy) in DIRS.items():
        src = (target[0] - dx, target[1] - dy)
        if not can_stand(src):
            continue
        game.command("teleport", x=src[0], y=src[1])
        game.press(f"move_{d}", 0.3)
        if wait_for(lambda: hero_at(game) == target):
            return True
    return False


def scan_map(game: Game, scene: str) -> dict:
    md = MapData(game.project, scene)
    cols, rows = md.cols, md.rows
    tiles: dict[tuple, dict] = {}
    xs = list(range(VIEW_W // 2 - 1, cols + VIEW_W // 2, VIEW_W - 2))
    ys = list(range(VIEW_H // 2 - 1, rows + VIEW_H // 2, VIEW_H - 2))
    for y in ys:
        for x in xs:
            c = (min(x, cols - 2), min(y, rows - 2))
            if game.kind == "orig":
                near = sorted(((cx, cy) for cx in range(c[0] - 4, c[0] + 5) for cy in range(c[1] - 4, c[1] + 5)
                               if md.safe((cx, cy))), key=lambda p: abs(p[0] - c[0]) + abs(p[1] - c[1]))
                for p in near[:12]:
                    if step_onto(game, p, md.safe):
                        break
                else:
                    continue
            else:
                game.command("teleport", x=c[0], y=c[1])
            shown = game.screen().get("tiles")
            if not shown and game.kind == "orig":
                return script_tiles(game.project, scene, md)
            for t in shown or []:
                if not t.get("out_of_bounds"):
                    tiles[(t["col"], t["row"])] = t
    return tiles


def approach_options(tiles: dict, npc_tile: tuple) -> list[tuple[tuple, str, str]]:
    """(hero tile, direction to face, how) for each way to talk to the NPC, best first."""
    npc_tiles = {k for k, t in tiles.items() if t.get("npc")}
    facing = (tiles[npc_tile]["npc"] or {}).get("facing", "down")

    def standable(p):
        t = tiles.get(p)
        return (t is not None and t.get("walkable") and p not in npc_tiles
                and not t.get("door") and not t.get("stairs"))

    order = [OPPOSITE.get(facing, "up")] + [d for d in ("up", "down", "left", "right")
                                            if d != OPPOSITE.get(facing, "up")]
    opts = []
    for d in order:
        dx, dy = DIRS[d]
        hero = (npc_tile[0] - dx, npc_tile[1] - dy)
        if standable(hero):
            opts.append((hero, d, "adjacent"))
    for d in order:
        dx, dy = DIRS[d]
        mid = (npc_tile[0] - dx, npc_tile[1] - dy)
        hero = (npc_tile[0] - 2 * dx, npc_tile[1] - 2 * dy)
        if tiles.get(mid, {}).get("tile_id") in COUNTER_TILES and standable(hero):
            opts.append((hero, d, "counter"))
    for p, t in tiles.items():
        desk = t.get("shop_desk") or {}
        if list(desk.get("npc_tile") or []) == list(npc_tile):
            for d in order:
                dx, dy = DIRS[d]
                hero = (p[0] - dx, p[1] - dy)
                if standable(hero):
                    opts.append((hero, d, "desk"))
    return opts


def face(game: Game, hero: tuple, direction: str, can_stand) -> bool:
    if not step_onto(game, hero, can_stand):
        return False
    for _ in range(2):
        game.press(f"move_{direction}", 0.3)
        pos: dict = {}
        def faced() -> bool:
            pos.update(game.state().get("hero_position", {}))
            return pos.get("facing") == direction or (pos.get("x"), pos.get("y")) != hero
        wait_for(faced, 1.2)
        if (pos.get("x"), pos.get("y")) != hero:
            game.command("teleport", x=hero[0], y=hero[1])
            return False
        if pos.get("facing") == direction:
            return True
    return False


def select_talk(game: Game) -> bool:
    for _ in range(12):
        cw = game.state().get("command_window", {})
        if not cw.get("is_showing"):
            game.press("cmd_menu", 0.3)
            continue
        items = cw.get("menu_items") or ["TALK"]
        idx = int(cw.get("selected_index", 0))
        tgt = items.index("TALK") if "TALK" in items else 0
        if idx == tgt:
            game.press("ui_accept", 0.4)
            return True
        game.press("move_up" if idx // 2 > tgt // 2 else "move_left", 0.2)
    return False


def read_dialog(game: Game, shot: Path | None, max_steps: int = 80, stale: str = "") -> list[dict]:
    """Collect every page; answer NO to prompts, leave shops. Screenshot the first page.

    `stale` is the text the dialog box held before this talk: some prompts (the original's
    inns) open a choice box without replacing it, so it must not be recorded as this NPC's line.
    """
    pages: list[dict] = []
    last = None
    idle = 0
    shot_taken = shot is None
    for _ in range(max_steps):
        st = game.state()
        dlg, ch = st.get("dialog_box", {}), st.get("choice_box", {})
        if ch.get("is_showing"):
            text = dlg.get("text", "") if dlg.get("is_showing") else ""
            sig = (dlg.get("speaker"), dlg.get("current_page"), text)
            seen = pages[-1]["text"] if pages else stale
            if text and text != SHOP_TEXT and sig != last and text != seen:
                pages.append({"speaker": dlg.get("speaker", ""), "text": text, "kind": "page"})
            pages.append({"speaker": "", "text": "[YES/NO prompt: NO]", "kind": "choice"})
            if not shot_taken:
                game.screenshot_settled(shot)
                shot_taken = True
            if int(ch.get("selected_index", 0)) == 0:
                game.press("move_down", 0.25)
            game.press("ui_accept", 0.5)
            last = None
            continue
        if dlg.get("is_showing"):
            idle = 0
            text = dlg.get("text", "")
            sig = (dlg.get("speaker"), dlg.get("current_page"), text)
            if text == SHOP_TEXT:
                if sig != last:
                    pages.append({"speaker": dlg.get("speaker", ""), "text": "[shop opened]", "kind": "shop"})
                    if not shot_taken:
                        time.sleep(0.8)
                        game.screenshot(shot)
                        shot_taken = True
                    last = sig
                game.press("ui_cancel", 0.4)
                continue
            if sig != last:
                pages.append({"speaker": dlg.get("speaker", ""), "text": text, "kind": "page"})
                if not shot_taken:
                    game.screenshot_settled(shot)
                    shot_taken = True
                last = sig
            game.press("ui_accept", 0.45)
            continue
        idle += 1
        if idle >= 4:
            break
        time.sleep(0.3)
    return pages


def talk_to(game: Game, tiles: dict, npc_tile: tuple, shot: Path) -> dict:
    result = {"tile": list(npc_tile), "approach": None, "pages": [], "error": None}
    npc_tiles = {k for k, t in tiles.items() if t.get("npc")}

    def can_stand(p):
        t = tiles.get(p)
        return (t is not None and t.get("walkable") and p not in npc_tiles
                and not t.get("stairs") and not t.get("door"))

    opts = approach_options(tiles, npc_tile)
    if not opts:
        result["error"] = "no walkable tile next to this NPC or across a counter"

    for hero, d, how in opts:
        if not face(game, hero, d, can_stand):
            continue
        stale = game.state().get("dialog_box", {}).get("text", "")
        if not select_talk(game):
            result["error"] = "command menu did not open"
            continue
        pages = read_dialog(game, shot, stale=stale)
        result.update(approach={"hero": list(hero), "facing": d, "how": how}, pages=pages)
        if pages and pages[0]["text"] != NO_ONE:
            result["error"] = None
            return result
        result["error"] = "TALK answered 'There is no one there.'" if pages else "TALK showed no dialogue"
    if result["approach"] is None:
        result["error"] = result["error"] or "hero could not stand next to and face this NPC"
    if not shot.exists():
        dismiss(game)
        near = sorted((p for p in tiles if can_stand(p)),
                      key=lambda p: abs(p[0] - npc_tile[0]) + abs(p[1] - npc_tile[1]))
        for p in near[:6]:
            if step_onto(game, p, can_stand):
                break
        time.sleep(0.5)
        game.screenshot(shot)
    return result


def dismiss(game: Game) -> list[dict]:
    st = game.state()
    if st.get("dialog_box", {}).get("is_showing") or st.get("choice_box", {}).get("is_showing"):
        return read_dialog(game, None)
    return []


def run_case(game: Game, state: str, scene: str, out_dir: Path) -> dict:
    flags = STATES[state][2]
    case = {"game": game.kind, "state": state, "scene": scene, "npcs": [], "intro": None, "error": None}
    shots = out_dir / "shots"
    try:
        if flags is None:  # King's first audience: launch without --king-intro-done
            game.launch(scene, intro_done=False)
            time.sleep(1.5)
            case["intro"] = read_dialog(game, shots / f"{game.kind}-{state}-{scene}-intro.png")
            return case
        game.launch(scene)
        if flags:
            game.command("set_game_state", **flags)
            game.command("load_scene", path=f"res://scenes/{scene}.tscn")
            time.sleep(0.8)
            game.wait_scene(scene)
        case["entry_dialog"] = dismiss(game)
        tiles = scan_map(game, scene)
        npcs = sorted((k for k, t in tiles.items() if t.get("npc")),
                      key=lambda k: ("king" in str(tiles[k]["npc"].get("speaker", "")).lower(), k))
        for k in npcs:
            info = tiles[k]["npc"]
            shot = shots / f"{game.kind}-{state}-{scene}-{k[0]}_{k[1]}.png"
            res = talk_to(game, tiles, k, shot)
            res.update(speaker=info.get("speaker", ""), sprite_id=info.get("sprite_id", ""),
                       facing=info.get("facing", ""), defined_pages=info.get("pages", []),
                       shop_id=info.get("shop_id", ""), inn_cost=info.get("inn_cost"),
                       is_inn=info.get("is_inn"),
                       shot=shot.name if shot.exists() else None)
            case["npcs"].append(res)
            dismiss(game)
            if game.proc is None or game.proc.poll() is not None:
                break
    except Exception as exc:  # keep auditing the other scenes
        where = [f for f in traceback.extract_tb(exc.__traceback__) if f.filename == __file__][-3:]
        case["error"] = f"{type(exc).__name__}: {exc} (at " + ", ".join(
            f"{f.name}:{f.lineno}" for f in where) + ")"
    finally:
        game.stop()
    return case


# ── Comparison and report ──────────────────────────────────────────────────────

def talk_text(npc: dict) -> str:
    return "\n\n".join(p["text"] for p in npc.get("pages", []))


def first_text(npc: dict) -> str:
    pages = [p for p in npc.get("pages", []) if p["kind"] == "page"]
    return pages[0]["text"] if pages else (npc["pages"][0]["text"] if npc.get("pages") else "")


def match_npcs(orig: list[dict], cur: list[dict]) -> list[tuple]:
    """Pair NPCs by speaker + first dialogue page, then by speaker + nearest tile."""
    pairs, used = [], set()
    def dist(a, b):
        return abs(a["tile"][0] - b["tile"][0]) + abs(a["tile"][1] - b["tile"][1])
    for o in orig:
        best = None
        for i, c in enumerate(cur):
            if i in used or c["speaker"] != o["speaker"]:
                continue
            score = (0 if first_text(c) == first_text(o) else 1, dist(o, c))
            if best is None or score < best[0]:
                best = (score, i)
        if best is not None and (best[0][0] == 0 or best[0][1] <= 6):
            used.add(best[1])
            pairs.append((o, cur[best[1]]))
        else:
            pairs.append((o, None))
    for j, (o, c) in enumerate(pairs):
        if c is not None:
            continue
        cands = [i for i, c2 in enumerate(cur) if i not in used and c2["speaker"] == o["speaker"]]
        if cands:
            i = min(cands, key=lambda i: dist(o, cur[i]))
            used.add(i)
            pairs[j] = (o, cur[i])
    for i, c in enumerate(cur):
        if i not in used:
            pairs.append((None, c))
    return pairs


# Known, deliberate differences from the original, keyed by (scene, speaker).
INTENTIONAL = {
    ("Castle1F", "Wise Man"): "3f789cad: hints point the right way (Brecconary is east)",
    ("ThroneRoom", "Guard"): "3f789cad: hints point the right way (Brecconary is east)",
    ("Rimuldar", "Guard"): "3f789cad: true hint about Magic Key shops",
    ("Rimuldar", "Elder"): "3f789cad: true hint about the Golem and the Fairy Flute",
    ("Cantlin", "Armor Dealer"): "3f789cad: true hint about Erdrick's Armor",
    ("Garinham", "Innkeeper"): "31e9c838: innkeepers stand behind counters; Garinham's two merged into one",
    ("Brecconary", "Innkeeper"): "31e9c838: innkeepers stand behind counters and greet before the inn prompt",
    ("Kol", "Innkeeper"): "31e9c838: innkeeper behind the bath counter",
    ("Rimuldar", "Innkeeper"): "31e9c838: innkeepers stand behind counters and greet before the inn prompt",
    ("Cantlin", "Innkeeper"): "31e9c838: innkeepers stand behind counters and greet before the inn prompt",
    ("ThroneRoom", "King Lorik"): "DW1: the King gives Gwaelin's Love and the ending; the original has no such state",
    ("TantegelBasement", "Shrine Sage"): "DW1 shrine: Stones of Sunlight",
    ("StaffOfRainCave", "Shrine Sage"): "DW1 shrine: Staff of Rain",
    ("RainbowDropCave", "Sanctum Elder"): "DW1 shrine: Rainbow Drop",
    ("SwampCave", "Gwaelin"): "DW1: Princess Gwaelin is held in the Swamp Cave",
    ("CharlockThroneRoom", "Dragonlord"): "DW1: the Dragonlord's offer",
    ("Garinham", "Gravekeeper"): "db93eada: added NPC guarding Garin's Grave",
    ("Kol", "Shopkeeper"): "db93eada: added shop",
    ("Kol", "Soldier"): "db93eada: added NPC",
}


def classify(o: dict | None, c: dict | None) -> tuple[str, list[str]]:
    notes = []
    if c is None:
        return "MISSING", ["NPC from the original is not in this game"]
    if c.get("error"):
        return "BROKEN", [c["error"]]
    if o is None:
        return "NEW", ["only in this game"]
    if o.get("error"):
        notes.append(f"original could not be talked to ({o['error']}); works here")
    elif talk_text(o) != talk_text(c):
        notes.append("dialogue differs")
    if o["tile"] != c["tile"]:
        notes.append(f"moved {tuple(o['tile'])} → {tuple(c['tile'])}")
    if o.get("facing") != c.get("facing"):
        notes.append(f"facing {o.get('facing')} → {c.get('facing')}")
    if o.get("sprite_id") and c.get("sprite_id") and o["sprite_id"] != c["sprite_id"]:
        notes.append(f"sprite {o['sprite_id']} → {c['sprite_id']}")
    if o.get("error"):
        return "FIXED", notes
    if "dialogue differs" in notes:
        return "CHANGED", notes
    return ("MATCH" if not notes else "MOVED"), notes


def is_inn(n: dict) -> bool:
    # Both servers report inn_cost 0 for every NPC, and Kol's bath really costs 0, so this game
    # also sends is_inn. Results saved before that fall back to the speaker.
    if n.get("is_inn") is not None:
        return bool(n["is_inn"])
    return "innkeeper" in n.get("speaker", "").lower()


def state_rules(cases: dict) -> list[tuple[str, bool, str]]:
    """DW1 behaviour this game adds on top of the original, checked per state."""
    rules = []
    def npcs(state, scene, game="cur"):
        return cases.get((game, state, scene), {}).get("npcs", [])
    default_text = {(s, tuple(n["tile"])): talk_text(n) for (_, st, s), c in cases.items()
                    if st == "default" and c["game"] == "cur" for n in c["npcs"]}

    swamp = npcs("gwaelin_rescued", "SwampCave")
    if ("cur", "gwaelin_rescued", "SwampCave") in cases:
        rules.append(("Swamp Cave: Gwaelin is gone once rescued",
                      not any("gwaelin" in n["speaker"].lower() for n in swamp),
                      ", ".join(n["speaker"] for n in swamp) or "no NPCs"))
    king = [n for n in npcs("gwaelin_rescued", "ThroneRoom") if "king" in n["speaker"].lower()]
    if king:
        txt = talk_text(king[0])
        rules.append(("Throne Room: King thanks the hero for returning Gwaelin",
                      "gwaelin" in txt.lower() or "princess" in txt.lower(), txt[:160]))
    if ("cur", "dragonlord_defeated", "CharlockThroneRoom") in cases:
        dl = npcs("dragonlord_defeated", "CharlockThroneRoom")
        rules.append(("Charlock: the Dragonlord is gone once defeated",
                      not any("dragonlord" in n["speaker"].lower() for n in dl),
                      ", ".join(n["speaker"] for n in dl) or "no NPCs"))
    for scene in TOWNS + ["Castle1F", "ThroneRoom"]:
        key = ("cur", "dragonlord_defeated", scene)
        if key not in cases:
            continue
        talkers = [n for n in npcs("dragonlord_defeated", scene)
                   if not n.get("shop_id") and not is_inn(n) and not n.get("error")
                   and "king" not in n["speaker"].lower()]
        same = [n["speaker"] for n in talkers
                if talk_text(n) == default_text.get((scene, tuple(n["tile"])))]
        rules.append((f"{scene}: people celebrate after the Dragonlord falls",
                      bool(talkers) and not same,
                      f"{len(talkers)} talked to" + (f"; unchanged: {', '.join(same)}" if same else "")))
        kings = [n for n in npcs("dragonlord_defeated", scene) if "king" in n["speaker"].lower()]
        if kings:
            rules.append(("Throne Room: the King starts the ending after victory",
                          "dragonlord" in talk_text(kings[0]).lower() or "hurrah" in talk_text(kings[0]).lower()
                          or "thou hast" in talk_text(kings[0]).lower(), talk_text(kings[0])[:160]))
    for game in ("orig", "cur"):
        intro = cases.get((game, "king_intro", "ThroneRoom"), {}).get("intro")
        if intro is not None:
            rules.append((f"{'Original' if game == 'orig' else 'This game'}: King's first audience plays",
                          any("descendant of erdrick" in p["text"].lower() or "erdrick" in p["text"].lower()
                              for p in intro), (intro[0]["text"][:120] if intro else "no dialogue")))
    return rules


def side_by_side(out: Path, left: Path | None, right: Path | None, title: str) -> str | None:
    try:
        from PIL import Image, ImageDraw
    except ImportError:
        return None
    w, h, bar = 512, 480, 22
    img = Image.new("RGB", (w * 2 + 8, h + bar), (13, 17, 23))
    d = ImageDraw.Draw(img)
    for i, (p, label) in enumerate(((left, "original (dragon-warrior)"), (right, "this game"))):
        x = i * (w + 8)
        d.text((x + 6, 5), label, fill=(0, 188, 212))
        if p and p.exists():
            img.paste(Image.open(p).convert("RGB").resize((w, h)), (x, bar))
        else:
            d.text((x + 200, bar + h // 2), "(not in this game)", fill=(200, 80, 80))
    d.text((w + 8 + 110, 5), title[:60], fill=(230, 230, 230))
    name = out.name
    img.save(out)
    return name


def write_report(cases: dict, out_dir: Path) -> int:
    shots = out_dir / "shots"
    pairs_dir = out_dir / "pairs"
    pairs_dir.mkdir(exist_ok=True)
    md = ["# NPC audit: Quest: Warrior Dragon vs the original dragon-warrior", ""]
    htm = ["<html><head><meta charset='utf-8'><title>NPC audit</title><style>",
           "body{background:#0d1117;color:#ddd;font-family:sans-serif}td,th{border:1px solid #333;padding:4px;"
           "vertical-align:top}pre{white-space:pre-wrap;margin:0}.MATCH{color:#4caf50}.MOVED{color:#8bc34a}"
           ".CHANGED{color:#ffc107}.NEW,.FIXED{color:#00bcd4}.MERGED{color:#8bc34a}.MISSING,.BROKEN,.FAIL{color:#f44336}.PASS{color:#4caf50}"
           "img{max-width:520px}</style></head><body><h1>NPC audit</h1>"]
    failures = 0
    counts: dict[str, int] = {}

    errors = [(k, c["error"]) for k, c in cases.items() if c.get("error")]
    if errors:
        md += ["## Run errors", ""] + [f"- {k}: {e}" for k, e in errors] + [""]
        failures += len(errors)

    rules = state_rules(cases)
    md += ["## Game-state rules", "", "| Rule | Result | Detail |", "|---|---|---|"]
    htm.append("<h2>Game-state rules</h2><table><tr><th>Rule</th><th>Result</th><th>Detail</th></tr>")
    for name, ok, detail in rules:
        res = "PASS" if ok else "FAIL"
        failures += 0 if ok else 1
        md.append(f"| {name} | {res} | {detail.replace(chr(10), ' / ').replace('|', '/')} |")
        htm.append(f"<tr><td>{html.escape(name)}</td><td class='{res}'>{res}</td>"
                   f"<td><pre>{html.escape(detail)}</pre></td></tr>")
    htm.append("</table>")
    md.append("")

    for state, (games, scenes, _) in STATES.items():
        md += [f"## State: {state}", ""]
        htm.append(f"<h2>State: {html.escape(state)}</h2>")
        for scene in scenes:
            o_case = cases.get(("orig", state, scene))
            c_case = cases.get(("cur", state, scene))
            if o_case is None and c_case is None:
                continue
            if state == "king_intro":
                o_txt = "\n\n".join(p["text"] for p in (o_case or {}).get("intro") or [])
                c_txt = "\n\n".join(p["text"] for p in (c_case or {}).get("intro") or [])
                pair = side_by_side(pairs_dir / f"{state}-{scene}.png",
                                    shots / f"orig-{state}-{scene}-intro.png",
                                    shots / f"cur-{state}-{scene}-intro.png", "King's first audience")
                status = "MATCH" if o_txt == c_txt else "CHANGED"
                counts[status] = counts.get(status, 0) + 1
                md += [f"### {scene}: King's first audience: {status}", "",
                       f"![intro](pairs/{pair})" if pair else "", ""]
                htm.append(f"<h3>{scene}: King's first audience <span class='{status}'>{status}</span></h3>"
                           f"<table><tr><td><pre>{html.escape(o_txt)}</pre></td><td><pre>{html.escape(c_txt)}"
                           f"</pre></td></tr></table>" + (f"<img src='pairs/{pair}'>" if pair else ""))
                continue
            o_npcs = (o_case or {}).get("npcs", []) if "orig" in games else []
            c_npcs = (c_case or {}).get("npcs", [])
            if "orig" in games and o_case is not None:
                pairs = match_npcs(o_npcs, c_npcs)
            else:
                pairs = [(None, c) for c in c_npcs]
            md += [f"### {scene}", "", "| Status | Speaker | Original tile | Tile | Notes | Dialogue |",
                   "|---|---|---|---|---|---|"]
            htm.append(f"<h3>{html.escape(scene)}</h3><table><tr><th>Status</th><th>Speaker</th>"
                       "<th>Original</th><th>This game</th><th>Notes</th><th>Screenshots</th></tr>")
            if (o_case or {}).get("entry_dialog") or (c_case or {}).get("entry_dialog"):
                md.append(f"| | (entering) | | | {' / '.join(p['text'] for p in (c_case or {}).get('entry_dialog') or [])[:120]} | |")
            for o, c in pairs:
                if "orig" in games:
                    status, notes = classify(o, c)
                else:
                    status = "BROKEN" if c.get("error") else "OK"
                    notes = [c["error"]] if c.get("error") else []
                ref = c or o
                why = INTENTIONAL.get((scene, ref["speaker"]))
                if why and status in ("CHANGED", "MISSING", "NEW", "MOVED"):
                    notes = notes + [f"intentional: {why}"]
                    if status == "MISSING":
                        status = "MERGED"
                counts[status] = counts.get(status, 0) + 1
                if status in ("MISSING", "BROKEN"):
                    failures += 1
                tile = lambda n: f"({n['tile'][0]},{n['tile'][1]}) {n.get('facing', '')}" if n else "-"
                o_shot = shots / o["shot"] if o and o.get("shot") else None
                c_shot = shots / c["shot"] if c and c.get("shot") else None
                pair = side_by_side(pairs_dir / f"{state}-{scene}-{ref['tile'][0]}_{ref['tile'][1]}-{status}.png",
                                    o_shot, c_shot, f"{scene}: {ref['speaker']}")
                dlg = talk_text(c) if c else talk_text(o)
                md.append(f"| {status} | {ref['speaker']} | {tile(o)} | {tile(c)} | {'; '.join(notes)} | "
                          f"{dlg.replace(chr(10), ' ').replace('|', '/')[:220]} |")
                htm.append(
                    f"<tr><td class='{status}'>{status}</td><td>{html.escape(ref['speaker'])}"
                    f"<br><small>{html.escape(ref.get('sprite_id') or '')}</small></td>"
                    f"<td>{html.escape(tile(o))}<pre>{html.escape(talk_text(o) if o else '')}</pre></td>"
                    f"<td>{html.escape(tile(c))}<pre>{html.escape(talk_text(c) if c else '')}</pre></td>"
                    f"<td>{html.escape('; '.join(notes))}</td>"
                    f"<td>{f'<img src=\"pairs/{pair}\">' if pair else ''}</td></tr>")
            md.append("")
            htm.append("</table>")
    summary = ", ".join(f"{k}: {v}" for k, v in sorted(counts.items()))
    md.insert(2, f"Summary: {summary}. Failures: {failures}.\n")
    htm.insert(1, f"<p>Summary: {html.escape(summary)}. Failures: {failures}.</p>")
    htm.append("</body></html>")
    (out_dir / "report.md").write_text("\n".join(md))
    (out_dir / "report.html").write_text("\n".join(htm))
    print(f"\nNPC audit: {summary}. Failures: {failures}.")
    print(f"Report: {out_dir / 'report.html'}")
    return failures


# ── Main ───────────────────────────────────────────────────────────────────────

def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    ap.add_argument("--orig", type=Path, default=DEFAULT_ORIG, help="checkout of nddipiazza/dragon-warrior")
    ap.add_argument("--out", type=Path, default=DEFAULT_OUT)
    ap.add_argument("--states", default=",".join(STATES))
    ap.add_argument("--scenes", default="", help="comma-separated scene filter")
    ap.add_argument("--workers", type=int, default=4)
    ap.add_argument("--report-only", action="store_true", help="rebuild the report from results.json")
    args = ap.parse_args()

    out = args.out
    (out / "shots").mkdir(parents=True, exist_ok=True)
    (out / "logs").mkdir(exist_ok=True)
    results_file = out / "results.json"

    if args.report_only:
        raw = json.loads(results_file.read_text())
        cases = {tuple(c["key"]): c for c in raw}
        return 1 if write_report(cases, out) else 0

    if not (args.orig / "project.godot").exists():
        print(f"Original project not found at {args.orig} (clone github.com/nddipiazza/dragon-warrior)")
        return 2
    for tool in ("godot4", "Xvfb", "ffmpeg"):
        if not shutil.which(tool):
            print(f"{tool} is required")
            return 2

    want_states = [s for s in args.states.split(",") if s]
    want_scenes = {s for s in args.scenes.split(",") if s}
    projects = {"orig": args.orig, "cur": GAME_DIR}
    tasks: queue.Queue = queue.Queue()
    for state in want_states:
        games, scenes, _ = STATES[state]
        for scene in scenes:
            if want_scenes and scene not in want_scenes:
                continue
            for g in games:
                if g == "orig" and not (args.orig / "scenes" / f"{scene}.tscn").exists():
                    continue
                tasks.put((g, state, scene))

    cases: dict = {}
    if results_file.exists():
        for c in json.loads(results_file.read_text()):
            cases[tuple(c["key"])] = c
    lock = threading.Lock()
    xvfbs = []
    base_display = 140 + (os.getpid() % 40)

    def worker(i: int) -> None:
        display = base_display + i
        xv = subprocess.Popen(["Xvfb", f":{display}", "-screen", "0", "1024x960x24", "-nolisten", "tcp"],
                              stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        xvfbs.append(xv)
        time.sleep(1.0)
        port = 19460 + i
        while True:
            try:
                g, state, scene = tasks.get_nowait()
            except queue.Empty:
                return
            game = Game(g, projects[g], display, port, out / "logs")
            t0 = time.time()
            case = run_case(game, state, scene, out)
            case["key"] = [g, state, scene]
            n = len(case["npcs"])
            bad = sum(1 for x in case["npcs"] if x.get("error"))
            print(f"[{g:4}] {state:20} {scene:20} {n:2} NPCs, {bad} failed talks"
                  f"{'  ERROR ' + case['error'] if case.get('error') else ''}  ({time.time() - t0:.0f}s)", flush=True)
            with lock:
                cases[(g, state, scene)] = case
                results_file.write_text(json.dumps(list(cases.values()), indent=1))

    threads = [threading.Thread(target=worker, args=(i,)) for i in range(max(1, args.workers))]
    try:
        for t in threads:
            t.start()
        for t in threads:
            t.join()
    finally:
        for xv in xvfbs:
            xv.terminate()
    return 1 if write_report(cases, out) else 0


if __name__ == "__main__":
    sys.exit(main())
