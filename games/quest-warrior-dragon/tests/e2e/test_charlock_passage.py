#!/usr/bin/env python3
"""Charlock's secret stairs, checked in a headless game (NES rules).

    python3 tests/e2e/test_charlock_passage.py [--shots DIR]

  * the stairs behind the Dragonlord's throne are hidden: STAIRS finds nothing
  * SEARCH on the throne hints at a breeze from behind it
  * SEARCH behind the throne reveals the Secret Passage, then STAIRS goes to B1
  * the discovery is saved (charlockPassageFound) and survives a reload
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
PORT = int(os.environ.get("DW_CHARLOCK_TEST_PORT", "19376"))
STAIRS = (11, 2)
THRONE = (11, 4)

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


def scene_name():
    return state().get("scene_shown", {}).get("name", "")


def wait_scene(name, timeout=60, accept_dialogs=False):
    """Wait for a scene; optionally dismiss dialogs (stair transitions wait on one)."""
    for _ in range(int(timeout / 0.25)):
        try:
            if scene_name() == name:
                return True
            if accept_dialogs and state().get("dialog_box", {}).get("is_showing"):
                http("POST", "/input", {"action": "ui_accept"})
        except Exception:
            pass
        time.sleep(0.25)
    return False


def command_text(command):
    """Run a menu command and return the dialog text it shows (then close it)."""
    cmd("select_command", cmd=command)
    text = ""
    for _ in range(40):
        time.sleep(0.1)
        box = state().get("dialog_box", {})
        if box.get("is_showing"):
            time.sleep(0.6)
            text = state().get("dialog_box", {}).get("text", "")
            break
    return text


def close_dialog():
    for _ in range(6):
        if not state().get("dialog_box", {}).get("is_showing"):
            return
        http("POST", "/input", {"action": "ui_accept"})
        time.sleep(0.4)


def main():
    shots = None
    if "--shots" in sys.argv:
        shots = os.path.abspath(sys.argv[sys.argv.index("--shots") + 1])
        os.makedirs(shots, exist_ok=True)
    # Screenshots need a renderer: run windowed (under Xvfb/DISPLAY) when --shots is given.
    cmd_line = [GODOT_BIN] + ([] if shots else ["--headless"]) + ["--path", PROJECT_DIR, "res://scenes/DebugLaunch.tscn", "--",
                "--scene", "CharlockCastle1F", "--tile", f"{THRONE[0]},{THRONE[1]}",
                f"--web-service-port={PORT}", "--mute"]
    if shots:
        cmd_line[1:1] = ["--audio-driver", "Dummy"]
    log = open(os.path.join("/tmp" if os.name != "nt" else os.environ.get("TEMP", "."), "qwd_charlock_test.log"), "w")
    proc = subprocess.Popen(cmd_line, cwd=PROJECT_DIR, stdout=log, stderr=subprocess.STDOUT)
    try:
        if not wait_scene("CharlockCastle1F", 60):
            check(False, "Charlock 1F loaded")
            return 1
        cmd("set_game_state", encounters_disabled=True)
        time.sleep(0.5)
        check(state()["game_state"].get("charlock_passage_found") is False, "new game: passage not found yet")

        text = command_text("SEARCH")
        check("breeze" in text.lower() and "throne" in text.lower(), f"SEARCH on the throne hints at the passage ({text!r})")
        close_dialog()

        cmd("teleport", x=STAIRS[0], y=STAIRS[1])
        time.sleep(0.4)
        if shots:
            cmd("capture_screenshot", file_path=os.path.join(shots, "charlock-hidden.png"))
        text = command_text("STAIRS")
        check("no stairs" in text.lower(), f"STAIRS behind the throne finds nothing before searching ({text!r})")
        close_dialog()
        check(scene_name() == "CharlockCastle1F", "hero is still on 1F")

        text = command_text("SEARCH")
        check("secret passage" in text.lower(), f"SEARCH behind the throne reveals the passage ({text!r})")
        if shots:
            cmd("capture_screenshot", file_path=os.path.join(shots, "charlock-revealed.png"))
        close_dialog()
        check(state()["game_state"].get("charlock_passage_found") is True, "discovery is recorded in GameState")

        saved = cmd("export_save_state").get("save_state", {})
        check(saved.get("charlockPassageFound") is True, "save file records charlockPassageFound")

        cmd("select_command", cmd="STAIRS")
        check(wait_scene("CharlockCastleB1", 20, accept_dialogs=True), "STAIRS now leads down to B1")
        close_dialog()

        # Reload the save from before the descent: the stairs stay revealed.
        cmd("load_save_state", state=saved)
        time.sleep(1.0)
        check(wait_scene("CharlockCastle1F", 20), "save reloads on Charlock 1F")
        time.sleep(0.5)
        text = command_text("SEARCH")
        check("secret passage" not in text.lower(), f"a second SEARCH finds nothing new ({text!r})")
        close_dialog()
        cmd("select_command", cmd="STAIRS")
        check(wait_scene("CharlockCastleB1", 20, accept_dialogs=True), "reloaded save keeps the passage open")

        # An old save without the flag starts with the stairs hidden again.
        saved["charlockPassageFound"] = False
        cmd("load_save_state", state=saved)
        time.sleep(1.0)
        wait_scene("CharlockCastle1F", 20)
        time.sleep(0.5)
        text = command_text("STAIRS")
        check("no stairs" in text.lower(), f"save without the flag hides the stairs ({text!r})")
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
