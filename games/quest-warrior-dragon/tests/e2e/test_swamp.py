#!/usr/bin/env python3
"""Swamp damage and armor regen on the World Map, checked in a headless game (NES rules).

    python3 tests/e2e/test_swamp.py

  * each swamp step costs 2 HP, and the LV / HP badge shows it on screen
  * Magic Armor restores 1 HP every 4 steps (not every step)
  * Erdrick's Armor restores 1 HP every step and makes swamps harmless
"""
import json
import os
import shutil
import subprocess
import sys
import time
import urllib.request

PROJECT_DIR = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
GODOT_BIN = os.environ.get("GODOT_BIN") or shutil.which("godot4") or os.path.expanduser("~/.local/bin/godot4")
PORT = int(os.environ.get("DW_SWAMP_TEST_PORT", "19372"))
SWAMP = 7

failures = []


def check(cond, msg):
    print(("PASS " if cond else "FAIL ") + msg)
    if not cond:
        failures.append(msg)


def http(method, path, body=None):
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(f"http://127.0.0.1:{PORT}{path}", data=data, method=method,
                                 headers={"Content-Type": "application/json"})
    with urllib.request.urlopen(req, timeout=10) as r:
        return json.loads(r.read().decode() or "{}")


def state():
    return http("GET", "/state")


def cmd(name, **args):
    return http("POST", "/command", {"command": name, "args": args})


def hp():
    return int(state()["game_state"]["hp"])


def swamp_pair():
    """Two horizontally adjacent swamp tiles, so the hero can pace on swamp."""
    with open(os.path.join(PROJECT_DIR, "assets", "maps", "worldmap_terrain.json")) as f:
        terrain = json.load(f)
    grid = terrain["terrain"] if isinstance(terrain, dict) else terrain
    for y in range(105, 125):
        for x in range(75, 100):
            if grid[y][x] == SWAMP and grid[y][x + 1] == SWAMP:
                return x, y
    raise RuntimeError("no adjacent swamp tiles near Tantegel")


def pace(steps, x, y):
    """Walk `steps` steps between (x,y) and (x+1,y), starting on (x,y)."""
    for i in range(steps):
        before = state()["hero_position"]
        http("POST", "/input", {"action": "right" if i % 2 == 0 else "left"})
        for _ in range(40):
            time.sleep(0.05)
            if state()["hero_position"] != before:
                break
        time.sleep(0.15)


def run(x, y, armor, steps=4):
    cmd("set_game_state", armor=armor, hero_hp=40, hero_hp_max=80, encounters_disabled=True)
    cmd("teleport", x=x, y=y)
    time.sleep(0.3)
    start = hp()
    pace(steps, x, y)
    return start, hp()


def main():
    x, y = swamp_pair()
    cmd_line = [GODOT_BIN, "--headless", "--path", PROJECT_DIR, "res://scenes/DebugLaunch.tscn", "--",
                "--scene", "WorldMap", "--tile", f"{x},{y}", f"--web-service-port={PORT}", "--mute"]
    log = open(os.path.join("/tmp" if os.name != "nt" else os.environ.get("TEMP", "."), "qwd_swamp_test.log"), "w")
    proc = subprocess.Popen(cmd_line, cwd=PROJECT_DIR, stdout=log, stderr=subprocess.STDOUT)
    try:
        for _ in range(120):
            try:
                if state().get("scene_shown", {}).get("name") == "WorldMap":
                    break
            except Exception:
                pass
            time.sleep(0.5)

        start, end = run(x, y, "")
        check(start - end == 8, f"no armor: 4 swamp steps cost 8 HP ({start} -> {end})")
        badge = state().get("status_window", {}).get("hp_badge", "")
        check(f"HP {end}/80" in badge, f"HP badge shows the swamp loss ({badge!r})")

        start, end = run(x, y, "magic_armor", steps=8)
        check(start - end == 14, f"Magic Armor: 8 swamp steps cost 16 HP and regen 2 ({start} -> {end})")

        start, end = run(x, y, "erdricks_armor")
        check(end - start == 4, f"Erdrick's Armor: swamp harmless, +1 HP per step ({start} -> {end})")

        time.sleep(2.5)
        check("hp_badge" not in state().get("status_window", {}), "HP badge hides 2 s after the last hit")
    finally:
        proc.terminate()
        try:
            proc.wait(timeout=10)
        except subprocess.TimeoutExpired:
            proc.kill()
        log.close()
    print(f"\n{'FAILED' if failures else 'OK'}: {len(failures)} failure(s)")
    return 1 if failures else 0


if __name__ == "__main__":
    sys.exit(main())
