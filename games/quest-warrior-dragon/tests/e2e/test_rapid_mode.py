#!/usr/bin/env python3
"""Rapid Mode checks: the data curve and real battles in a headless game.

    python3 tests/e2e/test_rapid_mode.py            # data + live battles
    python3 tests/e2e/test_rapid_mode.py --data-only

Live checks (game launched with --rapid on the World Map):
  * a matched foe offers GAMBLE; GAMBLE x2 doubles its HP and pays XP x2 or more
  * an overpowered hero (level >= cap - margin) gets no GAMBLE and no bonus
  * a foe at its XP cap teaches nothing: slimes stop paying at level 5
  * every level gained is pushed on the GET /api/v1/events stream (grant_exp debug command)
"""
import http.client as httpclient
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
PORT = int(os.environ.get("DW_RAPID_TEST_PORT", "19371"))

failures = []


def check(cond, msg):
    print(("PASS " if cond else "FAIL ") + msg)
    if not cond:
        failures.append(msg)


def load(name):
    with open(os.path.join(DATA, name), encoding="utf-8") as f:
        return json.load(f)


def data_checks():
    rapid = load("rapid_mode.json")
    levels = load("levels.json")
    classic = {int(r["level"]): int(r["exp_required"]) for r in (levels if isinstance(levels, list) else levels["levels"])}
    fast = {int(r["level"]): int(r["exp_required"]) for r in rapid["levels"]}
    check(fast[30] < classic[30] / 8, f"rapid L30 needs {fast[30]} XP (classic {classic[30]})")
    check(all(fast[lv] < fast[lv + 1] for lv in range(1, 30)), "rapid curve strictly increases")
    caps = rapid["monster_xp_caps"]
    check(caps["slime"] <= 6, f"slimes stop paying by L{caps['slime']}")
    check(caps["slime"] < caps["drakee"] < caps["wolf"] < caps["knight"], "caps rise with the zones")
    # A hero farming the starting zone (slime, red slime, drakee) stops far below max level.
    start_cap = max(caps[k] for k in ("slime", "red_slime", "drakee"))
    check(start_cap <= 8, f"grinding the first area tops out at L{start_cap}")
    check(rapid["gamble"]["multipliers"] == [2, 3, 4, 5, 6], "GAMBLE offers x2..x6")


# ── live game ──────────────────────────────────────────────────────────────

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


def press(action):
    http("POST", "/input", {"action": action})


def battle():
    return state().get("battle", {})


def wait_phase(names, timeout=20.0):
    end = time.time() + timeout
    while time.time() < end:
        b = battle()
        if b.get("phase_name") in names and not b.get("anim_lock"):
            return b
        time.sleep(0.15)
    return battle()


def set_hero(level):
    cmd("set_game_state", hero_level=level, hero_exp=0, hero_hp=200, hero_hp_max=200,
        hero_stats={"str": 140, "atk": 140, "def": 90, "agl": 90})


def start_fight(monster):
    cmd("trigger_encounter", monster=monster)
    return wait_phase(["PLAYER_MENU"])


def fight_to_end():
    """FIGHT until the battle leaves the menu loop; returns XP gained."""
    xp0 = int(state()["game_state"]["exp"])
    for _ in range(60):
        b = battle()
        if not b.get("is_battle"):
            break
        ph = b.get("phase_name")
        if ph == "PLAYER_MENU" and not b.get("anim_lock"):
            while int(battle().get("cursor", 0)) != 0:
                press("move_down")
            press("ui_accept")
        elif ph in ("VICTORY", "DEFEAT", "FLED", "INTRO") or b.get("anim_lock"):
            press("ui_accept")
        time.sleep(0.2)
    return int(state()["game_state"]["exp"]) - xp0


def read_events(query="", want=1, timeout=8.0):
    """Opens GET /api/v1/events and returns (hello, [events]) once `want` events arrived or time ran out."""
    conn = httpclient.HTTPConnection("127.0.0.1", PORT, timeout=timeout)
    conn.request("GET", "/api/v1/events" + query)
    res = conn.getresponse()
    hello, events, frame = None, [], {}
    end = time.time() + timeout
    try:
        while time.time() < end and len(events) < want:
            line = res.fp.readline().decode("utf-8").rstrip("\r\n")
            if line.startswith("event:"):
                frame["event"] = line[6:].strip()
            elif line.startswith("data:"):
                frame["data"] = json.loads(line[5:])
            elif line == "" and "data" in frame:
                if frame.get("event") == "hello":
                    hello = frame["data"]
                else:
                    events.append(frame["data"])
                frame = {}
    except (TimeoutError, OSError):
        pass
    finally:
        conn.close()
    return res.getheader("Content-Type"), hello, events


def event_stream_checks():
    import threading
    set_hero(1)
    got = {}
    t = threading.Thread(target=lambda: got.update(r=read_events(want=2)))
    t.start()
    time.sleep(0.5)
    r = cmd("grant_exp", to_level=3)
    t.join()
    ctype, hello, events = got["r"]
    check("text/event-stream" in (ctype or ""), "/api/v1/events is a text/event-stream")
    check(bool(r.get("success")) and int(r.get("level", 0)) == 3, f"grant_exp to_level=3 levels the hero ({r.get('level')})")
    levels = [e["data"]["level"] for e in events if e.get("type") == "level_up"]
    check(levels == [2, 3], f"stream pushed one level_up per level gained ({levels})")
    if len(events) == 2:
        check(events[1]["data"].get("spell") == "heal", "level 3 event names the spell learned (heal)")
        check(events[0]["data"]["hp_max"] < events[1]["data"]["hp_max"] or events[1]["data"]["hp_gain"] == 0,
              "each level_up carries that level's stats")
        boot, last = hello["boot"], events[-1]["id"]
        _, _, replay = read_events(f"?boot={boot}&since={events[0]['id']}", want=5, timeout=1.5)
        check([e["id"] for e in replay] == [last], "a reconnect with boot+since replays only missed events")
        _, _, fresh = read_events(want=5, timeout=1.5)
        check(fresh == [], "a new subscriber gets no stale events")


def live_checks():
    cmd_line = [GODOT_BIN, "--headless", "--path", PROJECT_DIR, "res://scenes/DebugLaunch.tscn", "--",
                "--scene", "WorldMap", "--tile", "45,45", f"--web-service-port={PORT}", "--rapid", "--mute"]
    log = open(os.path.join("/tmp" if os.name != "nt" else os.environ.get("TEMP", "."), "qwd_rapid_test.log"), "w")
    proc = subprocess.Popen(cmd_line, cwd=PROJECT_DIR, stdout=log, stderr=subprocess.STDOUT)
    try:
        for _ in range(120):
            try:
                if state().get("scene_shown", {}).get("name") not in ("", "DebugLaunch", None):
                    break
            except Exception:
                pass
            time.sleep(0.5)
        gs = state()["game_state"]
        check(bool(gs.get("rapid_mode")), "--rapid starts the game in Rapid Mode")
        event_stream_checks()

        # Matched foe: level 1 vs slime (cap 5, matched up to L2).
        set_hero(1)
        b = start_fight("slime")
        check(b.get("gamble_available") and "GAMBLE" in b.get("menu_items", []), "matched slime offers GAMBLE")
        check(bool(b.get("xp_matched")), "level 1 vs slime is a matched fight")
        hp0 = int(b["battle_scene_info"]["monster_hp"])
        press("move_down"); press("move_down")
        check(int(battle().get("cursor", -1)) == 4, "GAMBLE sits at menu index 4")
        press("ui_accept")
        b = wait_phase(["GAMBLE_SELECT"], 5)
        check(b.get("phase_name") == "GAMBLE_SELECT", "GAMBLE opens the multiplier menu")
        press("ui_accept")   # x2
        b = wait_phase(["PLAYER_MENU"])
        check(int(b.get("gamble_mult", 1)) == 2, "GAMBLE x2 accepted")
        check(int(b["battle_scene_info"]["monster_hp"]) == hp0 * 2, f"gambled slime HP doubled ({hp0} -> {b['battle_scene_info']['monster_hp']})")
        check(not b.get("gamble_available"), "GAMBLE is one-shot")
        gained = fight_to_end()
        check(gained >= 2, f"gambled slime paid {gained} XP (base 1, x2 plus bonuses)")

        # Overpowered: level 4 vs slime (cap 5 - margin 3 = 2) -> no GAMBLE, no bonuses.
        set_hero(4)
        b = start_fight("slime")
        check(not b.get("gamble_available") and "GAMBLE" not in b.get("menu_items", []), "overpowered hero gets no GAMBLE")
        check(not b.get("xp_matched"), "level 4 vs slime is not matched")
        gained = fight_to_end()
        check(gained <= 1, f"overpowered slime paid only base XP ({gained})")

        # At the cap: level 5 vs slime pays nothing.
        set_hero(5)
        start_fight("slime")
        gained = fight_to_end()
        check(gained == 0, f"slime teaches a level 5 hero nothing ({gained} XP)")

        # Classic numbers for a stronger foe still pay at level 5 (wolf cap 14).
        set_hero(5)
        b = start_fight("wolf")
        check(bool(b.get("gamble_available")), "level 5 vs wolf is matched (GAMBLE offered)")
        gained = fight_to_end()
        check(gained > 0, f"wolf pays a level 5 hero {gained} XP")
    finally:
        proc.terminate()
        try:
            proc.wait(timeout=10)
        except subprocess.TimeoutExpired:
            proc.kill()
        log.close()


def main():
    data_checks()
    if "--data-only" not in sys.argv:
        live_checks()
    print(f"\n{'FAILED' if failures else 'OK'}: {len(failures)} failure(s)")
    return 1 if failures else 0


if __name__ == "__main__":
    sys.exit(main())
