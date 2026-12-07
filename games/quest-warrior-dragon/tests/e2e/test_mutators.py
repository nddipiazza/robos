#!/usr/bin/env python3
"""Rapid Mode toggle and mutators, checked in a headless game.

    python3 tests/e2e/test_mutators.py [--shots DIR]

  * the new-game menu has BEGIN A NEW QUEST, a RAPID MODE ON/OFF toggle and a MUTATORS submenu
  * mutators toggle with the arrow keys; picking Very Fast leveling turns Fast leveling off
  * BEGIN starts the quest with the chosen mode and mutators (GET /state game_state)
  * the bottom-right HUD shows one icon per mutator (Rapid first); moving the mouse over an
    icon opens its description panel, moving away closes it
  * the mutators change the game: leveling, spell names, shop prices, Magic Keys,
    the Rainbow Bridge (shown but never saved), Metal Slimes running, Noir Mode
"""
import json
import os
import shutil
import subprocess
import sys
import time
import urllib.request

PROJECT_DIR = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
DATA = os.path.join(PROJECT_DIR, "data", "v1")
GODOT_BIN = os.environ.get("GODOT_BIN") or shutil.which("godot4") or os.path.expanduser("~/.local/bin/godot4")
PORT = int(os.environ.get("DW_MUTATOR_TEST_PORT", "19379"))
PICKS = ["leveling_very_fast", "leveling_fast", "modern_spell_names", "summer_sale", "no_keys",
         "open_charlock", "scared_metal_slimes", "noir_mode"]
EXPECTED = [p for p in PICKS if p != "leveling_very_fast"]   # Fast leveling excludes Very Fast
BRIDGE = (66, 51)
B7_OUTSIDE = (18, 12)   # Charlock B7: floor east of the locked treasure-room door
B7_DOOR = (17, 12)

failures = []
shots = None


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


def press(action, wait=0.15):
    http("POST", "/input", {"action": action})
    time.sleep(wait)


def shot(name):
    if shots:
        cmd("capture_screenshot", file_path=os.path.join(shots, name))
        time.sleep(0.3)


def menu():
    return state().get("title_menu", {})


def wait_scene(name, timeout=60):
    for _ in range(int(timeout / 0.25)):
        try:
            if state().get("scene_shown", {}).get("name", "") == name:
                return True
        except Exception:
            pass
        time.sleep(0.25)
    return False


def cursor_to(pred, limit=40):
    """Presses down until the highlighted menu row matches `pred`."""
    for _ in range(limit):
        m = menu()
        row = m["rows"][m["index"]]
        if pred(row):
            return row
        press("move_down")
    return None


def hero():
    pos = state().get("hero_position", {})
    return (pos.get("x"), pos.get("y"))


def step(direction):
    http("POST", "/input", {"action": direction, "duration": 0.05})
    time.sleep(0.5)
    return hero()


def teleport(tile):
    cmd("teleport", x=tile[0], y=tile[1])
    time.sleep(0.4)


def close_dialog():
    for _ in range(8):
        if not state().get("dialog_box", {}).get("is_showing"):
            return
        press("ui_accept", 0.4)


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


def load_scene(name, tile=None):
    cmd("load_scene", path=f"res://scenes/{name}.tscn")
    ok = wait_scene(name, 30)
    time.sleep(1.0)
    cmd("set_game_state", encounters_disabled=True)
    if tile:
        teleport(tile)
    return ok


# ── checks ─────────────────────────────────────────────────────────────────

def data_checks():
    with open(os.path.join(DATA, "mutators.json"), encoding="utf-8") as f:
        data = json.load(f)
    ids = [m["id"] for m in data["mutators"]]
    check(len(ids) == len(set(ids)) and len(ids) >= 15, f"{len(ids)} unique mutators defined")
    for m in data["mutators"]:
        missing = [k for k in ("name", "glyph", "category", "short", "long", "source") if not m.get(k)]
        if missing:
            check(False, f"{m['id']} has {missing}")
        for ex in m.get("excludes", []):
            check(ex in ids, f"{m['id']} excludes known mutator {ex}")


def menu_checks():
    m = menu()
    rows = m.get("rows", [])
    check([r["text"] for r in rows[:3]] == ["BEGIN A NEW QUEST", "RAPID MODE", "MUTATORS"],
          f"new-game rows: {[r['text'] for r in rows[:3]]}")
    check(m.get("index") == 0, "the cursor starts on BEGIN A NEW QUEST")
    check(rows[1]["value"] == "OFF", "Rapid Mode starts OFF")
    press("move_down")
    press("move_right")
    m = menu()
    check(m["rows"][1]["value"] == "ON" and m["rapid"], "RIGHT turns Rapid Mode ON")
    press("ui_accept")
    check(menu()["rows"][1]["value"] == "OFF", "A on the row turns it OFF again")
    press("move_left")
    check(menu()["rows"][1]["value"] == "ON", "LEFT turns it back ON")
    shot("menu-rapid-on.png")

    press("move_down")
    press("ui_accept")
    check(menu().get("in_mutators"), "MUTATORS opens the mutator list")
    for mid in PICKS:
        press("move_up")   # restart the search from DONE (cursor wraps)
        while menu()["index"] != 0:
            press("move_up")
        row = cursor_to(lambda r, mid=mid: r.get("id") == mid)
        if row is None:
            check(False, f"mutator row {mid} reachable")
            continue
        press("move_right")
    m = menu()
    check(sorted(m["mutators"]) == sorted(EXPECTED), f"picked mutators {m['mutators']}")
    vf = [r for r in m["rows"] if r.get("id") == "leveling_very_fast"][0]
    check(vf["value"] == "OFF", "Fast Leveling switched Very Fast Leveling off")
    shot("menu-mutators.png")
    press("ui_cancel")
    m = menu()
    check(not m.get("in_mutators") and m["rows"][2]["value"] == str(len(EXPECTED)) + " ON",
          f"back on the main menu, MUTATORS shows {m['rows'][2]['value']!r}")
    shot("menu-summary.png")
    press("move_up")
    press("move_up")
    check(menu()["index"] == 0, "cursor back on BEGIN A NEW QUEST")
    press("ui_accept")


def hud_checks():
    gs = state()["game_state"]
    check(gs.get("rapid_mode") is True, "the quest starts in Rapid Mode")
    check(sorted(gs.get("mutators", [])) == sorted(EXPECTED), f"the quest starts with {gs.get('mutators')}")
    close_dialog()
    hud = state()["game_state"]["mutator_hud"]
    check(hud.get("visible"), "the mutator HUD is shown in play")
    check(hud.get("icons", [None])[0] == "rapid", "Rapid Mode is the first HUD icon")
    check(sorted(hud.get("icons", [])[1:]) == sorted(EXPECTED), f"one icon per mutator: {hud.get('icons')}")
    check(hud.get("noir"), "Noir Mode greys the screen")
    rects = hud.get("icon_rects", {})
    r = rects.get("no_keys")
    check(r and r[0] > 256 and r[1] > 400, f"icons sit at the bottom right ({r})")
    if r:
        cmd("mouse_move", x=r[0] + r[2] / 2, y=r[1] + r[3] / 2)
        time.sleep(0.3)
        check(state()["game_state"]["mutator_hud"].get("hovered") == "no_keys", "hovering an icon opens its panel")
        shot("hud-hover-no-keys.png")
        rr = rects.get("rapid")
        cmd("mouse_move", x=rr[0] + rr[2] / 2, y=rr[1] + rr[3] / 2)
        time.sleep(0.3)
        check(state()["game_state"]["mutator_hud"].get("hovered") == "rapid", "hovering the Rapid icon describes Rapid Mode")
        cmd("mouse_move", x=100, y=100)
        time.sleep(0.3)
        check(state()["game_state"]["mutator_hud"].get("hovered") == "", "moving the mouse away closes the panel")


def leveling_checks():
    cmd("set_mutators", mutators=[], rapid=False)
    cmd("set_game_state", hero_level=1, hero_exp=0)
    base = int(state()["game_state"]["exp_to_next"])
    cmd("set_mutators", mutators=EXPECTED)
    fast = int(state()["game_state"]["exp_to_next"])
    cmd("set_mutators", mutators=EXPECTED + ["leveling_very_fast"])
    vfast = int(state()["game_state"]["exp_to_next"])
    check(fast < base and vfast < fast, f"XP to level 2: classic {base}, fast {fast}, very fast {vfast}")
    cmd("set_mutators", mutators=EXPECTED, rapid=True)


def spell_checks():
    cmd("set_game_state", spells=["heal", "healmore"], hero_hp_max=120, hero_hp=10, hero_mp=60, hero_mp_max=60)
    text = command_text("SPELL")
    check("MIDHEAL" in text and "HEALMORE" not in text, f"Modern Spell Names: {text!r}")


def shop_checks():
    if not load_scene("Brecconary"):
        check(False, "Brecconary loaded")
        return
    items = {i["id"]: i["price"] for i in cmd("open_shop", shop_id="bre001").get("items", [])}
    check(items.get("copper_sword", 180) < 180 and items.get("club", 60) < 60,
          f"Summer Sale discounts weapons and armor: {items}")
    shot("shop-summer-sale.png")
    press("ui_cancel", 0.4)
    close_dialog()
    items = {i["id"]: i["price"] for i in cmd("open_shop", shop_id="bre002").get("items", [])}
    check(items.get("herb") == 24, f"tools keep their price (herb {items.get('herb')})")
    press("ui_cancel", 0.4)
    close_dialog()


def bridge_checks():
    if not load_scene("WorldMap", (BRIDGE[0] + 1, BRIDGE[1])):
        check(False, "World Map loaded")
        return
    check(step("move_left") == BRIDGE, "Open Charlock: the Rainbow Bridge is already there")
    shot("world-open-charlock.png")
    save = state().get("checkpoint_save_state", {})
    check(not save.get("bridge_built"), "the save still has no bridge (Rainbow Drop needed without the mutator)")


def key_checks():
    if not load_scene("CharlockThroneRoom", B7_OUTSIDE):
        check(False, "Charlock B7 loaded")
        return
    inv = json.dumps(state().get("game_state", {}).get("inventory", []))
    check("Magic Key" not in inv, "the hero carries no Magic Key")
    check(step("move_left") == B7_OUTSIDE, "the treasure-room door is still locked")
    text = command_text("DOOR")
    check("door clicks open" in text.lower(), f"No Keys: the locked door opens without a key ({text!r})")
    check(step("move_left") == B7_DOOR, "and the hero walks through it")


def metal_slime_checks():
    if not load_scene("WorldMap", (43, 43)):
        return
    cmd("set_game_state", hero_level=10, hero_hp=80, hero_hp_max=80,
        hero_stats={"str": 10, "atk": 10, "def": 40, "agl": 1})
    fled = 0
    for _ in range(3):
        cmd("trigger_encounter", monster="metal_slime")
        end = time.time() + 25
        while time.time() < end:
            b = state().get("battle", {})
            if not b.get("is_battle"):
                break
            ph = b.get("phase_name")
            if ph == "FLED":
                fled += 1
                press("ui_accept", 0.6)
                break
            if ph == "VICTORY":
                press("ui_accept", 0.6)
                continue
            if ph == "PLAYER_MENU" and not b.get("anim_lock"):
                while int(state()["battle"].get("cursor", 0)) != 0:
                    press("move_down")
                press("ui_accept", 0.3)
            elif ph == "INTRO" or b.get("anim_lock"):
                pass
            time.sleep(0.2)
        for _ in range(10):
            if not state().get("battle", {}).get("is_battle"):
                break
            press("ui_accept", 0.5)
    check(fled >= 2, f"Scared Metal Slimes: {fled}/3 Metal Slimes ran on their turn")


def main():
    global shots
    if "--shots" in sys.argv:
        shots = os.path.abspath(sys.argv[sys.argv.index("--shots") + 1])
        os.makedirs(shots, exist_ok=True)
    data_checks()
    cmd_line = [GODOT_BIN] + ([] if shots else ["--headless"]) + ["--path", PROJECT_DIR, "res://scenes/DebugLaunch.tscn", "--",
                "--scene", "SaveSelect", f"--web-service-port={PORT}", "--mute"]
    if shots:
        cmd_line[1:1] = ["--audio-driver", "Dummy"]
    env = dict(os.environ)
    env.pop("DW_MUTATORS", None)
    log = open(os.path.join("/tmp" if os.name != "nt" else os.environ.get("TEMP", "."), "qwd_mutators_test.log"), "w")
    proc = subprocess.Popen(cmd_line, cwd=PROJECT_DIR, stdout=log, stderr=subprocess.STDOUT, env=env)
    try:
        if not wait_scene("SaveSelect", 60):
            check(False, "SaveSelect loaded")
            return 1
        time.sleep(1.0)
        cmd("set_mutators", mutators=[], rapid=False)   # a fresh menu, whatever the last run left behind
        cmd("load_scene", path="res://scenes/SaveSelect.tscn")
        time.sleep(1.5)
        menu_checks()
        if not wait_scene("ThroneRoom", 30):
            check(False, "BEGIN A NEW QUEST opens the throne room")
            return 1
        time.sleep(1.5)
        hud_checks()
        leveling_checks()
        load_scene("WorldMap", (43, 43))
        spell_checks()
        shop_checks()
        bridge_checks()
        key_checks()
        metal_slime_checks()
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
