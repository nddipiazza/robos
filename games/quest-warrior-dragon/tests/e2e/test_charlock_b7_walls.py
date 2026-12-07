#!/usr/bin/env python3
"""Charlock B7 (the Dragonlord's floor) walls and treasure-room door, checked in a headless game.

    python3 tests/e2e/test_charlock_b7_walls.py [--shots DIR]

  * the grey stone blocks are walls: the hero cannot walk into them
  * the brick floor in front of the treasure room is walkable
  * the treasure-room door is locked: no walking through it, DOOR without a key fails
  * a Magic Key opens it, and the hero can then walk into the room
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
PORT = int(os.environ.get("DW_CHARLOCK_B7_TEST_PORT", "19378"))
HALL = (16, 12)       # brick floor between the treasure room and its door
WALL = (16, 13)       # grey stone block below it
DOOR = (17, 12)
OUTSIDE = (18, 12)    # floor east of the door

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


def hero():
    pos = state().get("hero_position", {})
    return (pos.get("x"), pos.get("y"))


def wait_scene(name, timeout=60):
    for _ in range(int(timeout / 0.25)):
        try:
            if state().get("scene_shown", {}).get("name", "") == name:
                return True
        except Exception:
            pass
        time.sleep(0.25)
    return False


def step(direction):
    """Hold a direction for one tile's worth of walking and return the new tile."""
    http("POST", "/input", {"action": direction, "duration": 0.05})
    time.sleep(0.5)
    return hero()


def teleport(tile):
    cmd("teleport", x=tile[0], y=tile[1])
    time.sleep(0.4)


def close_dialog():
    for _ in range(6):
        if not state().get("dialog_box", {}).get("is_showing"):
            return
        http("POST", "/input", {"action": "ui_accept"})
        time.sleep(0.4)


def command_text(command):
    cmd("select_command", cmd=command)
    text = ""
    for _ in range(40):
        time.sleep(0.1)
        if state().get("dialog_box", {}).get("is_showing"):
            time.sleep(0.6)
            text = state().get("dialog_box", {}).get("text", "")
            break
    close_dialog()
    return text


def main():
    shots = None
    if "--shots" in sys.argv:
        shots = os.path.abspath(sys.argv[sys.argv.index("--shots") + 1])
        os.makedirs(shots, exist_ok=True)
    cmd_line = [GODOT_BIN] + ([] if shots else ["--headless"]) + ["--path", PROJECT_DIR, "res://scenes/DebugLaunch.tscn", "--",
                "--scene", "CharlockThroneRoom", "--tile", f"{HALL[0]},{HALL[1]}",
                f"--web-service-port={PORT}", "--mute"]
    if shots:
        cmd_line[1:1] = ["--audio-driver", "Dummy"]
    log = open(os.path.join("/tmp" if os.name != "nt" else os.environ.get("TEMP", "."), "qwd_charlock_b7_test.log"), "w")
    proc = subprocess.Popen(cmd_line, cwd=PROJECT_DIR, stdout=log, stderr=subprocess.STDOUT)
    try:
        if not wait_scene("CharlockThroneRoom", 60):
            check(False, "Charlock B7 loaded")
            return 1
        cmd("set_game_state", encounters_disabled=True)
        time.sleep(0.5)
        teleport(HALL)
        check(hero() == HALL, f"hero starts in the hall at {HALL} ({hero()})")

        check(step("move_down") == HALL, f"grey stone block at {WALL} is a wall")
        check(step("move_left") == (HALL[0] - 1, HALL[1]), "brick floor west of the hall is walkable")

        teleport(OUTSIDE)
        if shots:
            cmd("capture_screenshot", file_path=os.path.join(shots, "b7-door-locked.png"))
        check(step("move_left") == OUTSIDE, "the locked treasure-room door blocks the way")
        text = command_text("DOOR")
        check("magic key" in text.lower(), f"DOOR without a key fails ({text!r})")

        cmd("give_item", item_name="Magic Key")
        time.sleep(0.3)
        text = command_text("DOOR")
        check("door clicks open" in text.lower(), f"a Magic Key opens the door ({text!r})")
        check(step("move_left") == DOOR, "hero walks through the opened door")
        check(step("move_left") == HALL, "and on into the treasure-room hall")
        if shots:
            cmd("capture_screenshot", file_path=os.path.join(shots, "b7-door-open.png"))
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
