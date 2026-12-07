extends Node

const SAVE_STATE_ENV := "DW_SAVE_STATE_FILE"

# ── Persistent game state between scenes ─────────────────────────────────────

var hero_stats := {
	"name":   "ERDRICK",
	"level":  1,
	"hp":     15,
	"hp_max": 15,
	"mp":     0,
	"mp_max": 0,
	"str":    4,
	"agl":    4,
	"atk":    4,
	"def":    2,
	"exp":    0,
}

var gold:      int   = 0
var deaths: int = 0   # times the hero fell in battle (for playthrough telemetry)
var inventory: Array = []   # Array of { name, type, desc, ... }

# Where to spawn the hero on the next scene load
var spawn_tile   := Vector2i(4, 5)   # default: ThroneRoom start
var spawn_facing := "down"           # "down" | "up" | "left" | "right"
var come_from    := ""               # "throne_room" | "castle_1f" | ...

# Opened chests persist across scene changes
var opened_chests: Dictionary = {}

# Unlocked doors per map: { "map_id": true }
var unlocked_doors: Dictionary = {}

# Rainbow bridge — set when Rainbow Drop is used at the correct overworld tile
var bridge_built: bool = false

# Dungeon light. A lit torch lasts until the hero leaves the dungeon and RADIANT
# fades over steps, so both survive stairs between floors (DungeonMap syncs them).
var torch_active: bool = false
var radiant_steps_left: int = 0

# Battle debug: set by DebugLaunch when launching BattleTest scene
var battle_monster: String = "slime"

# Hero equipment and known spells
var spells: Array  = []   # spell IDs: ["heal", "hurt", ...]
var weapon: String = ""   # e.g. "copper_sword"
var armor:  String = ""   # e.g. "chain_mail"
var shield: String = ""   # e.g. "small_shield"

# Quest progression flags
var gwaelin_rescued: bool = false     # Princess Gwaelin found in the Swamp Cave
var gwaelin_returned: bool = false    # Princess Gwaelin brought back to King Lorik
var dragonlord_defeated: bool = false # Final boss beaten — the game is won
var golem_defeated: bool = false      # Cantlin's gatekeeper destroyed — the town is open
var charlock_passage_found: bool = false # Secret stairs behind Charlock's throne searched out
var game_completed: bool = false      # Victory reported to King Lorik (credits)

# King Lorik dialogue state
var king_intro_done: bool = false
var tile_debug_enabled: bool = false
var initial_scene_override: String = ""
var demo_mode_enabled: bool = false

# Developer QoL hotkey toggles
var encounters_disabled: bool = false
var double_speed: bool = false

# Rapid Mode (data/v1/rapid_mode.json): modern pacing chosen at "Begin a Rapid Quest"
# (or --rapid / DW_RAPID=1). Stat gains and spells still come from levels.json.
const RAPID_MODE_PATH := "res://data/v1/rapid_mode.json"
var rapid_mode: bool = false
var _rapid_cmdline: bool = false   # --rapid / DW_RAPID survive reset_to_new_game
var _rapid_data: Dictionary = {}

# Mutators (data/v1/mutators.json): optional rule changes modelled on Dragon Warrior
# Randomizer flags, picked on the New Quest screen (or --mutators a,b / DW_MUTATORS=a,b).
const MUTATORS_PATH := "res://data/v1/mutators.json"
var mutators: Array = []
var _mutators_cmdline: Array = []   # --mutators / DW_MUTATORS survive reset_to_new_game
var _mutator_data: Dictionary = {}

func _ready() -> void:
	var demo_env := OS.get_environment("DW_DEMO").to_lower()
	if demo_env in ["1", "true", "yes"]:
		demo_mode_enabled = true
	if OS.get_environment("DW_RAPID").to_lower() in ["1", "true", "yes"]:
		_rapid_cmdline = true
		rapid_mode = true
	if OS.get_environment("DW_MUTATORS") != "":
		_mutators_cmdline = parse_mutator_list(OS.get_environment("DW_MUTATORS"))
		set_mutators(_mutators_cmdline)
	_apply_save_state_override_from_env()
	_parse_cmdline_args()
	if initial_scene_override != "":
		var target_path := "res://scenes/%s.tscn" % initial_scene_override
		if ResourceLoader.exists(target_path):
			call_deferred("_jump_to_override_scene", target_path)

func _jump_to_override_scene(target_path: String) -> void:
	var tree := get_tree()
	if tree and tree.current_scene and tree.current_scene.name == "TitleScreen":
		print("[GameState] Jumping directly to save-state scene: ", target_path)
		tree.change_scene_to_file(target_path)

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		if event.ctrl_pressed and event.keycode == KEY_E:
			encounters_disabled = not encounters_disabled
			print("[GameState] Encounters Disabled: ", encounters_disabled)
			_show_hotkey_toast("Random Encounters: " + ("DISABLED" if encounters_disabled else "ENABLED"))
			get_viewport().set_input_as_handled()
		elif event.ctrl_pressed and event.keycode == KEY_T:
			double_speed = not double_speed
			print("[GameState] Double Speed: ", double_speed)
			_show_hotkey_toast("Hero Speed: " + ("2x DOUBLE" if double_speed else "1x NORMAL"))
			get_viewport().set_input_as_handled()

func _show_hotkey_toast(msg: String) -> void:
	var canvas := CanvasLayer.new()
	canvas.layer = 100
	var label := Label.new()
	label.text = " [HOTKEY] " + msg + " "
	label.position = Vector2(16, 16)
	label.add_theme_color_override("font_color", Color(1, 0.9, 0.2))
	label.add_theme_color_override("font_outline_color", Color.BLACK)
	label.add_theme_constant_override("outline_size", 4)
	canvas.add_child(label)
	get_tree().root.add_child(canvas)
	var tween := get_tree().create_tween()
	tween.tween_interval(1.5)
	tween.tween_property(label, "modulate:a", 0.0, 0.5)
	tween.tween_callback(canvas.queue_free)

func _parse_cmdline_args() -> void:
	var args := OS.get_cmdline_user_args() + OS.get_cmdline_args()
	for i in range(args.size()):
		var arg := str(args[i])
		if arg == "--king-intro-done":
			king_intro_done = true
		elif arg == "--demo" or arg == "-d":
			demo_mode_enabled = true
		elif arg == "--rapid":
			_rapid_cmdline = true
			rapid_mode = true
		elif arg == "--mutators" and i + 1 < args.size():
			_mutators_cmdline = parse_mutator_list(str(args[i + 1]))
			set_mutators(_mutators_cmdline)
		elif arg.begins_with("--mutators="):
			_mutators_cmdline = parse_mutator_list(arg.split("=")[1])
			set_mutators(_mutators_cmdline)
		elif arg == "--save-state-file" and i + 1 < args.size():
			_load_save_state_from_path(str(args[i + 1]))
		elif arg.begins_with("--save-state-file="):
			_load_save_state_from_path(arg.split("=")[1])
		elif arg == "--tile-debug" or arg == "--debug-tiles":
			tile_debug_enabled = true
		elif arg == "--tile" and i + 1 < args.size():
			var parsed_t: Variant = _parse_tile(str(args[i + 1]))
			if parsed_t != null:
				spawn_tile = parsed_t
				come_from = "debug"
		elif arg.begins_with("--tile="):
			var parsed_t: Variant = _parse_tile(arg.split("=")[1])
			if parsed_t != null:
				spawn_tile = parsed_t
				come_from = "debug"
		elif arg == "--facing" and i + 1 < args.size():
			spawn_facing = str(args[i + 1])
		elif arg.begins_with("--facing="):
			spawn_facing = arg.split("=")[1]

func _apply_save_state_override_from_env() -> void:
	var save_state_path := OS.get_environment(SAVE_STATE_ENV)
	if save_state_path == "":
		return
	_load_save_state_from_path(save_state_path)

func _load_save_state_from_path(save_state_path: String) -> void:
	if not FileAccess.file_exists(save_state_path):
		push_warning("Save state override file missing: %s" % save_state_path)
		return
	var file := FileAccess.open(save_state_path, FileAccess.READ)
	if file == null:
		push_warning("Could not open save state override: %s" % save_state_path)
		return
	var parsed = JSON.parse_string(file.get_as_text())
	if typeof(parsed) != TYPE_DICTIONARY:
		push_warning("Save state override is not a dictionary: %s" % save_state_path)
		return
	_apply_save_state_override(parsed)
	print("[GameState] loaded save state override: %s" % save_state_path)

## Save files come in two spellings: camelCase (export_state_dict / save_to_disk) and the
## snake_case used by the bundled data/v1/save-states fixtures. Accept both.
const _SNAKE_SAVE_KEYS := {
	"hero_name": "heroName", "hero_level": "heroLevel", "hero_hp": "heroHp", "hero_hp_max": "heroHpMax",
	"hero_mp": "heroMp", "hero_mp_max": "heroMpMax", "hero_str": "heroStr", "hero_agl": "heroAgl",
	"hero_atk": "heroAtk", "hero_def": "heroDef", "hero_exp": "heroExp", "hero_weapon": "heroWeapon",
	"hero_armor": "heroArmor", "hero_shield": "heroShield", "hero_spells": "heroSpells",
	"opened_chests": "openedChests", "unlocked_doors": "unlockedDoors", "bridge_built": "bridgeBuilt",
	"gwaelin_rescued": "gwaelinRescued", "gwaelin_returned": "gwaelinReturned",
	"dragonlord_defeated": "dragonlordDefeated", "golem_defeated": "golemDefeated",
	"charlock_passage_found": "charlockPassageFound",
	"rapid_mode": "rapidMode",
}

static func normalize_save_keys(data: Dictionary) -> Dictionary:
	var out := data.duplicate(true)
	for snake in _SNAKE_SAVE_KEYS:
		var camel: String = _SNAKE_SAVE_KEYS[snake]
		if out.has(snake) and not out.has(camel):
			out[camel] = out[snake]
	return out

func _apply_save_state_override(raw: Dictionary) -> void:
	var data := normalize_save_keys(raw)
	if data.has("scene") and str(data.get("scene", "")) != "":
		initial_scene_override = str(data.get("scene", ""))
	if data.has("gold"):
		gold = int(data.get("gold", 0))
	if data.has("come_from"):
		come_from = str(data.get("come_from", ""))
	elif data.has("from"):
		come_from = str(data.get("from", ""))
	elif bool(data.get("kingIntroDone", data.get("king_intro_done", false))) or str(data.get("scene", "ThroneRoom")) != "ThroneRoom":
		come_from = "save"
	if data.has("facing"):
		spawn_facing = str(data.get("facing", spawn_facing))
	elif data.has("spawn_facing"):
		spawn_facing = str(data.get("spawn_facing", spawn_facing))
	if data.has("tile"):
		var parsed_tile: Variant = _parse_tile(str(data.get("tile", "")))
		if parsed_tile != null:
			spawn_tile = parsed_tile
	elif data.has("spawn_tile") and data.get("spawn_tile") is Array and data.get("spawn_tile").size() >= 2:
		var st_arr: Array = data.get("spawn_tile")
		spawn_tile = Vector2i(int(st_arr[0]), int(st_arr[1]))
	if data.has("bridgeBuilt"):
		bridge_built = bool(data.get("bridgeBuilt", false))
	elif data.has("bridge_built"):
		bridge_built = bool(data.get("bridge_built", false))
	torch_active = bool(data.get("torchActive", false))
	radiant_steps_left = int(data.get("radiantStepsLeft", 0))
	if data.has("kingIntroDone"):
		king_intro_done = bool(data.get("kingIntroDone", false))
	elif data.has("king_intro_done"):
		king_intro_done = bool(data.get("king_intro_done", false))
	if data.has("hero_stats") and data.get("hero_stats") is Dictionary:
		var hs: Dictionary = data.get("hero_stats")
		for k in hs.keys():
			hero_stats[k] = hs[k]
	if data.has("heroName"):
		hero_stats["name"] = str(data.get("heroName", hero_stats["name"]))
	if data.has("heroLevel"):
		hero_stats["level"] = int(data.get("heroLevel", hero_stats["level"]))
	if data.has("heroHp"):
		hero_stats["hp"] = int(data.get("heroHp", hero_stats["hp"]))
	if data.has("heroHpMax"):
		hero_stats["hp_max"] = int(data.get("heroHpMax", hero_stats["hp_max"]))
	if data.has("heroMp"):
		hero_stats["mp"] = int(data.get("heroMp", hero_stats["mp"]))
	if data.has("heroMpMax"):
		hero_stats["mp_max"] = int(data.get("heroMpMax", hero_stats["mp_max"]))
	if data.has("heroStr"):
		hero_stats["str"] = int(data.get("heroStr", hero_stats["str"]))
	if data.has("heroAgl"):
		hero_stats["agl"] = int(data.get("heroAgl", hero_stats["agl"]))
	if data.has("heroAtk"):
		hero_stats["atk"] = int(data.get("heroAtk", hero_stats["atk"]))
	if data.has("heroDef"):
		hero_stats["def"] = int(data.get("heroDef", hero_stats["def"]))
	if data.has("heroExp"):
		hero_stats["exp"] = int(data.get("heroExp", hero_stats["exp"]))
	if data.has("items") and data.get("items") is Array:
		inventory = _duplicate_array_of_dicts(data.get("items", []))
	elif data.has("inventory") and data.get("inventory") is Array:
		inventory = _duplicate_array_of_dicts(data.get("inventory", []))
	if data.has("openedChests"):
		opened_chests = _dictionary_of_true(data.get("openedChests", {}))
	if data.has("unlockedDoors"):
		unlocked_doors = _dictionary_of_true(data.get("unlockedDoors", {}))
	if data.has("heroSpells") and data.get("heroSpells") is Array:
		spells = data.get("heroSpells", []).duplicate(true)
	elif data.has("spells") and data.get("spells") is Array:
		spells = data.get("spells", []).duplicate(true)
	if data.has("heroWeapon"):
		weapon = str(data.get("heroWeapon", ""))
	elif data.has("weapon"):
		weapon = str(data.get("weapon", ""))
	if data.has("heroArmor"):
		armor = str(data.get("heroArmor", ""))
	elif data.has("armor"):
		armor = str(data.get("armor", ""))
	if data.has("heroShield"):
		shield = str(data.get("heroShield", ""))
	if data.has("gwaelinRescued"):
		gwaelin_rescued = bool(data.get("gwaelinRescued", false))
	if data.has("gwaelinReturned"):
		gwaelin_returned = bool(data.get("gwaelinReturned", false))
	if data.has("dragonlordDefeated"):
		dragonlord_defeated = bool(data.get("dragonlordDefeated", false))
	if data.has("golemDefeated"):
		golem_defeated = bool(data.get("golemDefeated", false))
	if data.has("charlockPassageFound"):
		charlock_passage_found = bool(data.get("charlockPassageFound", false))
	if data.has("rapidMode"):
		rapid_mode = bool(data.get("rapidMode", false)) or _rapid_cmdline
	if data.get("mutators") is Array:
		set_mutators((data.get("mutators") as Array) + _mutators_cmdline)
	# Explicit heroAtk/heroDef in a save state win over the equipment formula (debug fixtures rely on this).
	if not data.has("heroAtk") and not data.has("heroDef"):
		recompute_derived_stats()

func _parse_tile(tile_text: String) -> Variant:
	var parts := tile_text.split(",")
	if parts.size() != 2:
		return null
	return Vector2i(int(parts[0].strip_edges()), int(parts[1].strip_edges()))

func _duplicate_array_of_dicts(values: Array) -> Array:
	var result: Array = []
	for value in values:
		if value is Dictionary:
			result.append(value.duplicate(true))
		elif typeof(value) == TYPE_STRING:
			result.append({"name": str(value), "id": str(value), "desc": ""})
	return result

func _dictionary_of_true(value) -> Dictionary:
	var result: Dictionary = {}
	if value is Dictionary:
		for key in value.keys():
			if value[key]:
				result[key] = true
	elif value is Array:
		for key in value:
			result[str(key)] = true
	return result

func save_from_throne_room(inv: Array, g: int, stats: Dictionary, chests: Dictionary) -> void:
	inventory     = inv.duplicate(true)
	gold          = g
	hero_stats    = stats.duplicate(true)
	opened_chests = chests.duplicate(true)

## Public entry point for SaveSelect (or any future save/load UI) to apply a parsed
## save-state dictionary (same schema as data/v1/save-states/*.json and
## the --save-state-file debug.sh flag).
func load_state_dict(data: Dictionary) -> void:
	_apply_save_state_override(data)

## Resets all persistent state back to a brand-new game, matching the default values
## declared above. Used when the player picks "Begin a New Quest" from SaveSelect so
## leftover state from a previously-loaded save (or a prior debug run) doesn't leak in.
func reset_to_new_game(rapid: bool = false, new_mutators: Array = []) -> void:
	rapid_mode = rapid or _rapid_cmdline
	set_mutators(new_mutators + _mutators_cmdline)
	hero_stats = {
		"name":   "ERDRICK",
		"level":  1,
		"hp":     15,
		"hp_max": 15,
		"mp":     0,
		"mp_max": 0,
		"str":    4,
		"agl":    4,
		"atk":    4,
		"def":    2,
		"exp":    0,
	}
	gold            = 0
	inventory       = []
	spawn_tile      = Vector2i(4, 5)
	spawn_facing    = "down"
	come_from       = ""
	opened_chests   = {}
	unlocked_doors  = {}
	bridge_built    = false
	spells          = []
	weapon          = ""
	armor           = ""
	shield          = ""
	gwaelin_rescued = false
	gwaelin_returned = false
	dragonlord_defeated = false
	golem_defeated = false
	charlock_passage_found = false
	game_completed = false
	king_intro_done = false
	recompute_derived_stats()

# ── Equipment & progression ──────────────────────────────────────────────────

var _equip_db: Dictionary = {}   # item_id -> {"slot": "weapon"|"armor"|"shield", "attack"/"defense": int, "cost": int, "name": String}

func _load_equip_db() -> void:
	if not _equip_db.is_empty():
		return
	var sources := {
		"weapon": "res://data/v1/weapons.json",
		"armor": "res://data/v1/armor.json",
		"shield": "res://data/v1/shields.json",
	}
	for slot: String in sources:
		var f := FileAccess.open(sources[slot], FileAccess.READ)
		if not f:
			continue
		var parsed: Variant = JSON.parse_string(f.get_as_text())
		var records: Array = []
		if parsed is Array:
			records = parsed
		elif parsed is Dictionary:
			for k in ["weapons", "armor", "shields", "items", "records"]:
				if parsed.get(k) is Array:
					records = parsed[k]
					break
		for rec in records:
			if rec is Dictionary and rec.has("id"):
				var entry: Dictionary = rec.duplicate(true)
				entry["slot"] = slot
				_equip_db[str(rec["id"])] = entry

## Normalises an inventory entry to an equipment id (e.g. "Erdrick's Armor" -> "erdricks_armor").
func equipment_id_for(item: Variant) -> String:
	_load_equip_db()
	var raw_id := ""
	var raw_name := ""
	if item is Dictionary:
		raw_id = str(item.get("id", "")).to_lower()
		raw_name = str(item.get("name", "")).to_lower()
	else:
		raw_name = str(item).to_lower()
	if raw_id != "" and _equip_db.has(raw_id):
		return raw_id
	var norm := raw_name.replace("'", "").replace(" ", "_")
	if _equip_db.has(norm):
		return norm
	norm = raw_id.replace("'", "").replace(" ", "_")
	if _equip_db.has(norm):
		return norm
	return ""

func equipment_slot(item_id: String) -> String:
	_load_equip_db()
	return str(_equip_db.get(item_id, {}).get("slot", ""))

func equipment_info(item_id: String) -> Dictionary:
	_load_equip_db()
	return _equip_db.get(item_id, {})

func get_equipped(slot: String) -> String:
	match slot:
		"weapon": return weapon
		"armor": return armor
		"shield": return shield
	return ""

## Equips `item_id` into its slot and returns the previously equipped id ("" if none).
func equip_item(item_id: String) -> String:
	var slot := equipment_slot(item_id)
	var previous := get_equipped(slot)
	match slot:
		"weapon": weapon = item_id
		"armor": armor = item_id
		"shield": shield = item_id
		_: return ""
	recompute_derived_stats()
	return previous

func unequip_slot(slot: String) -> void:
	match slot:
		"weapon": weapon = ""
		"armor": armor = ""
		"shield": shield = ""
	recompute_derived_stats()

var _magic_armor_steps := 0

## NES rule: Erdrick's Armor restores 1 HP every step, Magic Armor 1 HP every 4 steps.
func apply_step_regen() -> void:
	var armor_id := equipment_id_for(armor) if armor != "" else ""
	if armor_id == "magic_armor":
		_magic_armor_steps = (_magic_armor_steps + 1) % 4
		if _magic_armor_steps != 0:
			return
	elif armor_id != "erdricks_armor":
		return
	var hp := int(hero_stats.get("hp", 0))
	var hp_max := int(hero_stats.get("hp_max", 0))
	if hp > 0 and hp < hp_max:
		hero_stats["hp"] = hp + 1

## Attack = Strength + weapon; Defense = Agility / 2 + armor + shield (NES Quest: Warrior Dragon formulas).
func recompute_derived_stats() -> void:
	_load_equip_db()
	var str_v := int(hero_stats.get("str", 4))
	var agl_v := int(hero_stats.get("agl", 4))
	var atk := str_v + int(_equip_db.get(weapon, {}).get("attack", 0))
	var def := int(agl_v / 2) + int(_equip_db.get(armor, {}).get("defense", 0)) + int(_equip_db.get(shield, {}).get("defense", 0))
	hero_stats["atk"] = maxi(1, atk)
	hero_stats["def"] = maxi(0, def)

func _level_table() -> Array:
	if DataManager and DataManager.is_loaded and not DataManager.levels.is_empty():
		return DataManager.levels
	var f := FileAccess.open("res://data/v1/levels.json", FileAccess.READ)
	if not f:
		return []
	var parsed: Variant = JSON.parse_string(f.get_as_text())
	if parsed is Array:
		return parsed
	if parsed is Dictionary and parsed.get("levels") is Array:
		return parsed["levels"]
	return []

func _level_entry(level: int) -> Dictionary:
	for entry in _level_table():
		var lv: int = 0
		var as_dict: Dictionary = {}
		if entry is Dictionary:
			as_dict = entry
			lv = int(entry.get("level", 0))
		elif entry is Object:
			lv = int(entry.get("level"))
			for k in ["level", "exp_required", "str_gain", "agi_gain", "hp_gain", "mp_gain", "spell"]:
				var v = entry.get(k)
				if v != null:
					as_dict[k] = v
		if lv == level:
			if rapid_mode and level > 1:
				var rx := rapid_exp_required(level)
				if rx >= 0:
					as_dict = as_dict.duplicate()
					as_dict["exp_required"] = rx
			elif level > 1 and exp_required_factor() < 1.0:
				as_dict = as_dict.duplicate()
				as_dict["exp_required"] = scale_exp_required(int(as_dict.get("exp_required", 0)))
			return as_dict
	return {}

# ── Mutators ─────────────────────────────────────────────────────────────────

func mutator_data() -> Dictionary:
	if _mutator_data.is_empty():
		var f := FileAccess.open(MUTATORS_PATH, FileAccess.READ)
		if f:
			var parsed: Variant = JSON.parse_string(f.get_as_text())
			if parsed is Dictionary:
				_mutator_data = parsed
	return _mutator_data

## Every mutator definition, in menu order.
func mutator_defs() -> Array:
	return mutator_data().get("mutators", [])

func mutator_def(id: String) -> Dictionary:
	for d in mutator_defs():
		if d is Dictionary and str(d.get("id", "")) == id:
			return d
	return {}

static func parse_mutator_list(text: String) -> Array:
	var out: Array = []
	for part in text.split(",", false):
		var id := part.strip_edges().to_lower()
		if id != "" and not out.has(id):
			out.append(id)
	return out

## Keeps known ids only (in definition order) and drops ids a later pick excludes.
func set_mutators(ids: Array) -> void:
	var wanted: Array = []
	for id in ids:
		var k := str(id).strip_edges().to_lower()
		if k != "" and not wanted.has(k):
			wanted.append(k)
	var picked: Array = []
	for d in mutator_defs():
		var id := str(d.get("id", ""))
		if wanted.has(id):
			picked.append(id)
	for id in picked.duplicate():
		for ex in mutator_def(str(id)).get("excludes", []):
			if picked.has(ex) and wanted.find(ex) < wanted.find(id):
				picked.erase(ex)
	mutators = picked
	var bus := get_node_or_null("/root/EventBus")
	if bus and bus.has_signal("mutators_changed"):
		bus.mutators_changed.emit(mutators.duplicate())

func has_mutator(id: String) -> bool:
	return mutators.has(id)

func has_item(item_id: String) -> bool:
	var want := item_id.to_lower()
	for it in inventory:
		var iid := ""
		var iname := ""
		if it is Dictionary:
			iid = str(it.get("id", "")).to_lower()
			iname = str(it.get("name", "")).to_lower()
		else:
			iname = str(it).to_lower()
		if iid == want or iname.replace("'", "").replace(" ", "_") == want:
			return true
	return false

## Fighter's Ring mutator: +2 attack while the ring is carried (applied where attack is read,
## so explicit heroAtk values in debug save states stay as written).
func ring_attack_bonus() -> int:
	return 2 if has_mutator("fighters_ring") and has_item("fighters_ring") else 0

## Leveling-speed mutators: 0.75 (Fast) or 0.5 (Very Fast) of the usual experience.
func exp_required_factor() -> float:
	if has_mutator("leveling_very_fast"):
		return 0.5
	if has_mutator("leveling_fast"):
		return 0.75
	return 1.0

func scale_exp_required(exp_required: int) -> int:
	var f := exp_required_factor()
	if f >= 1.0 or exp_required <= 0:
		return exp_required
	return maxi(1, int(round(exp_required * f)))

const _SPELL_WORDS := ["HEALMORE", "HURTMORE", "STOPSPELL", "RADIANT", "OUTSIDE", "RETURN", "REPEL", "SLEEP", "HURT"]
var _spell_regex: RegEx = null

## Modern Spell Names mutator: rewrites upper-case spell names in player-facing text.
func spell_text(text: String) -> String:
	if not has_mutator("modern_spell_names") or text == "":
		return text
	if _spell_regex == null:
		_spell_regex = RegEx.new()
		_spell_regex.compile("\\b(" + "|".join(_SPELL_WORDS) + ")\\b")
	var renames: Dictionary = mutator_data().get("spell_renames", {})
	var out := ""
	var last := 0
	for m in _spell_regex.search_all(text):
		out += text.substr(last, m.get_start() - last) + str(renames.get(m.get_string(), m.get_string()))
		last = m.get_end()
	return out + text.substr(last)

## Summer Sale mutator: a fixed 35-65% discount per item id; other prices pass through.
func sale_price(item_id: String, price: int, item_type: String = "") -> int:
	if not has_mutator("summer_sale"):
		return price
	if not (item_type in ["weapon", "armor", "shield"] or equipment_slot(item_id) != ""):
		return price
	var pct := 35 + int(abs(hash(item_id)) % 31)
	return maxi(1, int(round(price * (100 - pct) / 100.0)))

## Permanent Repel: as with REPEL, monsters weaker than the hero's defense stay away.
func repel_blocks(mon_data: Dictionary) -> bool:
	if not has_mutator("permanent_repel"):
		return false
	return int(mon_data.get("strength", 0)) < int(hero_stats.get("def", 0))

# ── Rapid Mode ───────────────────────────────────────────────────────────────

func rapid_data() -> Dictionary:
	if _rapid_data.is_empty():
		var f := FileAccess.open(RAPID_MODE_PATH, FileAccess.READ)
		if f:
			var parsed: Variant = JSON.parse_string(f.get_as_text())
			if parsed is Dictionary:
				_rapid_data = parsed
	return _rapid_data

func _rapid_level_row(level: int) -> Dictionary:
	for row in rapid_data().get("levels", []):
		if row is Dictionary and int(row.get("level", 0)) == level:
			return row
	return {}

## Rapid-curve total XP for `level`, or -1 when the level is not in the table.
func rapid_exp_required(level: int) -> int:
	var row := _rapid_level_row(level)
	return scale_exp_required(int(row.get("exp_required", -1))) if not row.is_empty() else -1

## Highest level a monster can teach in Rapid Mode: the last level its home
## region suits plus a small margin. Unknown monsters never cap (30).
func rapid_monster_cap(monster_key: String) -> int:
	var caps: Dictionary = rapid_data().get("monster_xp_caps", {})
	return int(caps.get(monster_key.to_lower(), 30))

## True when a fight against this monster still earns XP (always true in Classic).
func rapid_xp_allowed(monster_key: String) -> bool:
	if not rapid_mode:
		return true
	return int(hero_stats.get("level", 1)) < rapid_monster_cap(monster_key)

## Rapid Mode foe stat: non-boss monsters get foe_power's extra strength / HP, since
## with far fewer fights each one has to threaten the hero. stat is "strength" or "hp".
func rapid_foe_stat(monster_key: String, stat: String, base: int) -> int:
	if not rapid_mode:
		return base
	var fp: Dictionary = rapid_data().get("foe_power", {})
	if (fp.get("exempt", []) as Array).has(monster_key):
		return base
	var pct := int(fp.get(stat + "_pct", 0))
	return base + int(round(float(base) * float(pct) / 100.0))

## True when the monster's home region matches the hero's level, so Rapid
## bonuses and GAMBLE apply. An overpowered hero is never matched.
func rapid_is_matched(monster_key: String) -> bool:
	if not rapid_mode:
		return false
	var margin := int(rapid_data().get("cap_margin", 1))
	return int(hero_stats.get("level", 1)) <= rapid_monster_cap(monster_key) - margin

## XP this monster may actually award: 0 past its cap, and never enough to
## carry the hero past the cap level.
func rapid_clamp_exp(monster_key: String, amount: int) -> int:
	if not rapid_mode:
		return amount
	if not rapid_xp_allowed(monster_key):
		return 0
	var ceiling := rapid_exp_required(rapid_monster_cap(monster_key))
	if ceiling < 0:
		return amount
	return clampi(amount, 0, maxi(0, ceiling - int(hero_stats.get("exp", 0))))

## Gold multiplier for the hero's level (1.0 in Classic).
func rapid_gold_multiplier() -> float:
	if not rapid_mode:
		return 1.0
	var row := _rapid_level_row(int(hero_stats.get("level", 1)))
	return float(row.get("gold_multiplier", 1.0)) if not row.is_empty() else 1.0

func _roll_gain(v: Variant) -> int:
	if v is Array and v.size() >= 2:
		var lo := int(v[0])
		var hi := int(v[1])
		return lo if hi <= lo else lo + (randi() % (hi - lo + 1))
	if v is Array and v.size() == 1:
		return int(v[0])
	if v == null:
		return 0
	return int(v)

## Adds experience and applies every level-up the new total unlocks.
## Returns an Array of {level, str_gain, agi_gain, hp_gain, mp_gain, spell} dictionaries.
func add_exp(amount: int) -> Array:
	hero_stats["exp"] = int(hero_stats.get("exp", 0)) + maxi(0, amount)
	var gained: Array = []
	while true:
		var cur_level := int(hero_stats.get("level", 1))
		var next_entry := _level_entry(cur_level + 1)
		if next_entry.is_empty():
			break
		if int(hero_stats.get("exp", 0)) < int(next_entry.get("exp_required", 2147483647)):
			break
		var sg := _roll_gain(next_entry.get("str_gain", 0))
		var ag := _roll_gain(next_entry.get("agi_gain", 0))
		var hg := _roll_gain(next_entry.get("hp_gain", 0))
		var mg := _roll_gain(next_entry.get("mp_gain", 0))
		hero_stats["level"] = cur_level + 1
		hero_stats["str"] = int(hero_stats.get("str", 4)) + sg
		hero_stats["agl"] = int(hero_stats.get("agl", 4)) + ag
		hero_stats["hp_max"] = int(hero_stats.get("hp_max", 15)) + hg
		hero_stats["mp_max"] = int(hero_stats.get("mp_max", 0)) + mg
		hero_stats["hp"] = mini(int(hero_stats.get("hp_max", 15)), int(hero_stats.get("hp", 15)) + hg)
		hero_stats["mp"] = mini(int(hero_stats.get("mp_max", 0)), int(hero_stats.get("mp", 0)) + mg)
		var spell_id := ""
		if next_entry.get("spell") != null:
			spell_id = str(next_entry.get("spell"))
			if spell_id.to_lower() == "hurtmore" and has_mutator("no_hurtmore"):
				spell_id = ""
			if spell_id != "" and not spells.has(spell_id):
				spells.append(spell_id)
		gained.append({
			"level": cur_level + 1,
			"str_gain": sg,
			"agi_gain": ag,
			"hp_gain": hg,
			"mp_gain": mg,
			"spell": spell_id,
		})
		# Emitted per level so listeners (GameControlServer's /api/v1/events) see that level's stats.
		var bus := get_node_or_null("/root/EventBus")
		if bus:
			bus.level_up.emit(cur_level + 1, hg, mg, spell_id)
	if rapid_mode and not gained.is_empty() and bool(rapid_data().get("full_restore_on_level_up", false)):
		hero_stats["hp"] = int(hero_stats.get("hp_max", 15))
		hero_stats["mp"] = int(hero_stats.get("mp_max", 0))
	recompute_derived_stats()
	return gained

func has_spell(spell_id: String) -> bool:
	for s in spells:
		if str(s).to_lower() == spell_id.to_lower():
			return true
	return false

func is_game_won() -> bool:
	return dragonlord_defeated

func get_exp_to_next_level() -> int:
	var current_level: int = int(hero_stats.get("level", 1))
	var current_exp: int   = int(hero_stats.get("exp", 0))
	var next_level := current_level + 1

	if rapid_mode:
		var rx := rapid_exp_required(next_level)
		return maxi(0, rx - current_exp) if rx >= 0 else -1

	var lvl_data: Dictionary = {}
	if DataManager and DataManager.is_loaded:
		lvl_data = DataManager.get_level_data(next_level)

	if lvl_data.is_empty():
		var path := "res://data/v1/levels.json"
		if FileAccess.file_exists(path):
			var f := FileAccess.open(path, FileAccess.READ)
			if f:
				var parsed: Variant = JSON.parse_string(f.get_as_text())
				var store := LevelsDataStoreV1.from_value(parsed)
				if store:
					for entry in store.value:
						if entry.level == next_level:
							lvl_data = entry.to_value()
							break

	if not lvl_data.is_empty():
		var req_exp: int = scale_exp_required(int(lvl_data.get("exp_required", 0)))
		return max(0, req_exp - current_exp)

	return -1

func export_state_dict(scene_name: String = "ThroneRoom", current_tile: Vector2i = Vector2i(-1, -1), current_facing: String = "") -> Dictionary:
	var t := current_tile if current_tile != Vector2i(-1, -1) else spawn_tile
	var f := current_facing if current_facing != "" else spawn_facing
	return {
		"name": str(hero_stats.get("name", "ERDRICK")) + " - Lv." + str(hero_stats.get("level", 1)),
		"description": "Checkpoint at %s (%d,%d)" % [scene_name, t.x, t.y],
		"scene": scene_name,
		"tile": str(t.x) + "," + str(t.y),
		"facing": f,
		"come_from": come_from if come_from != "" else "save",
		"gold": gold,
		"heroName": str(hero_stats.get("name", "ERDRICK")),
		"heroLevel": int(hero_stats.get("level", 1)),
		"heroHp": int(hero_stats.get("hp", 15)),
		"heroHpMax": int(hero_stats.get("hp_max", 15)),
		"heroMp": int(hero_stats.get("mp", 0)),
		"heroMpMax": int(hero_stats.get("mp_max", 0)),
		"heroStr": int(hero_stats.get("str", 4)),
		"heroAgl": int(hero_stats.get("agl", 4)),
		"heroAtk": int(hero_stats.get("atk", 4)),
		"heroDef": int(hero_stats.get("def", 2)),
		"heroExp": int(hero_stats.get("exp", 0)),
		"heroWeapon": weapon,
		"heroArmor": armor,
		"heroShield": shield,
		"gwaelinRescued": gwaelin_rescued,
		"gwaelinReturned": gwaelin_returned,
		"dragonlordDefeated": dragonlord_defeated,
		"golemDefeated": golem_defeated,
		"charlockPassageFound": charlock_passage_found,
		"heroSpells": spells.duplicate(true),
		"items": inventory.duplicate(true),
		"openedChests": opened_chests.duplicate(true),
		"unlockedDoors": unlocked_doors.duplicate(true),
		"bridgeBuilt": bridge_built,
		"kingIntroDone": king_intro_done,
		"torchActive": torch_active,
		"radiantStepsLeft": radiant_steps_left,
		"rapidMode": rapid_mode,
		"mutators": mutators.duplicate(),
	}

func save_to_disk(filename: String = "adventure_log.json") -> bool:
	var dir_path := "user://saves"
	var err := DirAccess.make_dir_recursive_absolute(dir_path)
	if err != OK and err != ERR_ALREADY_EXISTS:
		push_warning("Could not create saves directory: %s" % dir_path)
	var full_path := dir_path.path_join(filename)
	var data := {
		"name": str(hero_stats.get("name", "ERDRICK")) + " - Lv." + str(hero_stats.get("level", 1)),
		"description": "Saved by King Lorik at Tantegel Castle.",
		"scene": "ThroneRoom",
		"tile": str(spawn_tile.x) + "," + str(spawn_tile.y),
		"facing": spawn_facing,
		"come_from": "save",
		"gold": gold,
		"heroName": str(hero_stats.get("name", "ERDRICK")),
		"heroLevel": int(hero_stats.get("level", 1)),
		"heroHp": int(hero_stats.get("hp", 15)),
		"heroHpMax": int(hero_stats.get("hp_max", 15)),
		"heroMp": int(hero_stats.get("mp", 0)),
		"heroMpMax": int(hero_stats.get("mp_max", 0)),
		"heroStr": int(hero_stats.get("str", 4)),
		"heroAgl": int(hero_stats.get("agl", 4)),
		"heroAtk": int(hero_stats.get("atk", 4)),
		"heroDef": int(hero_stats.get("def", 2)),
		"heroExp": int(hero_stats.get("exp", 0)),
		"heroWeapon": weapon,
		"heroArmor": armor,
		"heroShield": shield,
		"gwaelinRescued": gwaelin_rescued,
		"gwaelinReturned": gwaelin_returned,
		"dragonlordDefeated": dragonlord_defeated,
		"golemDefeated": golem_defeated,
		"charlockPassageFound": charlock_passage_found,
		"heroSpells": spells.duplicate(true),
		"items": inventory.duplicate(true),
		"openedChests": opened_chests.duplicate(true),
		"unlockedDoors": unlocked_doors.duplicate(true),
		"bridgeBuilt": bridge_built,
		"kingIntroDone": king_intro_done,
		"rapidMode": rapid_mode,
		"mutators": mutators.duplicate(),
	}
	var f := FileAccess.open(full_path, FileAccess.WRITE)
	if f == null:
		push_warning("Failed to open save file for writing: %s" % full_path)
		return false
	f.store_string(JSON.stringify(data, "  "))
	f.close()
	print("[GameState] Successfully saved game state to ", full_path)
	return true
