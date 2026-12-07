#!/usr/bin/env python3
"""Generate data/v1/rapid_mode.json, the Rapid Mode level-up system.

Rapid Mode keeps the classic stat gains and spell levels (levels.json), so a
level means the same power in both modes, and changes four things:

1. XP curve. Each level costs a fixed, small number of fights in the zones that
   suit that level (``fights_for_level``), instead of the classic ~1,700 fights
   to level 20.
2. Monster XP caps. A monster only teaches up to a level cap: the last level its
   home zone (the first world zone it appears in) suits, plus a small margin.
   Grinding Slimes near Tantegel stops at level 3, so the hero still has to move
   on through the world to grow. Only the final zones teach up to level 30.
3. Tougher foes. With a tenth of the fights, attrition no longer wears the hero
   down, so non-boss monsters get more strength and HP (``foe_power``) and a
   level-up no longer heals.
4. Gold multiplier. Fewer fights would mean less gold for the same gear, so
   gold from a fight is multiplied by the classic-vs-rapid fight ratio at the
   hero's level (only while the foe can still teach XP).

"Zones that suit a level" mirror PlayGameBrain._zone_tier_for_level, which is
what the full-game e2e playthrough grinds in. Run after changing monsters,
zones or levels:  python3 tools/gen_rapid_levels.py
"""

import json
import os

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
DATA = os.path.join(ROOT, "data", "v1")
MAX_LEVEL = 30
CAP_MARGIN = 1          # levels a monster keeps teaching after its home zone stops suiting the hero
FOE_STRENGTH_PCT = 25   # Rapid foes hit harder and last longer: far fewer fights means each must matter
FOE_HP_PCT = 25
FIGHTS_BASE = 3.0       # rapid fights for level L -> L+1: FIGHTS_BASE + FIGHTS_PER_LEVEL * L
FIGHTS_PER_LEVEL = 0.4
WORLD_ZONES = range(0, 14)          # monster_sets 14..19 are dungeon floors
NO_XP_MATCH = {"goldman", "metal_slime", "golem"}   # XP outliers: not used to rate dungeon monsters
ALWAYS_TEACH = {"golem", "dragonlord_form1", "dragonlord_form2"}   # set-piece fights


def zone_tier_for_level(lvl):
    """Keep in step with PlayGameBrain._zone_tier_for_level."""
    if lvl <= 2: return [0, 1]
    if lvl <= 4: return [1, 2]
    if lvl <= 6: return [2, 3]
    if lvl <= 8: return [4, 5]
    if lvl <= 11: return [5, 6]
    if lvl <= 13: return [7, 8]
    if lvl <= 15: return [8, 9]
    if lvl <= 17: return [9, 10]
    return [11, 12]


def load(name):
    with open(os.path.join(DATA, name), encoding="utf-8") as f:
        return json.load(f)


def main():
    monsters = load("monsters.json")
    monsters = monsters if isinstance(monsters, list) else monsters.get("monsters", [])
    mon = {m["key"]: m for m in monsters}
    sets = load("worldmap_zones.json")["monster_sets"]
    levels = sorted(load("levels.json"), key=lambda e: e["level"])
    classic_exp = {e["level"]: int(e["exp_required"]) for e in levels}

    # Last level each world zone suits (zones the top tier uses suit every level).
    zone_last = {}
    for lvl in range(1, MAX_LEVEL + 1):
        for z in zone_tier_for_level(lvl):
            zone_last[z] = lvl
    for z in zone_tier_for_level(MAX_LEVEL):
        zone_last[z] = MAX_LEVEL
    for z in WORLD_ZONES:   # zones the brain never grinds in (e.g. Hauksness) count as top tier
        zone_last.setdefault(z, MAX_LEVEL)

    caps = {}
    for z in WORLD_ZONES:
        for key in sets[str(z)]:
            if key not in caps:
                caps[key] = min(MAX_LEVEL, zone_last[z] + (0 if zone_last[z] == MAX_LEVEL else CAP_MARGIN))
    # Dungeon-only monsters: rate them like the world monster with the nearest XP.
    rated = [(int(mon[k]["xp"]), c) for k, c in caps.items() if k not in NO_XP_MATCH]
    for m in monsters:
        key = m["key"]
        if key in caps:
            continue
        if key in ALWAYS_TEACH:
            caps[key] = MAX_LEVEL
            continue
        xp = int(m["xp"])
        best = min(rated, key=lambda r: (abs(r[0] - xp), -r[1]))
        caps[key] = best[1]
    for key in ALWAYS_TEACH:
        if key in caps:
            caps[key] = MAX_LEVEL

    def avg_xp(lvl, use_caps):
        total, n = 0.0, 0
        for z in zone_tier_for_level(lvl):
            for key in sets[str(z)]:
                xp = int(mon[key]["xp"])
                if use_caps and lvl >= caps[key]:
                    xp = 0
                total += xp
                n += 1
        return total / max(1, n)

    rows = []
    exp_total = 0
    for lvl in range(1, MAX_LEVEL + 1):
        if lvl == 1:
            exp_req = 0
        else:
            prev = lvl - 1
            fights = FIGHTS_BASE + FIGHTS_PER_LEVEL * prev
            step = max(1, round(fights * avg_xp(prev, True)))
            exp_total += step
            exp_req = min(exp_total, classic_exp[lvl])
            exp_total = exp_req
        rows.append({"level": lvl, "exp_required": exp_req})
    # Gold multiplier at level L: classic fights per level / rapid fights per level.
    for i, row in enumerate(rows):
        lvl = row["level"]
        if lvl >= MAX_LEVEL:
            row["gold_multiplier"] = rows[i - 1]["gold_multiplier"]
            continue
        nxt = rows[i + 1]["exp_required"] - row["exp_required"]
        cls = classic_exp[lvl + 1] - classic_exp[lvl]
        classic_fights = cls / max(0.01, avg_xp(lvl, False))
        rapid_fights = nxt / max(0.01, avg_xp(lvl, True))
        row["gold_multiplier"] = round(max(1.0, classic_fights / max(1.0, rapid_fights)), 1)
        row["fights"] = round(rapid_fights, 1)
        row["classic_fights"] = round(classic_fights, 1)

    out = {
        "id": "rapid",
        "name": "Rapid Mode",
        "description": ("A modern pace: about a dozen times fewer fights per level and more gold per "
                        "fight, against fiercer foes. Monsters stop teaching once the hero outgrows "
                        "them, so the hero must still journey on to stronger lands."),
        "_note": "Generated by tools/gen_rapid_levels.py. Stat gains and spells come from levels.json.",
        "full_restore_on_level_up": False,
        "cap_margin": CAP_MARGIN,
        # Non-boss monsters get this much more strength and HP (set-piece bosses are unchanged).
        "foe_power": {"strength_pct": FOE_STRENGTH_PCT, "hp_pct": FOE_HP_PCT,
                      "exempt": sorted(ALWAYS_TEACH)},
        "levels": rows,
        "monster_xp_caps": dict(sorted(caps.items(), key=lambda kv: int(mon[kv[0]]["id"]))),
        # Bonuses and GAMBLE apply only to a *matched* foe: one whose home region still
        # suits the hero (hero level <= cap - cap_margin). An overpowered hero gets none.
        "bonuses": {
            "spell_pct_per_cast": 10, "spell_pct_max": 30,
            "damage_pct_of_hp_max": 50, "damage_pct_max": 50,
            "excellent_pct_per_hit": 25, "excellent_pct_max": 75,
            "lucky_chance": 0.5,
            "lucky_rewards": [
                {"id": "insight", "label": "Battle Insight", "xp_pct": 25},
                {"id": "treasure", "label": "Hidden Treasure", "gold_pct": 50},
                {"id": "second_wind", "label": "Second Wind", "hp_pct": 25},
                {"id": "mana_spring", "label": "Mana Spring", "mp_pct": 25},
                {"id": "herb", "label": "Herb Found", "item": "herb"},
            ],
        },
        "gamble": {"multipliers": [2, 3, 4, 5, 6], "enemy_damage_per_step": 0.25, "first_turn_only": True},
    }
    path = os.path.join(DATA, "rapid_mode.json")
    with open(path, "w", encoding="utf-8") as f:
        json.dump(out, f, indent=2)
        f.write("\n")
    rapid20 = sum(r.get("fights", 0) for r in rows if r["level"] < 20)
    classic20 = sum(r.get("classic_fights", 0) for r in rows if r["level"] < 20)
    print(f"wrote {os.path.relpath(path, ROOT)}: ~{rapid20:.0f} fights to level 20 (classic ~{classic20:.0f})")


if __name__ == "__main__":
    main()
