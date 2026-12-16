extends Node

var classes_data: Array = []
var xp_table: Array = []
var enemies_data: Array = []
var spells_data: Array = []

var gold: int = 400
var inventory: Array = []
var opened_chests: Dictionary = {}
var unlocked_doors: Dictionary = {}

# Story & Milestone Flags (Acts I through VIII — Complete FF1)
var party_created: bool = false
var talked_coneria_guard: bool = false
var bought_weapon_coneria: bool = false
var bought_armor_coneria: bool = false
var bought_white_magic_coneria: bool = false
var bought_black_magic_coneria: bool = false
var used_inn_coneria: bool = false
var king_intro_done: bool = false
var first_encounter_won: bool = false
var garland_defeated: bool = false
var princess_rescued: bool = false
var bridge_built: bool = false
var lute_obtained: bool = false

# Acts II-VIII Progression & Vehicles
var bikke_defeated: bool = false
var ship_obtained: bool = false
var ship_pos: Vector2i = Vector2i(211, 152)
var in_ship: bool = false
var crown_obtained: bool = false
var astos_defeated: bool = false
var crystal_obtained: bool = false
var herb_obtained: bool = false
var elf_prince_awake: bool = false
var mystic_key_obtained: bool = false
var tnt_obtained: bool = false
var canal_opened: bool = false
var adamant_obtained: bool = false
var excalibur_forged: bool = false
var vampire_defeated: bool = false
var ruby_obtained: bool = false
var titan_fed: bool = false
var rod_obtained: bool = false
var lich_defeated: bool = false
var orb_earth_lit: bool = false
var canoe_obtained: bool = false
var kary_defeated: bool = false
var orb_fire_lit: bool = false
var floater_obtained: bool = false
var airship_obtained: bool = false
var airship_pos: Vector2i = Vector2i(216, 235)
var in_airship: bool = false
var tail_obtained: bool = false
var class_promoted: bool = false
var bottle_obtained: bool = false
var oxyale_obtained: bool = false
var kraken_defeated: bool = false
var orb_water_lit: bool = false
var slab_obtained: bool = false
var lefeinish_learned: bool = false
var chime_obtained: bool = false
var cube_obtained: bool = false
var tiamat_defeated: bool = false
var orb_wind_lit: bool = false
var chaos_defeated: bool = false
var game_completed: bool = false

var tile_debug_enabled: bool = false
var next_map_id: int = -1
var current_map_id: int = 0
var overworld_return_tile: Vector2i = Vector2i(153, 162)
var map_registry: Dictionary = {}

# Telemetry counters
var battles_won: int = 0
var deaths: int = 0
var overworld_steps: int = 0
var encounters_enabled: bool = true

var spawn_tile: Vector2i = Vector2i(-1, -1)
var spawn_facing: String = "up"
var come_from: String = ""

var party: Array = []

const DEFAULT_NAMES := ["ZEST", "SAIL", "ROBO", "MAGE"]
const DEFAULT_CLASSES := ["Fighter", "Thief", "White Mage", "Black Mage"]
const CLASS_SLUGS := {
	"Fighter": "fighter",
	"Thief": "thief",
	"Black Belt": "black_belt",
	"Red Mage": "red_mage",
	"White Mage": "white_mage",
	"Black Mage": "black_mage",
	"Knight": "knight",
	"Ninja": "ninja",
	"Master": "master",
	"Red Wizard": "red_wizard",
	"White Wizard": "white_wizard",
	"Black Wizard": "black_wizard"
}

func _ready() -> void:
	_load_nes_tables()
	reset_to_new_game()

func _load_nes_tables() -> void:
	if FileAccess.file_exists("res://data/hero_classes.json"):
		var f := FileAccess.open("res://data/hero_classes.json", FileAccess.READ)
		if f:
			var parsed = JSON.parse_string(f.get_as_text())
			if parsed is Dictionary:
				classes_data = parsed.get("classes", [])
				xp_table = parsed.get("xpTable", [])
	if FileAccess.file_exists("res://data/bestiary_stats.json"):
		var f := FileAccess.open("res://data/bestiary_stats.json", FileAccess.READ)
		if f:
			var parsed = JSON.parse_string(f.get_as_text())
			if parsed is Dictionary:
				enemies_data = parsed.get("enemies", [])
	if FileAccess.file_exists("res://data/magic_catalog.json"):
		var f := FileAccess.open("res://data/magic_catalog.json", FileAccess.READ)
		if f:
			var parsed = JSON.parse_string(f.get_as_text())
			if parsed is Dictionary:
				spells_data = parsed.get("spells", [])
	if FileAccess.file_exists("res://data/maps/map_registry.json"):
		var f := FileAccess.open("res://data/maps/map_registry.json", FileAccess.READ)
		if f:
			var parsed = JSON.parse_string(f.get_as_text())
			if parsed is Dictionary:
				map_registry = parsed

func get_class_template(class_name_str: String) -> Dictionary:
	for c in classes_data:
		if str(c.get("name", "")).to_lower() == class_name_str.to_lower():
			return c
	return {
		"name": class_name_str,
		"startingStats": {"hp": 35, "str": 20, "agi": 5, "int": 1, "vit": 10, "luck": 5, "damage": 10, "hit": 10, "evade": 53, "magicDefense": 15, "mpLv1": 0}
	}

func make_party_member(char_name: String, class_name_str: String) -> Dictionary:
	var tpl := get_class_template(class_name_str)
	var st: Dictionary = tpl.get("startingStats", {})
	var cls := str(tpl.get("name", class_name_str))
	var hp_val := int(st.get("hp", 30))
	var agi_val := int(st.get("agi", 10))
	var mp_val := int(st.get("startingMpLv1", st.get("mpLv1", 0)))
	var m := {
		"name": char_name.substr(0, 4).to_upper(),
		"class": cls,
		"sprite_slug": CLASS_SLUGS.get(cls, "fighter"),
		"level": 1,
		"exp": 0,
		"hp": hp_val,
		"hp_max": hp_val,
		"mp": mp_val,
		"mp_max": mp_val,
		"str": int(st.get("str", 10)),
		"agi": agi_val,
		"int": int(st.get("int", 10)),
		"vit": int(st.get("vit", 10)),
		"luck": int(st.get("luck", 10)),
		"base_hit": int(st.get("baseHitPercent", st.get("hit", 10))),
		"attack": 0,
		"accuracy": 0,
		"defense": 0,
		"evade": 48 + agi_val,
		"magic_defense": int(st.get("baseMagicDefense", st.get("magicDefense", 15))),
		"weapon": STARTING_WEAPON.get(cls, ""),
		"armor": "Cloth",
		"shield": "",
		"spells": []
	}
	recompute_member(m)
	return m

# ── Equipment (NES Coneria stock; damage/absorb values from the FF1 item tables) ──
const STARTING_WEAPON := {
	"Fighter": "Sm.Knife", "Thief": "Sm.Knife", "Black Belt": "", "Red Mage": "Sm.Knife",
	"White Mage": "Staff", "Black Mage": "Staff"
}
const WEAPONS := {
	"Nunchaku": {"damage": 12, "hit": 0, "price": 10, "classes": ["Fighter", "Black Belt"]},
	"Sm.Knife": {"damage": 5, "hit": 10, "price": 5, "classes": ["Fighter", "Thief", "Red Mage", "Black Mage"]},
	"Knife": {"damage": 5, "hit": 10, "price": 5, "classes": ["Fighter", "Thief", "Red Mage", "Black Mage"]},
	"Staff": {"damage": 6, "hit": 0, "price": 5, "classes": ["Fighter", "Black Belt", "Red Mage", "White Mage", "Black Mage"]},
	"Rapier": {"damage": 9, "hit": 5, "price": 10, "classes": ["Fighter", "Thief", "Red Mage"]},
	"Hammer": {"damage": 9, "hit": 0, "price": 10, "classes": ["Fighter", "White Mage"]},
	"Iron Hammer": {"damage": 9, "hit": 0, "price": 10, "classes": ["Fighter", "White Mage"]},
	"Short Sword": {"damage": 15, "hit": 10, "price": 550, "classes": ["Fighter", "Thief", "Red Mage"]},
	"Hand Axe": {"damage": 16, "hit": 5, "price": 550, "classes": ["Fighter"]},
	"Scimitar": {"damage": 10, "hit": 10, "price": 200, "classes": ["Fighter", "Thief", "Red Mage"]},
	"Iron Nunchaku": {"damage": 16, "hit": 0, "price": 200, "classes": ["Fighter", "Black Belt"]},
	"Large Dagger": {"damage": 7, "hit": 10, "price": 175, "classes": ["Fighter", "Thief", "Red Mage", "Black Mage"]},
	"Iron Staff": {"damage": 14, "hit": 0, "price": 200, "classes": ["Fighter", "Black Belt", "White Mage"]},
	"Sabre": {"damage": 13, "hit": 5, "price": 450, "classes": ["Fighter", "Thief", "Red Mage"]},
	"Long Sword": {"damage": 20, "hit": 5, "price": 1500, "classes": ["Fighter", "Red Mage"]},
	"Great Axe": {"damage": 22, "hit": 5, "price": 2000, "classes": ["Fighter"]},
	"Falchion": {"damage": 15, "hit": 5, "price": 450, "classes": ["Fighter", "Thief", "Red Mage"]},
	"Silver Knife": {"damage": 10, "hit": 15, "price": 800, "classes": ["Fighter", "Thief", "Red Mage", "Black Mage"]},
	"Silver Sword": {"damage": 23, "hit": 15, "price": 4000, "classes": ["Fighter", "Thief", "Red Mage"]},
	"Silver Hammer": {"damage": 12, "hit": 5, "price": 2500, "classes": ["Fighter", "White Mage"]},
	"Silver Axe": {"damage": 25, "hit": 10, "price": 4500, "classes": ["Fighter"]},
	"Flame Sword": {"damage": 26, "hit": 20, "price": 10000, "classes": ["Fighter", "Red Mage"]},
	"Ice Brand": {"damage": 29, "hit": 25, "price": 15000, "classes": ["Fighter", "Red Mage"]},
	"Dragon Sword": {"damage": 19, "hit": 15, "price": 8000, "classes": ["Fighter", "Thief", "Red Mage"]},
	"Giant Sword": {"damage": 21, "hit": 20, "price": 8000, "classes": ["Fighter"]},
	"Sun Sword": {"damage": 32, "hit": 30, "price": 20000, "classes": ["Fighter", "Red Mage"]},
	"Coral Sword": {"damage": 19, "hit": 15, "price": 8000, "classes": ["Fighter", "Thief", "Red Mage"]},
	"Were Sword": {"damage": 18, "hit": 15, "price": 6000, "classes": ["Fighter", "Thief", "Red Mage"]},
	"Rune Sword": {"damage": 18, "hit": 15, "price": 5000, "classes": ["Fighter", "Thief", "Red Mage"]},
	"Power Staff": {"damage": 12, "hit": 0, "price": 12000, "classes": ["Fighter", "Black Belt", "Red Mage", "White Mage", "Black Mage"]},
	"Light Axe": {"damage": 28, "hit": 15, "price": 10000, "classes": ["Fighter"]},
	"Heal Staff": {"damage": 6, "hit": 0, "price": 25000, "classes": ["White Mage"]},
	"Mage Staff": {"damage": 12, "hit": 10, "price": 25000, "classes": ["Black Mage"]},
	"Defense": {"damage": 30, "hit": 35, "price": 40000, "classes": ["Fighter", "Thief", "Red Mage"]},
	"Wizard Staff": {"damage": 15, "hit": 15, "price": 50000, "classes": ["Black Mage"]},
	"Vorpal": {"damage": 24, "hit": 25, "price": 30000, "classes": ["Fighter", "Thief", "Red Mage"]},
	"CatClaw": {"damage": 22, "hit": 35, "price": 65000, "classes": ["Fighter", "Thief", "Red Mage", "Black Mage"]},
	"Thor Hammer": {"damage": 18, "hit": 15, "price": 40000, "classes": ["Fighter", "White Mage"]},
	"Bane Sword": {"damage": 22, "hit": 20, "price": 60000, "classes": ["Fighter", "Thief", "Red Mage"]},
	"Katana": {"damage": 33, "hit": 35, "price": 60000, "classes": ["Thief"]},
	"Excalibur": {"damage": 45, "hit": 35, "price": 60000, "classes": ["Fighter"]},
	"Masamune": {"damage": 56, "hit": 50, "price": 60000, "classes": ["Fighter", "Thief", "Black Belt", "Red Mage", "White Mage", "Black Mage"]}
}
const ARMORS := {
	"Cloth": {"absorb": 1, "slot": "armor", "price": 10, "classes": ["Fighter", "Thief", "Black Belt", "Red Mage", "White Mage", "Black Mage"]},
	"Wooden Armor": {"absorb": 4, "slot": "armor", "price": 50, "classes": ["Fighter", "Thief", "Black Belt", "Red Mage"]},
	"Leather Armor": {"absorb": 8, "slot": "armor", "price": 50, "classes": ["Fighter", "Thief", "Black Belt", "Red Mage"]},
	"Chain Mail": {"absorb": 15, "slot": "armor", "price": 80, "classes": ["Fighter", "Red Mage"]},
	"Iron Armor": {"absorb": 24, "slot": "armor", "price": 800, "classes": ["Fighter"]},
	"Steel Armor": {"absorb": 34, "slot": "armor", "price": 45000, "classes": ["Fighter"]},
	"Silver Armor": {"absorb": 18, "slot": "armor", "price": 7500, "classes": ["Fighter", "Red Mage"]},
	"Flame Armor": {"absorb": 34, "slot": "armor", "price": 30000, "classes": ["Fighter"]},
	"Ice Armor": {"absorb": 34, "slot": "armor", "price": 30000, "classes": ["Fighter"]},
	"Opal Armor": {"absorb": 42, "slot": "armor", "price": 60000, "classes": ["Fighter"]},
	"Dragon Armor": {"absorb": 42, "slot": "armor", "price": 60000, "classes": ["Fighter"]},
	"Copper Bracelet": {"absorb": 4, "slot": "armor", "price": 1000, "classes": ["Fighter", "Thief", "Black Belt", "Red Mage", "White Mage", "Black Mage"]},
	"Silver Bracelet": {"absorb": 15, "slot": "armor", "price": 5000, "classes": ["Fighter", "Thief", "Black Belt", "Red Mage", "White Mage", "Black Mage"]},
	"Gold Bracelet": {"absorb": 24, "slot": "armor", "price": 50000, "classes": ["Fighter", "Thief", "Black Belt", "Red Mage", "White Mage", "Black Mage"]},
	"Opal Bracelet": {"absorb": 34, "slot": "armor", "price": 65000, "classes": ["Fighter", "Thief", "Black Belt", "Red Mage", "White Mage", "Black Mage"]},
	"White Shirt": {"absorb": 24, "slot": "armor", "price": 20000, "classes": ["White Mage"]},
	"Black Shirt": {"absorb": 24, "slot": "armor", "price": 20000, "classes": ["Black Mage"]},
	"Wooden Shield": {"absorb": 2, "slot": "shield", "price": 15, "classes": ["Fighter"]},
	"Iron Shield": {"absorb": 4, "slot": "shield", "price": 100, "classes": ["Fighter"]},
	"Silver Shield": {"absorb": 8, "slot": "shield", "price": 2500, "classes": ["Fighter", "Thief"]},
	"Flame Shield": {"absorb": 12, "slot": "shield", "price": 10000, "classes": ["Fighter", "Thief"]},
	"Ice Shield": {"absorb": 12, "slot": "shield", "price": 10000, "classes": ["Fighter", "Thief"]},
	"Opal Shield": {"absorb": 16, "slot": "shield", "price": 15000, "classes": ["Fighter"]},
	"Aegis Shield": {"absorb": 16, "slot": "shield", "price": 40000, "classes": ["Fighter"]},
	"Buckler": {"absorb": 2, "slot": "shield", "price": 2500, "classes": ["Fighter", "Thief", "Red Mage"]},
	"ProCape": {"absorb": 8, "slot": "shield", "price": 20000, "classes": ["Fighter", "Thief", "Red Mage", "White Mage", "Black Mage"]},
	"Cap": {"absorb": 1, "slot": "helmet", "price": 80, "classes": ["Fighter", "Thief", "Black Belt", "Red Mage", "White Mage", "Black Mage"]},
	"Wooden Helmet": {"absorb": 3, "slot": "helmet", "price": 100, "classes": ["Fighter"]},
	"Iron Helmet": {"absorb": 5, "slot": "helmet", "price": 450, "classes": ["Fighter"]},
	"Silver Helmet": {"absorb": 6, "slot": "helmet", "price": 2500, "classes": ["Fighter", "Thief"]},
	"Opal Helmet": {"absorb": 8, "slot": "helmet", "price": 10000, "classes": ["Fighter"]},
	"Heal Helmet": {"absorb": 6, "slot": "helmet", "price": 20000, "classes": ["Fighter", "Thief"]},
	"Ribbon": {"absorb": 1, "slot": "helmet", "price": 60000, "classes": ["Fighter", "Thief", "Black Belt", "Red Mage", "White Mage", "Black Mage"]}
}
const PROMOTION_MAP := {
	"Fighter": "Knight",
	"Thief": "Ninja",
	"Black Belt": "Master",
	"Red Mage": "Red Wizard",
	"White Mage": "White Wizard",
	"Black Mage": "Black Wizard"
}
const BASE_CLASS := {"Knight": "Fighter", "Ninja": "Thief", "Master": "Black Belt", "Red Wizard": "Red Mage", "White Wizard": "White Mage", "Black Wizard": "Black Mage"}
const SPELL_SCHOOLS := {"white": ["White Mage", "Red Mage"], "black": ["Black Mage", "Red Mage"]}
const MAX_LEVEL := 50
const SAVE_PATH := "user://save.json"
const TEST_SAVE_PATH := "user://save_e2e.json"

func base_class(cls: String) -> String:
	return BASE_CLASS.get(cls, cls)

func can_equip(m: Dictionary, item_name: String) -> bool:
	var cls := base_class(str(m.get("class", "")))
	if WEAPONS.has(item_name):
		return cls in WEAPONS[item_name]["classes"]
	if ARMORS.has(item_name):
		return cls in ARMORS[item_name]["classes"]
	return false

func can_learn(m: Dictionary, spell_name: String) -> bool:
	var sp := get_spell(spell_name)
	if sp.is_empty():
		return false
	return base_class(str(m.get("class", ""))) in SPELL_SCHOOLS.get(str(sp.get("school", "")), [])

func get_spell(spell_name: String) -> Dictionary:
	for s in spells_data:
		if str(s.get("name", "")) == spell_name:
			return s
	return {}

func recompute_member(m: Dictionary) -> void:
	var w: Dictionary = WEAPONS.get(str(m.get("weapon", "")), {})
	var str_val := int(m.get("str", 10))
	if base_class(str(m.get("class", ""))) == "Black Belt" and w.is_empty():
		m["attack"] = int(m.get("level", 1)) * 2 + int(str_val / 2) + 1
	else:
		m["attack"] = int(w.get("damage", 0)) + int(str_val / 2)
	m["accuracy"] = int(m.get("base_hit", 10)) + int(w.get("hit", 0))
	var absorb := 0
	for slot_key in ["armor", "shield", "helmet"]:
		absorb += int(ARMORS.get(str(m.get(slot_key, "")), {}).get("absorb", 0))
	m["defense"] = absorb
	m["evade"] = 48 + int(m.get("agi", 5))

func is_alive(m: Dictionary) -> bool:
	return int(m.get("hp", 0)) > 0

func living_members() -> Array:
	var out: Array = []
	for m in party:
		if m is Dictionary and is_alive(m):
			out.append(m)
	return out

func party_wiped() -> bool:
	return living_members().is_empty()

func restore_party(revive: bool = true) -> void:
	for m in party:
		if m is Dictionary:
			if revive or is_alive(m):
				m["hp"] = int(m.get("hp_max", 30))
			m["mp"] = int(m.get("mp_max", 0))

func xp_for_level(lv: int) -> int:
	for row in xp_table:
		if int(row.get("level", 0)) == lv:
			return int(row.get("xp", 0))
	return 999999

func _level_up(m: Dictionary) -> Array:
	var msgs: Array = []
	var new_lv := int(m.get("level", 1)) + 1
	m["level"] = new_lv
	var tpl := get_class_template(base_class(str(m.get("class", ""))))
	var growth: Dictionary = {}
	for g in tpl.get("levelUpGrowth", []):
		if int(g.get("level", 0)) == new_lv:
			growth = g
			break
	var guaranteed: Array = growth.get("guaranteedStats", [])
	var stat_keys := {"STR": "str", "AGI": "agi", "INT": "int", "VIT": "vit", "LCK": "luck"}
	var raised: Array = []
	for code in stat_keys.keys():
		if code in guaranteed or randi() % 4 == 0:
			m[stat_keys[code]] = int(m.get(stat_keys[code], 1)) + 1
			raised.append(code)
	var hp_gain := int(int(m.get("vit", 5)) / 4) + 1
	if bool(growth.get("strongHp", false)):
		hp_gain += 20 + randi() % 6
	m["hp_max"] = min(999, int(m.get("hp_max", 30)) + hp_gain)
	m["hp"] = min(int(m["hp_max"]), int(m.get("hp", 0)) + hp_gain)
	m["base_hit"] = int(m.get("base_hit", 5)) + int(tpl.get("hitPercentGrowthPerLevel", 1))
	m["magic_defense"] = int(m.get("magic_defense", 15)) + int(tpl.get("magicDefenseGrowthPerLevel", 1))
	if 1 in growth.get("mpGains", []) or (int(m.get("mp_max", 0)) > 0 and growth.get("mpGains", []).size() > 0):
		m["mp_max"] = min(9, int(m.get("mp_max", 0)) + 1)
		m["mp"] = min(int(m["mp_max"]), int(m.get("mp", 0)) + 1)
	recompute_member(m)
	msgs.append("%s reached LEVEL %d!  HP +%d%s" % [str(m.get("name", "")), new_lv, hp_gain, ("  " + " ".join(raised) + " up") if not raised.is_empty() else ""])
	return msgs

func gain_exp(xp_each: int) -> Array:
	var msgs: Array = []
	for m in party:
		if not (m is Dictionary) or not is_alive(m):
			continue
		m["exp"] = int(m.get("exp", 0)) + xp_each
		while int(m.get("level", 1)) < MAX_LEVEL and int(m["exp"]) >= xp_for_level(int(m.get("level", 1)) + 1):
			msgs.append_array(_level_up(m))
	return msgs

func set_party_level(lv: int) -> void:
	for m in party:
		if not (m is Dictionary):
			continue
		while int(m.get("level", 1)) < min(lv, MAX_LEVEL):
			m["exp"] = max(int(m.get("exp", 0)), xp_for_level(int(m.get("level", 1)) + 1))
			_level_up(m)
	restore_party(true)

func save_path() -> String:
	return TEST_SAVE_PATH if tile_debug_enabled else SAVE_PATH

func has_save() -> bool:
	return FileAccess.file_exists(save_path())

func save_game(scene_name: String, hero_pos: Vector2i, facing_str: String) -> bool:
	var f := FileAccess.open(save_path(), FileAccess.WRITE)
	if f == null:
		return false
	f.store_string(JSON.stringify(export_checkpoint_dict(scene_name, hero_pos, facing_str), "  "))
	f.close()
	return true

func load_game() -> String:
	if not has_save():
		return ""
	var f := FileAccess.open(save_path(), FileAccess.READ)
	if f == null:
		return ""
	var parsed = JSON.parse_string(f.get_as_text())
	f.close()
	if not (parsed is Dictionary):
		return ""
	reset_to_new_game()
	apply_checkpoint_dict(parsed)
	spawn_tile = Vector2i(int(parsed.get("x", 11)), int(parsed.get("y", 19)))
	spawn_facing = str(parsed.get("facing", "down"))
	return str(parsed.get("scene", "Coneria"))

func orbs_lit_count() -> int:
	return int(orb_earth_lit) + int(orb_fire_lit) + int(orb_water_lit) + int(orb_wind_lit)

func all_orbs_lit() -> bool:
	return orb_earth_lit and orb_fire_lit and orb_water_lit and orb_wind_lit

func has_key_item(item_name: String) -> bool:
	var q := item_name.to_lower()
	for it in inventory:
		if it is Dictionary and str(it.get("name", "")).to_lower() == q:
			return true
	return false

func add_key_item(item_name: String, desc: String = "Key Item") -> void:
	if not has_key_item(item_name):
		inventory.append({"name": item_name, "type": "key", "desc": desc})

func promote_party_classes() -> Array:
	var msgs: Array = []
	class_promoted = true
	for m in party:
		if not (m is Dictionary):
			continue
		var cur_cls := str(m.get("class", "Fighter"))
		if PROMOTION_MAP.has(cur_cls):
			var new_cls: String = PROMOTION_MAP[cur_cls]
			m["class"] = new_cls
			m["sprite_slug"] = CLASS_SLUGS.get(new_cls, m.get("sprite_slug", "fighter"))
			if new_cls in ["Knight", "Ninja"] and int(m.get("mp_max", 0)) < 4:
				m["mp_max"] = 4
				m["mp"] = 4
			recompute_member(m)
			msgs.append("%s promoted from %s to %s!" % [str(m.get("name", "")), cur_cls, new_cls])
	return msgs

func reset_to_new_game() -> void:
	gold = 400
	inventory = []
	opened_chests = {}
	unlocked_doors = {}
	party_created = false
	talked_coneria_guard = false
	bought_weapon_coneria = false
	bought_armor_coneria = false
	bought_white_magic_coneria = false
	bought_black_magic_coneria = false
	used_inn_coneria = false
	king_intro_done = false
	first_encounter_won = false
	garland_defeated = false
	princess_rescued = false
	bridge_built = false
	lute_obtained = false
	bikke_defeated = false
	ship_obtained = false
	ship_pos = Vector2i(211, 152)
	in_ship = false
	crown_obtained = false
	astos_defeated = false
	crystal_obtained = false
	herb_obtained = false
	elf_prince_awake = false
	mystic_key_obtained = false
	tnt_obtained = false
	canal_opened = false
	adamant_obtained = false
	excalibur_forged = false
	vampire_defeated = false
	ruby_obtained = false
	titan_fed = false
	rod_obtained = false
	lich_defeated = false
	orb_earth_lit = false
	canoe_obtained = false
	kary_defeated = false
	orb_fire_lit = false
	floater_obtained = false
	airship_obtained = false
	airship_pos = Vector2i(216, 235)
	in_airship = false
	tail_obtained = false
	class_promoted = false
	bottle_obtained = false
	oxyale_obtained = false
	kraken_defeated = false
	orb_water_lit = false
	slab_obtained = false
	lefeinish_learned = false
	chime_obtained = false
	cube_obtained = false
	tiamat_defeated = false
	orb_wind_lit = false
	chaos_defeated = false
	game_completed = false
	next_map_id = -1
	current_map_id = 0
	overworld_return_tile = Vector2i(153, 162)
	battles_won = 0
	deaths = 0
	overworld_steps = 0
	party = []
	for i in range(4):
		party.append(make_party_member(DEFAULT_NAMES[i], DEFAULT_CLASSES[i]))

func get_flag(flag_name: String) -> bool:
	match flag_name:
		"party_created": return party_created
		"talked_coneria_guard": return talked_coneria_guard
		"bought_weapon_coneria": return bought_weapon_coneria
		"bought_armor_coneria": return bought_armor_coneria
		"bought_white_magic_coneria": return bought_white_magic_coneria
		"bought_black_magic_coneria": return bought_black_magic_coneria
		"used_inn_coneria": return used_inn_coneria
		"king_intro_done": return king_intro_done
		"first_encounter_won": return first_encounter_won
		"garland_defeated": return garland_defeated
		"princess_rescued": return princess_rescued
		"bridge_built": return bridge_built
		"lute_obtained": return lute_obtained
	return false

func get_enemy_by_name(enemy_name: String) -> Dictionary:
	var q := enemy_name.strip_edges().to_lower()
	for e in enemies_data:
		if str(e.get("name", "")).to_lower() == q:
			return e
	for e in enemies_data:
		var n := str(e.get("name", "")).to_lower()
		var r := str(e.get("romName", "")).to_lower()
		if n == q or r == q or q in n:
			return e
	return {
		"name": enemy_name.to_upper(),
		"hp": 8,
		"attack": 4,
		"accuracy": 2,
		"hits": 1,
		"critRate": 1,
		"defense": 4,
		"evade": 6,
		"magicDefense": 16,
		"xp": 6,
		"gold": 6
	}

func hero_stats_summary() -> Dictionary:
	if party.is_empty():
		reset_to_new_game()
	var leader: Dictionary = party[0]
	var spells_all: Array = []
	for m in party:
		if m is Dictionary:
			for sp in m.get("spells", []):
				if not (sp in spells_all):
					spells_all.append(sp)
	return {
		"name": leader.get("name", "ZEST"),
		"class": leader.get("class", "Fighter"),
		"level": leader.get("level", 1),
		"hp": leader.get("hp", 35),
		"hp_max": leader.get("hp_max", 35),
		"mp": _first_caster().get("mp", 0),
		"mp_max": _first_caster().get("mp_max", 0),
		"str": leader.get("str", 20),
		"agi": leader.get("agi", 5),
		"int": leader.get("int", 1),
		"vit": leader.get("vit", 10),
		"luck": leader.get("luck", 5),
		"attack": leader.get("attack", 14),
		"defense": leader.get("defense", 2),
		"exp": leader.get("exp", 0),
		"gold": gold,
		"weapon": leader.get("weapon", ""),
		"armor": leader.get("armor", "Cloth"),
		"spells": spells_all
	}

func _first_caster() -> Dictionary:
	for m in party:
		if m is Dictionary and int(m.get("mp_max", 0)) > 0:
			return m
	return {}

func export_checkpoint_dict(scene_name: String, hero_pos: Vector2i, facing_str: String) -> Dictionary:
	return {
		"version": 1,
		"game": "Fantasy: Light Warriors (WIP)",
		"scene": scene_name,
		"x": hero_pos.x,
		"y": hero_pos.y,
		"facing": facing_str,
		"gold": gold,
		"party": party.duplicate(true),
		"inventory": inventory.duplicate(true),
		"opened_chests": opened_chests.duplicate(true),
		"unlocked_doors": unlocked_doors.duplicate(true),
		"flags": {
			"party_created": party_created,
			"talked_coneria_guard": talked_coneria_guard,
			"bought_weapon_coneria": bought_weapon_coneria,
			"bought_armor_coneria": bought_armor_coneria,
			"bought_white_magic_coneria": bought_white_magic_coneria,
			"bought_black_magic_coneria": bought_black_magic_coneria,
			"used_inn_coneria": used_inn_coneria,
			"king_intro_done": king_intro_done,
			"first_encounter_won": first_encounter_won,
			"garland_defeated": garland_defeated,
			"princess_rescued": princess_rescued,
			"bridge_built": bridge_built,
			"lute_obtained": lute_obtained,
			"bikke_defeated": bikke_defeated,
			"ship_obtained": ship_obtained,
			"crown_obtained": crown_obtained,
			"astos_defeated": astos_defeated,
			"crystal_obtained": crystal_obtained,
			"herb_obtained": herb_obtained,
			"elf_prince_awake": elf_prince_awake,
			"mystic_key_obtained": mystic_key_obtained,
			"tnt_obtained": tnt_obtained,
			"canal_opened": canal_opened,
			"adamant_obtained": adamant_obtained,
			"excalibur_forged": excalibur_forged,
			"vampire_defeated": vampire_defeated,
			"ruby_obtained": ruby_obtained,
			"titan_fed": titan_fed,
			"rod_obtained": rod_obtained,
			"lich_defeated": lich_defeated,
			"orb_earth_lit": orb_earth_lit,
			"canoe_obtained": canoe_obtained,
			"kary_defeated": kary_defeated,
			"orb_fire_lit": orb_fire_lit,
			"floater_obtained": floater_obtained,
			"airship_obtained": airship_obtained,
			"tail_obtained": tail_obtained,
			"class_promoted": class_promoted,
			"bottle_obtained": bottle_obtained,
			"oxyale_obtained": oxyale_obtained,
			"kraken_defeated": kraken_defeated,
			"orb_water_lit": orb_water_lit,
			"slab_obtained": slab_obtained,
			"lefeinish_learned": lefeinish_learned,
			"chime_obtained": chime_obtained,
			"cube_obtained": cube_obtained,
			"tiamat_defeated": tiamat_defeated,
			"orb_wind_lit": orb_wind_lit,
			"chaos_defeated": chaos_defeated,
			"game_completed": game_completed
		},
		"vehicles": {
			"ship_x": ship_pos.x, "ship_y": ship_pos.y, "in_ship": in_ship,
			"airship_x": airship_pos.x, "airship_y": airship_pos.y, "in_airship": in_airship,
			"current_map_id": current_map_id,
			"ow_ret_x": overworld_return_tile.x, "ow_ret_y": overworld_return_tile.y
		},
		"telemetry": {
			"battles_won": battles_won,
			"deaths": deaths,
			"overworld_steps": overworld_steps
		}
	}

func apply_checkpoint_dict(data: Dictionary) -> void:
	gold = int(data.get("gold", 400))
	if data.has("party") and data["party"] is Array and not (data["party"] as Array).is_empty():
		party = (data["party"] as Array).duplicate(true)
		for m in party:
			if m is Dictionary:
				_migrate_member(m)
	if data.has("inventory") and data["inventory"] is Array:
		inventory = (data["inventory"] as Array).duplicate(true)
	if data.has("opened_chests") and data["opened_chests"] is Dictionary:
		opened_chests = (data["opened_chests"] as Dictionary).duplicate(true)
	if data.has("unlocked_doors") and data["unlocked_doors"] is Dictionary:
		unlocked_doors = (data["unlocked_doors"] as Dictionary).duplicate(true)
	var fl: Dictionary = data.get("flags", {}) if data.get("flags") is Dictionary else {}
	party_created = bool(fl.get("party_created", true))
	talked_coneria_guard = bool(fl.get("talked_coneria_guard", false))
	bought_weapon_coneria = bool(fl.get("bought_weapon_coneria", false))
	bought_armor_coneria = bool(fl.get("bought_armor_coneria", false))
	bought_white_magic_coneria = bool(fl.get("bought_white_magic_coneria", false))
	bought_black_magic_coneria = bool(fl.get("bought_black_magic_coneria", false))
	used_inn_coneria = bool(fl.get("used_inn_coneria", false))
	king_intro_done = bool(fl.get("king_intro_done", false))
	first_encounter_won = bool(fl.get("first_encounter_won", false))
	garland_defeated = bool(fl.get("garland_defeated", false))
	princess_rescued = bool(fl.get("princess_rescued", false))
	bridge_built = bool(fl.get("bridge_built", false))
	lute_obtained = bool(fl.get("lute_obtained", false))
	bikke_defeated = bool(fl.get("bikke_defeated", false))
	ship_obtained = bool(fl.get("ship_obtained", false))
	crown_obtained = bool(fl.get("crown_obtained", false))
	astos_defeated = bool(fl.get("astos_defeated", false))
	crystal_obtained = bool(fl.get("crystal_obtained", false))
	herb_obtained = bool(fl.get("herb_obtained", false))
	elf_prince_awake = bool(fl.get("elf_prince_awake", false))
	mystic_key_obtained = bool(fl.get("mystic_key_obtained", false))
	tnt_obtained = bool(fl.get("tnt_obtained", false))
	canal_opened = bool(fl.get("canal_opened", false))
	adamant_obtained = bool(fl.get("adamant_obtained", false))
	excalibur_forged = bool(fl.get("excalibur_forged", false))
	vampire_defeated = bool(fl.get("vampire_defeated", false))
	ruby_obtained = bool(fl.get("ruby_obtained", false))
	titan_fed = bool(fl.get("titan_fed", false))
	rod_obtained = bool(fl.get("rod_obtained", false))
	lich_defeated = bool(fl.get("lich_defeated", false))
	orb_earth_lit = bool(fl.get("orb_earth_lit", false))
	canoe_obtained = bool(fl.get("canoe_obtained", false))
	kary_defeated = bool(fl.get("kary_defeated", false))
	orb_fire_lit = bool(fl.get("orb_fire_lit", false))
	floater_obtained = bool(fl.get("floater_obtained", false))
	airship_obtained = bool(fl.get("airship_obtained", false))
	tail_obtained = bool(fl.get("tail_obtained", false))
	class_promoted = bool(fl.get("class_promoted", false))
	bottle_obtained = bool(fl.get("bottle_obtained", false))
	oxyale_obtained = bool(fl.get("oxyale_obtained", false))
	kraken_defeated = bool(fl.get("kraken_defeated", false))
	orb_water_lit = bool(fl.get("orb_water_lit", false))
	slab_obtained = bool(fl.get("slab_obtained", false))
	lefeinish_learned = bool(fl.get("lefeinish_learned", false))
	chime_obtained = bool(fl.get("chime_obtained", false))
	cube_obtained = bool(fl.get("cube_obtained", false))
	tiamat_defeated = bool(fl.get("tiamat_defeated", false))
	orb_wind_lit = bool(fl.get("orb_wind_lit", false))
	chaos_defeated = bool(fl.get("chaos_defeated", false))
	game_completed = bool(fl.get("game_completed", false))
	var veh: Dictionary = data.get("vehicles", {}) if data.get("vehicles") is Dictionary else {}
	if not veh.is_empty():
		ship_pos = Vector2i(int(veh.get("ship_x", 211)), int(veh.get("ship_y", 152)))
		in_ship = bool(veh.get("in_ship", false))
		airship_pos = Vector2i(int(veh.get("airship_x", 216)), int(veh.get("airship_y", 235)))
		in_airship = bool(veh.get("in_airship", false))
		current_map_id = int(veh.get("current_map_id", 0))
		overworld_return_tile = Vector2i(int(veh.get("ow_ret_x", 153)), int(veh.get("ow_ret_y", 162)))
	var tel: Dictionary = data.get("telemetry", {}) if data.get("telemetry") is Dictionary else {}
	battles_won = int(tel.get("battles_won", 0))
	deaths = int(tel.get("deaths", 0))
	overworld_steps = int(tel.get("overworld_steps", 0))

func _migrate_member(m: Dictionary) -> void:
	for k in ["level", "exp", "hp", "hp_max", "mp", "mp_max", "str", "agi", "int", "vit", "luck", "magic_defense"]:
		if m.has(k):
			m[k] = int(m[k])
	if not m.has("base_hit"):
		var tpl: Dictionary = get_class_template(base_class(str(m.get("class", "Fighter")))).get("startingStats", {})
		m["base_hit"] = int(tpl.get("baseHitPercent", 5))
	if not m.has("shield"):
		m["shield"] = ""
	recompute_member(m)
