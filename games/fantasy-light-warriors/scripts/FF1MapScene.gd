extends Node2D

const VW := 512
const VH := 480
const TILE_SIZE := 32 # 2x scale of 16x16 NES tiles
const SRC_TILE_SIZE := 16

@export var map_json_path: String = "res://data/maps/map_00_coneria.json"
@export var map_image_path: String = "res://assets/maps/coneria.png"
@export var music_path: String = "res://assets/music/7_-_town.mp3"
@export var default_spawn_tile: Vector2i = Vector2i(16, 21)
@export var default_spawn_facing: String = "up"
@export var map_key_id: String = "coneria"

const MENU_ITEMS := ["TALK", "SEARCH", "STATUS", "ITEM", "MAGIC", "WARP"]

var _map_data: Dictionary = {}
var _grid: Array = []
var _tile_defs: Dictionary = {}
var _npcs: Array = []
var _chests: Array = []
var _teleports: Array = []
var _doors_shops: Array = []

var _world_root: Node2D
var _bg_sprite: Sprite2D
var _hero_sprite: Sprite2D
var _ship_sprite: Sprite2D
var _airship_sprite: Sprite2D
var _npc_sprites: Dictionary = {}
var _chest_markers: Dictionary = {}

var _hero_tile: Vector2i = Vector2i(16, 21)
var _hero_facing: Vector2i = Vector2i(0, -1)
var _move_enabled: bool = true

# Smooth walking: _hero_tile changes at once (scripts and tests read it), while the
# sprite and camera glide to it at WALK_TILES_PER_SEC. Holding a direction keeps walking.
const WALK_TILES_PER_SEC := 6.5
var _view_tile: Vector2 = Vector2.ZERO
var _walk_phase: float = 0.0
var _npc_anim_time: float = 0.0
const ANIMATED_NPC_GFX := [17, 19, 21, 27, 28] # Broom, Bat, Fairy, Black Orb, Dragon

# UI & Dialog
var _ui_layer: CanvasLayer
var _hud_panel: Panel
var _hud_label: Label
var _dialog_panel: Panel
var _speaker_label: Label
var _dialog_label: Label
var _prompt_label: Label
var _dialog_active: bool = false
var _dialog_pages: Array[String] = []
var _current_page: int = 0
var _dialog_on_done: Callable = Callable()

# Command Menu
var _menu_panel: Panel
var _menu_open: bool = false
var _menu_index: int = 0
var _menu_item_labels: Array[Label] = []

# Status Panel
var _status_panel: Panel
var _status_open: bool = false
var _status_label: Label

# Authentic NES Shop Interior Overlay
var _shop_active: bool = false
var _shop_id: int = 0
var _shop_type_str: String = "WEAPON"
var _shop_cursor: int = 0
var _shop_bought_this_visit: bool = false
var _shop_panel: ColorRect
var _shop_header_panel: Panel
var _shop_type_label: Label
var _shop_msg_panel: Panel
var _shop_welcome_label: Label
var _shop_items_label: Label
var _shop_counter_tex: TextureRect
var _shop_party_sprites: Array[TextureRect] = []
var _shop_cmd_panel: Panel
var _shop_cmd_labels: Array[Label] = []
var _shop_hand_cursor: TextureRect
var _shop_gold_panel: Panel
var _shop_gold_label: Label
const SHOP_OPTIONS := ["Buy", "Sell", "Exit"]

# Battle Overlay
var _battle_active: bool = false
var _battle_panel: Panel
var _battle_enemy: Dictionary = {}
var _battle_enemy_hp: int = 0
var _battle_enemy_max_hp: int = 0
var _battle_msg_label: Label
var _battle_party_label: Label
var _battle_enemy_label: Label
var _battle_enemy_sprite: TextureRect
var _battle_cursor: int = 0
var _battle_phase: String = "INACTIVE"
var _battle_on_victory: Callable = Callable()
var _btl_backdrop: Panel
var _btl_party_arena: Panel
var _btl_hero_boxes: Array = []
var _btl_enemy_list_box: Panel
var _btl_actor_box: Panel
var _btl_actor_label: Label
var _btl_target_box: Panel
var _btl_target_label: Label
var _btl_dmg_box: Panel
var _btl_dmg_label: Label
var _btl_msg_box: Panel
var _btl_enemies: Array = []
var _btl_cmd_panel: Panel
var _btl_cmd_labels: Array[Label] = []
var _btl_target_marker: Label
var _btl_actor: int = -1
var _btl_actions: Array = []
var _btl_round: Array = []
var _btl_pages: Array = []
var _btl_list: Array = []
var _btl_list_cursor: int = 0
var _btl_pending: Dictionary = {}
var _btl_target_cursor: int = 0
var _btl_is_boss: bool = false
var _btl_fog: Dictionary = {}
var _btl_evade_bonus: Dictionary = {}

# Battle presentation: party sprites, action animations and sound. All of it is cosmetic:
# the battle rules finish instantly and the animations play over the result, so
# fast input (and the e2e brain) only cuts them short.
const BTL_PARTY_X := 384.0
const BTL_SFX_DIR := "res://assets/sfx/"
const BTL_MUSIC := "res://assets/music/16_-_battle_scene.mp3"
const BTL_VICTORY_MUSIC := "res://assets/music/17_-_victory.mp3"
const BTL_DEFEAT_MUSIC := "res://assets/music/19_-_dead_music.mp3"
const BTL_BACKDROPS := {"temple_of_fiends": 1, "coneria": 2, "overworld": 3, "coneria_castle_1f": 4, "coneria_castle_2f": 4}
const BTL_SPELL_COLORS := {
	"FIRE": Color(1.0, 0.45, 0.1), "LIT": Color(1.0, 1.0, 0.45), "CURE": Color(0.4, 1.0, 0.5),
	"FOG": Color(0.65, 0.75, 1.0), "RUSE": Color(0.8, 0.55, 1.0), "SLEP": Color(1.0, 0.6, 0.85),
	"LOCK": Color(0.4, 0.95, 1.0), "HARM": Color(1.0, 1.0, 0.95), "ITEM": Color(0.4, 1.0, 0.5),
}
var _btl_strip: TextureRect
var _btl_flash: ColorRect
var _btl_ally_marker: Label
var _btl_party_sprites: Array[TextureRect] = []
var _btl_party_home: Array[Vector2] = []
var _btl_fx: Dictionary = {}
var _btl_tween: Tween
var _btl_fx_nodes: Array = []
var _btl_sfx_players: Array[AudioStreamPlayer] = []
var _btl_sfx_next: int = 0
var _btl_sfx_cache: Dictionary = {}
var _btl_music: AudioStreamPlayer
var _scene_music_pos: float = 0.0
var _steps_since_battle: int = 0

# Debug Overlay
var _debug_active: bool = false
var _debug_overlay: CanvasLayer
var _debug_label: Label

var _music: AudioStreamPlayer

func _ready() -> void:
	var gs := get_node_or_null("/root/GameState")
	if gs and map_key_id == "dynamic" and gs.next_map_id >= 0:
		var reg_entry: Dictionary = gs.map_registry.get(str(gs.next_map_id), {})
		if not reg_entry.is_empty():
			map_json_path = str(reg_entry.get("jsonPath", map_json_path))
			map_image_path = str(reg_entry.get("imagePath", map_image_path))
			music_path = str(reg_entry.get("musicPath", music_path))
			map_key_id = str(reg_entry.get("slug", "map_%d" % gs.next_map_id))
			gs.current_map_id = gs.next_map_id
	elif gs:
		match map_key_id:
			"coneria": gs.current_map_id = 0
			"coneria_castle_1f": gs.current_map_id = 8
			"temple_of_fiends": gs.current_map_id = 12
			"coneria_castle_2f": gs.current_map_id = 24
			"overworld": gs.current_map_id = -1
	_load_map_json()
	if gs:
		gs.party_created = true
		if gs.spawn_tile != Vector2i(-1, -1):
			_hero_tile = gs.spawn_tile
			gs.spawn_tile = Vector2i(-1, -1)
		else:
			_hero_tile = default_spawn_tile
		_hero_facing = _str_to_facing(gs.spawn_facing if gs.spawn_facing != "" else default_spawn_facing)
		_debug_active = gs.tile_debug_enabled
	else:
		_hero_tile = default_spawn_tile
		_hero_facing = _str_to_facing(default_spawn_facing)

	_build_world()
	_build_ui()
	_update_camera_and_sprites()
	_start_music()

func _load_map_json() -> void:
	if FileAccess.file_exists(map_json_path):
		var f := FileAccess.open(map_json_path, FileAccess.READ)
		if f:
			var parsed = JSON.parse_string(f.get_as_text())
			if parsed is Dictionary:
				_map_data = parsed
				_grid = parsed.get("grid", [])
				_npcs = parsed.get("npcs", [])
				_chests = parsed.get("chests", [])
				_teleports = parsed.get("teleports", [])
				_doors_shops = parsed.get("doorsShopsAndTriggers", []) if parsed.get("doorsShopsAndTriggers") is Array else []
				var raw_tdefs = parsed.get("tileDefinitions", {})
				if raw_tdefs is Dictionary:
					for k in raw_tdefs.keys():
						var td = raw_tdefs[k]
						if td is Dictionary:
							_tile_defs[int(td.get("tileId", int(str(k))))] = td
				elif raw_tdefs is Array:
					for td in raw_tdefs:
						if td is Dictionary:
							_tile_defs[int(td.get("tileId", -1))] = td

func _build_world() -> void:
	_world_root = Node2D.new()
	_world_root.name = "WorldRoot"
	add_child(_world_root)

	_bg_sprite = Sprite2D.new()
	_bg_sprite.centered = false
	_bg_sprite.scale = Vector2(2.0, 2.0)
	_bg_sprite.texture = _load_png_tex(map_image_path)
	_world_root.add_child(_bg_sprite)

	var gs := get_node_or_null("/root/GameState")

	var obj_to_gfx := {}
	if FileAccess.file_exists("res://assets/sprites/npcs/obj_to_gfx.json"):
		var f := FileAccess.open("res://assets/sprites/npcs/obj_to_gfx.json", FileAccess.READ)
		if f:
			var p = JSON.parse_string(f.get_as_text())
			if p is Dictionary:
				obj_to_gfx = p

	for npc in _npcs:
		if npc is Dictionary:
			var oid := int(npc.get("objectId", 0))
			if oid == 0:
				continue
			if oid == 2 and gs and gs.garland_defeated:
				continue
			if oid == 3 and gs and gs.garland_defeated:
				continue
			if oid == 12 and gs and gs.vampire_defeated:
				continue
			if oid == 20 and gs and gs.titan_fed:
				continue
			if oid == 22 and gs and gs.rod_obtained:
				continue
			if oid == 23 and gs and gs.lute_obtained:
				continue
			if oid == 27 and gs and gs.lich_defeated:
				continue
			if oid == 28 and gs and gs.kary_defeated:
				continue
			if oid == 29 and gs and gs.kraken_defeated:
				continue
			if oid == 30 and gs and gs.tiamat_defeated:
				continue
			var nx := int(npc.get("x", 0))
			var ny := int(npc.get("y", 0))
			var gfx_id := int(obj_to_gfx.get(str(oid), oid % 30)) % 30
			var spr_path := "res://assets/sprites/npcs/gfx_%02d.png" % gfx_id
			var nspr := Sprite2D.new()
			nspr.centered = false
			nspr.scale = Vector2(2.0, 2.0)
			var ntex := _load_png_tex(spr_path)
			if ntex != null:
				nspr.texture = ntex
				nspr.region_enabled = true
				nspr.region_rect = Rect2(0, 0, 16, 16)
			nspr.position = Vector2(nx * TILE_SIZE, ny * TILE_SIZE)
			_world_root.add_child(nspr)
			_npc_sprites["%d,%d" % [nx, ny]] = {"sprite": nspr, "data": npc, "gfx_id": gfx_id}

	# Opened chest overlay markers so opened chests show a subtle gold check
	for ch in _chests:
		if ch is Dictionary:
			var cx := int(ch.get("x", 0))
			var cy := int(ch.get("y", 0))
			var cr := ColorRect.new()
			cr.position = Vector2(cx * TILE_SIZE, cy * TILE_SIZE)
			cr.size = Vector2(TILE_SIZE, TILE_SIZE)
			var is_open: bool = gs != null and (bool(gs.opened_chests.has("%s:%d,%d" % [map_key_id, cx, cy])) or bool(gs.opened_chests.has("%d,%d" % [cx, cy])))
			cr.color = Color(0.2, 0.85, 0.25, 0.35) if is_open else Color(0, 0, 0, 0)
			_world_root.add_child(cr)
			_chest_markers["%d,%d" % [cx, cy]] = cr

	_hero_sprite = Sprite2D.new()
	_hero_sprite.centered = false
	_hero_sprite.scale = Vector2(2.0, 2.0)
	_hero_sprite.z_index = 5
	_refresh_hero_sprite_texture()
	_world_root.add_child(_hero_sprite)

	# Parked overworld vehicles (Ship & Airship)
	if map_key_id == "overworld":
		_ship_sprite = Sprite2D.new()
		_ship_sprite.centered = false
		_ship_sprite.scale = Vector2(2.0, 2.0)
		_ship_sprite.z_index = 4
		_ship_sprite.texture = _load_png_tex("res://assets/sprites/vehicles/ship.png")
		_world_root.add_child(_ship_sprite)

		_airship_sprite = Sprite2D.new()
		_airship_sprite.centered = false
		_airship_sprite.scale = Vector2(2.0, 2.0)
		_airship_sprite.z_index = 6
		_airship_sprite.texture = _load_png_tex("res://assets/sprites/vehicles/airship.png")
		_world_root.add_child(_airship_sprite)
		_refresh_vehicle_sprites()

func _refresh_vehicle_sprites() -> void:
	var gs := get_node_or_null("/root/GameState")
	if not gs:
		return
	if _ship_sprite != null:
		_ship_sprite.visible = gs.ship_obtained and not gs.in_ship
		_ship_sprite.position = Vector2(gs.ship_pos.x * TILE_SIZE, gs.ship_pos.y * TILE_SIZE)
	if _airship_sprite != null:
		_airship_sprite.visible = gs.airship_obtained and not gs.in_airship
		_airship_sprite.position = Vector2(gs.airship_pos.x * TILE_SIZE, gs.airship_pos.y * TILE_SIZE)

func _is_river_tile(tx: int, ty: int) -> bool:
	if map_key_id != "overworld" or ty < 0 or ty >= _grid.size():
		return false
	var tid := int(_grid[ty][tx]) & 0x7F
	return bool(_tile_defs.get(tid, {}).get("canoe", false))

func _refresh_hero_sprite_texture() -> void:
	var gs := get_node_or_null("/root/GameState")
	if map_key_id == "overworld" and gs:
		if gs.in_airship:
			var atex := _load_png_tex("res://assets/sprites/vehicles/airship.png")
			if atex != null:
				_hero_sprite.texture = atex
				_hero_sprite.region_enabled = false
				_hero_sprite.flip_h = (_hero_facing == Vector2i(1, 0))
				_hero_sprite.offset = Vector2(0, -3)
				return
		elif gs.in_ship:
			var stex := _load_png_tex("res://assets/sprites/vehicles/ship.png")
			if stex != null:
				_hero_sprite.texture = stex
				_hero_sprite.region_enabled = false
				_hero_sprite.flip_h = (_hero_facing == Vector2i(1, 0))
				_hero_sprite.offset = Vector2.ZERO
				return
		elif gs.canoe_obtained and _is_river_tile(_hero_tile.x, _hero_tile.y):
			var ctex := _load_png_tex("res://assets/sprites/vehicles/canoe.png")
			if ctex != null:
				_hero_sprite.texture = ctex
				_hero_sprite.region_enabled = false
				_hero_sprite.flip_h = (_hero_facing == Vector2i(1, 0))
				_hero_sprite.offset = Vector2.ZERO
				return
	var slug := "fighter"
	if gs and not gs.party.is_empty():
		slug = str(gs.party[0].get("sprite_slug", "fighter"))
	var p := "res://assets/sprites/classes/%s_walk.png" % slug
	var htex := _load_png_tex(p)
	if htex != null:
		_hero_sprite.texture = htex
		_hero_sprite.region_enabled = true
		var stride := _is_walking() and int(_walk_phase * 2.0) % 2 == 1
		var frame_idx := 0
		if _hero_facing == Vector2i(0, -1):
			frame_idx = 1
		elif _hero_facing.x != 0:
			frame_idx = 3 if (stride and htex.get_width() >= 64) else 2
		_hero_sprite.region_rect = Rect2(frame_idx * 16, 0, 16, 16)
		if _hero_facing.x == 0:
			_hero_sprite.flip_h = stride
			_hero_sprite.offset = Vector2.ZERO
		else:
			_hero_sprite.flip_h = (_hero_facing == Vector2i(1, 0))
			_hero_sprite.offset = Vector2.ZERO if htex.get_width() >= 64 else Vector2(0, -1 if stride else 0)

func _build_ui() -> void:
	_ui_layer = CanvasLayer.new()
	_ui_layer.layer = 10
	add_child(_ui_layer)

	_hud_panel = NESWindow.make_panel(Vector2(8, 8), Vector2(VW - 16, 36), Color(0.0, 0.08, 0.42, 0.92))
	_ui_layer.add_child(_hud_panel)
	_hud_label = NESWindow.make_label("", Vector2(10, 7), Vector2(VW - 36, 22), 12, NESWindow.NES_WHITE)
	_hud_panel.add_child(_hud_label)

	_dialog_panel = NESWindow.make_panel(Vector2(16, VH - 148), Vector2(VW - 32, 134), NESWindow.NES_BLUE)
	_dialog_panel.visible = false
	_ui_layer.add_child(_dialog_panel)

	_speaker_label = NESWindow.make_label("", Vector2(14, 8), Vector2(VW - 60, 20), 14, NESWindow.NES_GOLD)
	_dialog_panel.add_child(_speaker_label)

	_dialog_label = NESWindow.make_label("", Vector2(14, 32), Vector2(VW - 60, 82), 14, NESWindow.NES_WHITE)
	_dialog_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_dialog_panel.add_child(_dialog_label)

	_prompt_label = NESWindow.make_label("▼ PRESS ENTER", Vector2(VW - 150, 106), Vector2(110, 20), 11, NESWindow.NES_GOLD)
	_dialog_panel.add_child(_prompt_label)

	_menu_panel = NESWindow.make_panel(Vector2(VW - 164, 52), Vector2(152, 188), NESWindow.NES_BLUE)
	_menu_panel.visible = false
	_ui_layer.add_child(_menu_panel)
	for i in range(MENU_ITEMS.size()):
		var ml := NESWindow.make_label(MENU_ITEMS[i], Vector2(16, 12 + i * 28), Vector2(124, 24), 14, NESWindow.NES_WHITE)
		_menu_panel.add_child(ml)
		_menu_item_labels.append(ml)

	_status_panel = NESWindow.make_panel(Vector2(28, 56), Vector2(VW - 56, 340), NESWindow.NES_DARK)
	_status_panel.visible = false
	_ui_layer.add_child(_status_panel)
	_status_label = NESWindow.make_label("", Vector2(16, 14), Vector2(VW - 88, 312), 13, NESWindow.NES_WHITE)
	_status_panel.add_child(_status_label)

	# Authentic NES Shop Interior Overlay (matches FFI_NES_Weapon_Shop.webp & FF1_NES_Shop.webp)
	_shop_panel = ColorRect.new()
	_shop_panel.position = Vector2.ZERO
	_shop_panel.size = Vector2(VW, VH)
	_shop_panel.color = Color(0.0, 0.0, 0.0, 1.0)
	_shop_panel.visible = false
	_ui_layer.add_child(_shop_panel)

	_shop_header_panel = NESWindow.make_panel(Vector2(194, 22), Vector2(124, 56), Color(0.55, 0.0, 0.55, 1.0))
	_shop_panel.add_child(_shop_header_panel)
	_shop_type_label = NESWindow.make_label("WEAPON", Vector2(0, 15), Vector2(124, 28), 18, NESWindow.NES_WHITE, HORIZONTAL_ALIGNMENT_CENTER)
	_shop_header_panel.add_child(_shop_type_label)

	_shop_msg_panel = NESWindow.make_panel(Vector2(18, 54), Vector2(148, 200), Color(0.11, 0.09, 0.56, 1.0))
	_shop_panel.add_child(_shop_msg_panel)
	_shop_welcome_label = NESWindow.make_label("Welcome", Vector2(12, 12), Vector2(124, 24), 16, NESWindow.NES_WHITE)
	_shop_msg_panel.add_child(_shop_welcome_label)
	_shop_items_label = NESWindow.make_label("", Vector2(12, 42), Vector2(124, 148), 12, NESWindow.NES_WHITE)
	_shop_items_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_shop_msg_panel.add_child(_shop_items_label)

	_shop_counter_tex = TextureRect.new()
	_shop_counter_tex.position = Vector2(172, 92)
	_shop_counter_tex.size = Vector2(168, 152)
	_shop_counter_tex.stretch_mode = TextureRect.STRETCH_SCALE
	_shop_panel.add_child(_shop_counter_tex)

	_shop_cmd_panel = NESWindow.make_panel(Vector2(96, 278), Vector2(142, 152), Color(0.11, 0.09, 0.56, 1.0))
	_shop_panel.add_child(_shop_cmd_panel)
	for i in range(SHOP_OPTIONS.size()):
		var sl := NESWindow.make_label(SHOP_OPTIONS[i], Vector2(22, 22 + i * 36), Vector2(104, 28), 18, NESWindow.NES_WHITE)
		_shop_cmd_panel.add_child(sl)
		_shop_cmd_labels.append(sl)

	_shop_hand_cursor = TextureRect.new()
	_shop_hand_cursor.texture = _load_png_tex("res://assets/sprites/shops/hand_cursor.png")
	_shop_hand_cursor.position = Vector2(76, 298)
	_shop_hand_cursor.size = Vector2(36, 32)
	_shop_hand_cursor.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_shop_panel.add_child(_shop_hand_cursor)

	_shop_gold_panel = NESWindow.make_panel(Vector2(290, 374), Vector2(156, 56), Color(0.0, 0.34, 0.0, 1.0))
	_shop_panel.add_child(_shop_gold_panel)
	_shop_gold_label = NESWindow.make_label("400 G", Vector2(12, 15), Vector2(130, 28), 18, NESWindow.NES_WHITE, HORIZONTAL_ALIGNMENT_RIGHT)
	_shop_gold_panel.add_child(_shop_gold_label)

	# Classic NES FF1 full-screen pure-black battle screen (512x480 = 2x NES 256x240)
	_battle_panel = Panel.new()
	_battle_panel.position = Vector2(0, 0)
	_battle_panel.size = Vector2(VW, VH)
	var btl_bg_sb := StyleBoxFlat.new()
	btl_bg_sb.bg_color = Color(0.0, 0.0, 0.0, 1.0)
	_battle_panel.add_theme_stylebox_override("panel", btl_bg_sb)
	_battle_panel.visible = false
	_battle_panel.z_index = 10
	_ui_layer.add_child(_battle_panel)

	var is_dungeon_arena := map_key_id.to_lower().find("temple") >= 0 or map_key_id.to_lower().find("cave") >= 0 or map_key_id.to_lower().find("dungeon") >= 0

	# Top-left: Enemy Arena with NES sky/clouds horizon strip + 3x3 battle floor
	_btl_backdrop = NESWindow.make_battle_box(Vector2(14, 10), Vector2(256, 286))
	_btl_backdrop.clip_contents = true
	_battle_panel.add_child(_btl_backdrop)
	_btl_backdrop.add_child(NESWindow.make_horizon_strip(Vector2(6, 6), Vector2(244, 56), is_dungeon_arena))

	_btl_flash = ColorRect.new()
	_btl_flash.position = Vector2.ZERO
	_btl_flash.size = Vector2(256, 286)
	_btl_flash.color = Color(1, 1, 1, 0)
	_btl_flash.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_btl_flash.z_index = 3
	_btl_backdrop.add_child(_btl_flash)

	_btl_target_marker = NESWindow.make_label("▶", Vector2(0, 0), Vector2(16, 24), 18, NESWindow.NES_GOLD)
	_btl_target_marker.visible = false
	_btl_target_marker.z_index = 5
	_btl_backdrop.add_child(_btl_target_marker)

	# Top-middle: Party Arena with matching horizon strip + 4 Light Warriors stacked vertically
	_btl_party_arena = NESWindow.make_battle_box(Vector2(276, 10), Vector2(114, 286))
	_btl_party_arena.clip_contents = true
	_battle_panel.add_child(_btl_party_arena)
	_btl_party_arena.add_child(NESWindow.make_horizon_strip(Vector2(6, 6), Vector2(102, 56), is_dungeon_arena))

	_btl_ally_marker = NESWindow.make_label("▶", Vector2(0, 0), Vector2(16, 24), 18, NESWindow.NES_GOLD)
	_btl_ally_marker.visible = false
	_btl_ally_marker.z_index = 5
	_btl_party_arena.add_child(_btl_ally_marker)

	# Far-right: 4 separate stacked rounded NES Hero Status boxes (Name + HP + Value)
	_btl_hero_boxes.clear()
	for hi in range(4):
		var hbox := NESWindow.make_battle_box(Vector2(398, 30 + hi * 108), Vector2(102, 102))
		_battle_panel.add_child(hbox)
		var nm_lbl := NESWindow.make_label("", Vector2(10, 12), Vector2(82, 24), 16, NESWindow.NES_WHITE)
		var hp_lbl := NESWindow.make_label("HP", Vector2(10, 44), Vector2(40, 22), 15, NESWindow.NES_WHITE)
		var val_lbl := NESWindow.make_label("", Vector2(10, 68), Vector2(82, 24), 17, NESWindow.NES_WHITE, HORIZONTAL_ALIGNMENT_RIGHT)
		hbox.add_child(nm_lbl)
		hbox.add_child(hp_lbl)
		hbox.add_child(val_lbl)
		_btl_hero_boxes.append({"box": hbox, "name": nm_lbl, "hp": hp_lbl, "val": val_lbl})

	# Hidden compatibility label for party text queries
	_battle_party_label = NESWindow.make_label("", Vector2(-999, -999), Vector2(148, 240), 12, NESWindow.NES_WHITE)
	_battle_party_label.visible = false
	_battle_panel.add_child(_battle_party_label)

	# Bottom-left (Menu Mode): Enemy Roster box + 2-column Command box
	_btl_enemy_list_box = NESWindow.make_battle_box(Vector2(14, 304), Vector2(164, 162))
	_battle_panel.add_child(_btl_enemy_list_box)
	_battle_enemy_label = NESWindow.make_label("", Vector2(12, 12), Vector2(140, 138), 15, NESWindow.NES_WHITE)
	_battle_enemy_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_btl_enemy_list_box.add_child(_battle_enemy_label)

	_btl_cmd_panel = NESWindow.make_battle_box(Vector2(184, 304), Vector2(206, 162))
	_btl_cmd_panel.visible = false
	_battle_panel.add_child(_btl_cmd_panel)
	for ci in range(4):
		var cl := NESWindow.make_label("", Vector2(14 + (ci % 2) * 94, 22 + int(ci / 2) * 48), Vector2(90, 28), 16, NESWindow.NES_WHITE)
		_btl_cmd_panel.add_child(cl)
		_btl_cmd_labels.append(cl)

	# Bottom-left (Combat Action Mode): Classic NES FF1 triple boxes (ACTOR / TARGET / DMG)
	_btl_actor_box = NESWindow.make_battle_box(Vector2(14, 304), Vector2(164, 68))
	_btl_actor_box.visible = false
	_battle_panel.add_child(_btl_actor_box)
	_btl_actor_label = NESWindow.make_label("", Vector2(12, 22), Vector2(140, 28), 17, NESWindow.NES_WHITE)
	_btl_actor_box.add_child(_btl_actor_label)

	_btl_target_box = NESWindow.make_battle_box(Vector2(14, 378), Vector2(164, 88))
	_btl_target_box.visible = false
	_battle_panel.add_child(_btl_target_box)
	_btl_target_label = NESWindow.make_label("", Vector2(12, 30), Vector2(140, 28), 17, NESWindow.NES_WHITE)
	_btl_target_box.add_child(_btl_target_label)

	_btl_dmg_box = NESWindow.make_battle_box(Vector2(184, 378), Vector2(206, 88))
	_btl_dmg_box.visible = false
	_battle_panel.add_child(_btl_dmg_box)
	_btl_dmg_label = NESWindow.make_label("", Vector2(14, 24), Vector2(178, 44), 17, NESWindow.NES_WHITE)
	_btl_dmg_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_btl_dmg_box.add_child(_btl_dmg_label)

	# Bottom-left (Full Message / Spell / Item / Victory Mode): Full-width NES black box
	_btl_msg_box = NESWindow.make_battle_box(Vector2(14, 304), Vector2(376, 162))
	_btl_msg_box.visible = false
	_battle_panel.add_child(_btl_msg_box)
	_battle_msg_label = NESWindow.make_label("", Vector2(14, 14), Vector2(348, 134), 15, NESWindow.NES_WHITE)
	_battle_msg_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_btl_msg_box.add_child(_battle_msg_label)

	_debug_overlay = CanvasLayer.new()
	_debug_overlay.layer = 20
	_debug_overlay.visible = _debug_active
	add_child(_debug_overlay)
	_debug_label = NESWindow.make_label("", Vector2(12, VH - 28), Vector2(VW - 24, 22), 12, Color(0.2, 1.0, 0.4))
	_debug_overlay.add_child(_debug_label)

func _start_music() -> void:
	if music_path != "" and ResourceLoader.exists(music_path):
		_music = AudioStreamPlayer.new()
		_music.stream = load(music_path)
		_music.volume_db = -6.0
		add_child(_music)
		_music.play()

func _update_camera_and_sprites(snap: bool = true) -> void:
	_refresh_hero_sprite_texture()
	if snap or _view_tile.distance_to(Vector2(_hero_tile)) > 4.0:
		_view_tile = Vector2(_hero_tile)
	_apply_view_position()

	var gs := get_node_or_null("/root/GameState")
	var leader_str := "ZEST Lv1"
	var gold_val := 400
	if gs:
		gold_val = gs.gold
		if not gs.party.is_empty():
			var l: Dictionary = gs.party[0]
			leader_str = "%s (%s) HP:%d/%d" % [l.get("name", "ZEST"), l.get("class", "Fighter"), int(l.get("hp", 35)), int(l.get("hp_max", 35))]
	_hud_label.text = "%s   |   %s   |   %d G" % [str(_map_data.get("name", map_key_id)).to_upper(), leader_str, gold_val]
	_update_debug_overlay()

func _apply_view_position() -> void:
	_hero_sprite.position = _view_tile * TILE_SIZE
	_world_root.position = Vector2(VW * 0.5 - (_view_tile.x + 0.5) * TILE_SIZE, VH * 0.5 - (_view_tile.y + 0.5) * TILE_SIZE).round()

func _is_walking() -> bool:
	return _view_tile != Vector2(_hero_tile)

func _free_roam() -> bool:
	return not (_battle_active or _shop_active or _field_mode != "" or _dialog_active or _status_open or _menu_open)

func _held_direction() -> Vector2i:
	var gp := get_node_or_null("/root/GamepadSupport")
	if gp and gp.has_method("current_direction"):
		var gp_dir: Vector2i = gp.current_direction()
		if gp_dir != Vector2i.ZERO:
			return gp_dir
	if Input.is_action_pressed("move_up") or Input.is_action_pressed("ui_up"):
		return Vector2i(0, -1)
	if Input.is_action_pressed("move_down") or Input.is_action_pressed("ui_down"):
		return Vector2i(0, 1)
	if Input.is_action_pressed("move_left") or Input.is_action_pressed("ui_left"):
		return Vector2i(-1, 0)
	if Input.is_action_pressed("move_right") or Input.is_action_pressed("ui_right"):
		return Vector2i(1, 0)
	return Vector2i.ZERO

func _process(delta: float) -> void:
	if _hero_sprite == null:
		return
	_npc_anim_time += delta
	var anim_frame := int(_npc_anim_time * 3.5) % 2
	for entry in _npc_sprites.values():
		var gid := int(entry.get("gfx_id", -1))
		if gid in ANIMATED_NPC_GFX:
			var nspr = entry.get("sprite")
			if nspr is Sprite2D and nspr.texture != null and nspr.texture.get_width() >= 32:
				nspr.region_rect = Rect2(anim_frame * 16, 0, 16, 16)
	var target := Vector2(_hero_tile)
	if _view_tile != target:
		var lag := maxf(1.0, _view_tile.distance_to(target))
		_view_tile = _view_tile.move_toward(target, WALK_TILES_PER_SEC * lag * delta)
		_walk_phase += WALK_TILES_PER_SEC * delta
		_apply_view_position()
		_refresh_hero_sprite_texture()
	if _view_tile == target and _free_roam():
		var dir := _held_direction()
		if dir != Vector2i.ZERO:
			_step_direction(dir)

func _update_debug_overlay() -> void:
	if _debug_overlay:
		_debug_overlay.visible = _debug_active
	if _debug_label:
		_debug_label.text = "[TILE DEBUG] Scene=%s Pos=(%d,%d) Facing=%s" % [name, _hero_tile.x, _hero_tile.y, _facing_to_str(_hero_facing)]

func _str_to_facing(s: String) -> Vector2i:
	match s.to_lower():
		"up": return Vector2i(0, -1)
		"down": return Vector2i(0, 1)
		"left": return Vector2i(-1, 0)
		"right": return Vector2i(1, 0)
	return Vector2i(0, -1)

func _facing_to_str(v: Vector2i) -> String:
	if v == Vector2i(0, -1): return "up"
	if v == Vector2i(0, 1): return "down"
	if v == Vector2i(-1, 0): return "left"
	if v == Vector2i(1, 0): return "right"
	return "down"

func _wraps_edges() -> bool:
	var gs := get_node_or_null("/root/GameState")
	if gs and gs.current_map_id in [42, 43, 44, 45, 46, 47, 48, 49, 50, 51]:
		return true
	return false

func _wrap_tile(p: Vector2i) -> Vector2i:
	if _wraps_edges() and not _grid.is_empty():
		var h := _grid.size()
		var w := (_grid[0] as Array).size()
		return Vector2i((p.x % w + w) % w, (p.y % h + h) % h)
	return p

func _is_walkable(tx: int, ty: int) -> bool:
	if _wraps_edges() and not _grid.is_empty():
		var h := _grid.size()
		var w := (_grid[0] as Array).size()
		tx = (tx % w + w) % w
		ty = (ty % h + h) % h
	if ty < 0 or ty >= _grid.size():
		return false
	if tx < 0 or tx >= (_grid[ty] as Array).size():
		return false
	var gs := get_node_or_null("/root/GameState")
	if map_key_id == "overworld" and gs:
		if gs.in_airship:
			return true
		# North Bridge built by King of Coneria
		if (tx == 152 or tx == 153) and ty == 152 and gs.bridge_built:
			return true
		# Canal blasted open by Nerrick with TNT
		if gs.canal_opened and gs.in_ship and tx >= 98 and tx <= 107 and ty >= 162 and ty <= 168:
			return true
		# Stepping onto parked Ship or Airship boards it
		if gs.ship_obtained and not gs.in_ship and Vector2i(tx, ty) == gs.ship_pos:
			return true
		if gs.airship_obtained and not gs.in_airship and Vector2i(tx, ty) == gs.airship_pos:
			return true
	var npc_key := "%d,%d" % [tx, ty]
	if _npc_sprites.has(npc_key):
		return false
	var tid := int(_grid[ty][tx]) & 0x7F
	if _tile_defs.has(tid):
		var td: Dictionary = _tile_defs[tid]
		if map_key_id == "overworld" and gs:
			if gs.in_ship:
				return bool(td.get("ship", false)) or bool(td.get("dock", false))
			if gs.canoe_obtained and bool(td.get("canoe", false)):
				return true
		var sp := str(td.get("specialType", td.get("special", "")))
		if sp in ["open_door_or_shop", "close_door", "treasure_chest"]:
			return true
		if sp == "locked_door_mystic_key":
			return _has_item("Mystic Key") or (gs != null and gs.mystic_key_obtained)
		return bool(td.get("walkable", true))
	return true

func _teleport_at(pos: Vector2i) -> Variant:
	for tp in _teleports:
		if tp is Dictionary and int(tp.get("x", -1)) == pos.x and int(tp.get("y", -1)) == pos.y:
			return tp
	return null

func find_path_to(goal: Vector2i) -> Array[Vector2i]:
	var result: Array[Vector2i] = []
	if _hero_tile == goal:
		return result
	var h := _grid.size()
	if h == 0:
		return result
	var w := (_grid[0] as Array).size()
	var queue: Array = [_hero_tile]
	var came_from: Dictionary = {_hero_tile: Vector2i(-999, -999)}
	var dirs := [Vector2i(0, -1), Vector2i(0, 1), Vector2i(-1, 0), Vector2i(1, 0)]
	var found := false
	while not queue.is_empty():
		var cur: Vector2i = queue.pop_front()
		if cur == goal:
			found = true
			break
		for d in dirs:
			var nxt: Vector2i = cur + d
			if nxt.x < 0 or nxt.x >= w or nxt.y < 0 or nxt.y >= h:
				continue
			if came_from.has(nxt):
				continue
			if nxt != goal and (_shop_at(nxt) != null or _teleport_at(nxt) != null):
				continue
			if nxt == goal or _is_walkable(nxt.x, nxt.y):
				came_from[nxt] = cur
				queue.append(nxt)
	if not found:
		return result
	var step := goal
	while step != _hero_tile:
		result.push_front(step)
		step = came_from[step]
	return result

func _unhandled_input(event: InputEvent) -> void:
	if _battle_active:
		_handle_battle_input(event)
		return
	if _shop_active:
		_handle_shop_input(event)
		return
	if _field_mode != "":
		_handle_field_input(event)
		return
	if _dialog_active:
		if event.is_action_pressed("ui_accept") or event.is_action_pressed("ui_cancel"):
			_advance_dialog()
		return
	if _status_open:
		if event.is_action_pressed("ui_accept") or event.is_action_pressed("ui_cancel"):
			_status_open = false
			_status_panel.visible = false
		return
	if _menu_open:
		if event.is_action_pressed("move_up") or event.is_action_pressed("ui_up"):
			_menu_index = (_menu_index - 1 + _menu_count()) % _menu_count()
			_update_menu_cursor()
		elif event.is_action_pressed("move_down") or event.is_action_pressed("ui_down"):
			_menu_index = (_menu_index + 1) % _menu_count()
			_update_menu_cursor()
		elif event.is_action_pressed("ui_accept"):
			_execute_command()
		elif event.is_action_pressed("ui_cancel") or event.is_action_pressed("cmd_menu"):
			_menu_open = false
			_menu_panel.visible = false
		return

	if event.is_action_pressed("cmd_menu"):
		_open_menu()
		return
	if event.is_action_pressed("ui_accept"):
		_interact_in_front()
		return

	var move_dir := Vector2i.ZERO
	if event.is_action_pressed("move_up") or event.is_action_pressed("ui_up"):
		move_dir = Vector2i(0, -1)
	elif event.is_action_pressed("move_down") or event.is_action_pressed("ui_down"):
		move_dir = Vector2i(0, 1)
	elif event.is_action_pressed("move_left") or event.is_action_pressed("ui_left"):
		move_dir = Vector2i(-1, 0)
	elif event.is_action_pressed("move_right") or event.is_action_pressed("ui_right"):
		move_dir = Vector2i(1, 0)

	if move_dir == Vector2i.ZERO or event.is_echo():
		return
	# Held pads walk from _process; their synthetic repeats would double-step mid-glide.
	if _is_walking() and (event is InputEventJoypadButton or event is InputEventJoypadMotion or event is InputEventAction):
		return
	_step_direction(move_dir)

func _step_direction(dir: Vector2i) -> void:
	_hero_facing = dir
	var prev_tile := _hero_tile
	var next_tile := _wrap_tile(_hero_tile + dir)
	var can_step := _is_walkable(next_tile.x, next_tile.y)
	var gs_step := get_node_or_null("/root/GameState")
	if not can_step and map_key_id == "overworld" and gs_step and gs_step.in_ship:
		if next_tile.y >= 0 and next_tile.y < _grid.size() and next_tile.x >= 0 and next_tile.x < (_grid[next_tile.y] as Array).size():
			var cur_tid := int(_grid[prev_tile.y][prev_tile.x]) & 0x7F
			var ntid2 := int(_grid[next_tile.y][next_tile.x]) & 0x7F
			if bool(_tile_defs.get(cur_tid, {}).get("dock", false)) and bool(_tile_defs.get(ntid2, {}).get("walkable", false)):
				can_step = true
	if can_step:
		var gs := get_node_or_null("/root/GameState")
		if map_key_id == "overworld" and gs:
			# Boarding parked Ship or Airship
			if gs.airship_obtained and not gs.in_airship and next_tile == gs.airship_pos:
				gs.in_airship = true
				gs.in_ship = false
			elif gs.ship_obtained and not gs.in_ship and not gs.in_airship and next_tile == gs.ship_pos:
				gs.in_ship = true
			elif gs.in_ship:
				# Stay in ship on ocean, canal, and dock tiles; disembark only when stepping onto land
				var ntid := int(_grid[next_tile.y][next_tile.x]) & 0x7F
				var ntd: Dictionary = _tile_defs.get(ntid, {})
				var is_water_or_dock: bool = bool(ntd.get("ship", false)) or bool(ntd.get("dock", false)) or (gs.canal_opened and next_tile.x >= 98 and next_tile.x <= 107 and next_tile.y >= 162 and next_tile.y <= 168)
				if not is_water_or_dock:
					gs.in_ship = false
					gs.ship_pos = prev_tile
				else:
					gs.ship_pos = next_tile
			elif gs.in_airship:
				gs.airship_pos = next_tile
			_refresh_vehicle_sprites()
		_hero_tile = next_tile
		_update_camera_and_sprites(false)
		_check_tile_triggers(_hero_tile)
	else:
		_update_camera_and_sprites(false)

func _shop_at(pos: Vector2i) -> Variant:
	for tr in _doors_shops:
		if tr is Dictionary and int(tr.get("x", -1)) == pos.x and int(tr.get("y", -1)) == pos.y:
			if tr.get("shopId") != null and int(tr.get("shopId", 0)) > 0:
				return tr
	return null

func _step_out_of_shop() -> void:
	if _shop_at(_hero_tile) != null and _is_walkable(_hero_tile.x, _hero_tile.y + 1):
		_hero_tile = Vector2i(_hero_tile.x, _hero_tile.y + 1)
		_hero_facing = Vector2i(0, 1)
	_update_camera_and_sprites()

func _load_png_tex(res_path: String) -> Texture2D:
	var abs_p := ProjectSettings.globalize_path(res_path)
	if FileAccess.file_exists(abs_p):
		var img := Image.load_from_file(abs_p)
		if img != null:
			return ImageTexture.create_from_image(img)
	if ResourceLoader.exists(res_path):
		return load(res_path)
	return null

# ── Coneria shops: Buy → item list → who → purchase; Sell; Inn; Clinic ─────────
const SHOP_STOCK := {
	"WEAPON": ["Nunchaku", "Sm.Knife", "Staff", "Rapier", "Hammer"],
	"ARMOR": ["Cloth", "Wooden Armor", "Chain Mail", "Wooden Shield", "Cap"],
	"WHITE": ["CURE", "HARM", "FOG", "RUSE"],
	"BLACK": ["FIRE", "SLEP", "LOCK", "LIT"],
	"ITEM": ["HEAL Potion", "PURE Potion", "TENT"]
}
const SHOP_RECOMMENDED := {"WEAPON": "Rapier", "ARMOR": "Chain Mail", "WHITE": "CURE", "BLACK": "FIRE", "ITEM": "HEAL Potion"}
const ITEM_PRICES := {"HEAL Potion": 60, "PURE Potion": 75, "TENT": 75, "CABIN": 250}
const ITEM_DESCS := {"HEAL Potion": "Restores 30 HP.", "PURE Potion": "Cures poison.", "TENT": "Restores 30 HP to all. Use on the world map.", "CABIN": "Restores 60 HP to all. Use on the world map."}
const INN_PRICE := 30
const CLINIC_PRICE_PER_LEVEL := 20
var _shop_mode: String = "MAIN"
var _shop_list: Array = []
var _shop_list_cursor: int = 0
var _shop_pick: String = ""
var _shop_title: String = ""
var _shop_catalog: String = ""

func _shop_price(item: String) -> int:
	var gs := get_node_or_null("/root/GameState")
	if gs.WEAPONS.has(item):
		return int(gs.WEAPONS[item]["price"])
	if gs.ARMORS.has(item):
		return int(gs.ARMORS[item]["price"])
	if ITEM_PRICES.has(item):
		return int(ITEM_PRICES[item])
	var sp: Dictionary = gs.get_spell(item)
	return int(sp.get("price", 100))

func _shop_catalog_text() -> String:
	var lines: Array[String] = []
	for it in SHOP_STOCK.get(_shop_type_str, []):
		lines.append("%-10s%4dG" % [str(it).substr(0, 10), _shop_price(str(it))])
	return "\n".join(lines)

func _trigger_shop(shop_id: int) -> void:
	var gs := get_node_or_null("/root/GameState")
	if not gs:
		return
	_shop_active = true
	_shop_id = shop_id
	_shop_cursor = 0
	_shop_mode = "MAIN"
	_shop_bought_this_visit = false
	_dialog_active = true
	_dialog_panel.visible = false
	_hud_panel.visible = false
	_shop_panel.visible = true
	var use_weapon_counter := false
	var town_title := str(_map_data.get("name", "Coneria"))
	if shop_id >= 1 and shop_id <= 10:
		_shop_type_str = "WEAPON"
		_shop_title = "%s Weapon Shop" % town_title
		use_weapon_counter = true
	elif shop_id >= 11 and shop_id <= 20:
		_shop_type_str = "ARMOR"
		_shop_title = "%s Armor Shop" % town_title
		use_weapon_counter = true
	elif shop_id >= 21 and shop_id <= 30:
		_shop_type_str = "WHITE"
		_shop_title = "%s White Magic Shop" % town_title
	elif shop_id >= 31 and shop_id <= 40:
		_shop_type_str = "BLACK"
		_shop_title = "%s Black Magic Shop" % town_title
	elif shop_id >= 51 and shop_id <= 60:
		_shop_type_str = "INN"
		_shop_title = "%s Inn" % town_title
	elif shop_id >= 61 and shop_id <= 70:
		_shop_type_str = "ITEM"
		_shop_title = "%s Item Shop" % town_title
	else:
		_shop_type_str = "CLINIC"
		_shop_title = "%s Clinic" % town_title
	match _shop_type_str:
		"INN":
			_shop_catalog = "Stay: %dG\nRestores HP\nand MP, and\nrecords your\njourney." % INN_PRICE
		"CLINIC":
			_shop_catalog = "Revive a\nfallen\nwarrior:\n%dG x level" % CLINIC_PRICE_PER_LEVEL
		_:
			_shop_catalog = _shop_catalog_text()
	var counter_path := "res://assets/sprites/shops/weapon_counter.png" if use_weapon_counter else "res://assets/sprites/shops/item_counter.png"
	_shop_counter_tex.texture = _load_png_tex(counter_path)
	_shop_type_label.text = _shop_type_str
	_shop_welcome_label.text = "Welcome"
	_shop_items_label.text = _shop_catalog
	_speaker_label.text = _shop_title
	_dialog_label.text = "Welcome to the %s!\n%s" % [_shop_title, _shop_catalog]
	_dialog_pages = [_dialog_label.text]
	_current_page = 0
	_update_shop_cursor()

func _shop_show(title: String, body: String) -> void:
	_shop_welcome_label.text = title
	_shop_items_label.text = body
	_dialog_label.text = "%s: %s" % [_shop_title, (title + " " + body).replace("\n", " ")]
	_update_shop_cursor()

func _shop_render_list() -> void:
	var lines: Array[String] = []
	for i in range(_shop_list.size()):
		var it := str(_shop_list[i])
		var price := _shop_price(it)
		if _shop_mode == "SELL":
			price = int(price / 2)
		lines.append("%s%-9s%4dG" % ["▶" if i == _shop_list_cursor else " ", it.substr(0, 9), price])
	_shop_show("Sell which?" if _shop_mode == "SELL" else "Buy which?", "\n".join(lines))

func _shop_who_ok(m: Dictionary, item: String) -> bool:
	var gs := get_node_or_null("/root/GameState")
	if _shop_type_str in ["WHITE", "BLACK"]:
		return gs.can_learn(m, item) and not (item in (m.get("spells", []) as Array))
	return gs.can_equip(m, item)

func _shop_render_who() -> void:
	var gs := get_node_or_null("/root/GameState")
	var lines: Array[String] = []
	for i in range(gs.party.size()):
		var m: Dictionary = gs.party[i]
		lines.append("%s%s %s" % ["▶" if i == _shop_list_cursor else " ", str(m.get("name", "")), "" if _shop_who_ok(m, _shop_pick) else "(no)"])
	_shop_show("%s: who?" % _shop_pick, "\n".join(lines))

func _shop_best_member(item: String) -> int:
	var gs := get_node_or_null("/root/GameState")
	var best := -1
	var best_gain := -999
	for i in range(gs.party.size()):
		var m: Dictionary = gs.party[i]
		if not _shop_who_ok(m, item):
			continue
		var gain := 1
		if gs.WEAPONS.has(item):
			gain = int(gs.WEAPONS[item]["damage"]) - int(gs.WEAPONS.get(str(m.get("weapon", "")), {}).get("damage", 0))
		elif gs.ARMORS.has(item):
			var slot := str(gs.ARMORS[item]["slot"])
			gain = int(gs.ARMORS[item]["absorb"]) - int(gs.ARMORS.get(str(m.get(slot, "")), {}).get("absorb", 0))
		if gain > best_gain:
			best_gain = gain
			best = i
	return best if best >= 0 else 0

func _shop_set_flag() -> void:
	var gs := get_node_or_null("/root/GameState")
	match _shop_type_str:
		"WEAPON": gs.bought_weapon_coneria = true
		"ARMOR": gs.bought_armor_coneria = true
		"WHITE": gs.bought_white_magic_coneria = true
		"BLACK": gs.bought_black_magic_coneria = true
		"INN": gs.used_inn_coneria = true

func _shop_done(title: String, body: String) -> void:
	_shop_bought_this_visit = true
	_shop_set_flag()
	_shop_mode = "MAIN"
	_shop_cursor = 2
	_current_page = 1
	_shop_show(title, body)
	_update_camera_and_sprites()

func _shop_fail(body: String) -> void:
	_shop_mode = "MAIN"
	_shop_show("Sorry", body)

func _shop_buy_pressed() -> void:
	var gs := get_node_or_null("/root/GameState")
	match _shop_type_str:
		"INN":
			if gs.gold < INN_PRICE:
				_shop_fail("You need\n%d G." % INN_PRICE)
				return
			gs.gold -= INN_PRICE
			gs.restore_party(false)
			gs.used_inn_coneria = true
			var spot := _hero_tile
			if _is_walkable(_hero_tile.x, _hero_tile.y + 1):
				spot = Vector2i(_hero_tile.x, _hero_tile.y + 1)
			gs.save_game(name, spot, "down")
			_shop_done("Good morning", "HP and MP\nrestored.\n\nYour journey\nhas been\nrecorded.")
		"CLINIC":
			var fallen: Array = []
			for m in gs.party:
				if not gs.is_alive(m):
					fallen.append(m)
			if fallen.is_empty():
				_shop_done("Clinic", "All Light\nWarriors are\nhealthy!")
				return
			var m: Dictionary = fallen[0]
			var cost := CLINIC_PRICE_PER_LEVEL * int(m.get("level", 1))
			if gs.gold < cost:
				_shop_fail("Reviving\n%s costs\n%d G." % [str(m.get("name", "")), cost])
				return
			gs.gold -= cost
			m["hp"] = 1
			_shop_done("Warrior!", "%s\nreturns to\nlife!" % str(m.get("name", "")))
		_:
			_shop_list = (SHOP_STOCK.get(_shop_type_str, []) as Array).duplicate()
			_shop_list_cursor = max(0, _shop_list.find(SHOP_RECOMMENDED.get(_shop_type_str, "")))
			_shop_mode = "LIST"
			_shop_render_list()

func _shop_sell_pressed() -> void:
	var gs := get_node_or_null("/root/GameState")
	_shop_list = []
	for it in gs.inventory:
		if it is Dictionary and str(it.get("type", "")) in ["item", "weapon", "armor"]:
			_shop_list.append(str(it.get("name", "")))
	if _shop_list.is_empty() or _shop_type_str in ["INN", "CLINIC"]:
		_shop_show("Sell", "Nothing to\nsell.")
		_shop_cursor = 2
		_update_shop_cursor()
		return
	_shop_list_cursor = 0
	_shop_mode = "SELL"
	_shop_render_list()

func _shop_list_accept() -> void:
	var gs := get_node_or_null("/root/GameState")
	var item := str(_shop_list[_shop_list_cursor])
	if _shop_mode == "SELL":
		_remove_item(item)
		var gain := int(_shop_price(item) / 2)
		gs.gold += gain
		_shop_mode = "MAIN"
		_shop_show("Thank you!", "Sold %s\nfor %d G." % [item, gain])
		return
	var price := _shop_price(item)
	if gs.gold < price:
		_shop_fail("%s costs\n%d G. You\ncan't afford\nit." % [item, price])
		return
	if _shop_type_str == "ITEM":
		gs.gold -= price
		gs.inventory.append({"name": item, "type": "item", "desc": ITEM_DESCS.get(item, "")})
		_shop_done("Thank you!", "Bought\n%s.\n%d G left." % [item, gs.gold])
		return
	_shop_pick = item
	_shop_list_cursor = _shop_best_member(item)
	_shop_mode = "WHO"
	_shop_render_who()

func _shop_who_accept() -> void:
	var gs := get_node_or_null("/root/GameState")
	var m: Dictionary = gs.party[_shop_list_cursor]
	var item := _shop_pick
	var who := str(m.get("name", ""))
	if _shop_type_str in ["WHITE", "BLACK"]:
		var spells: Array = m.get("spells", [])
		if item in spells:
			_shop_fail("%s already\nknows %s." % [who, item])
			return
		if not gs.can_learn(m, item):
			_shop_fail("%s can't\nlearn %s." % [who, item])
			return
		var lvl := int(gs.get_spell(item).get("level", 1))
		var same := 0
		for sname in spells:
			if int(gs.get_spell(str(sname)).get("level", 1)) == lvl:
				same += 1
		if same >= 3:
			_shop_fail("%s knows 3\nlevel %d spells\nalready." % [who, lvl])
			return
		gs.gold -= _shop_price(item)
		spells.append(item)
		m["spells"] = spells
		_shop_done("Thank you!", "%s learned\n%s!" % [who, item])
		return
	if not gs.can_equip(m, item):
		_shop_fail("%s can't\nuse the\n%s." % [who, item])
		return
	gs.gold -= _shop_price(item)
	var slot := "weapon"
	if gs.ARMORS.has(item):
		slot = str(gs.ARMORS[item]["slot"])
	var old := str(m.get(slot, ""))
	if old != "":
		gs.inventory.append({"name": old, "type": "weapon" if slot == "weapon" else "armor", "desc": "Spare equipment."})
	m[slot] = item
	gs.recompute_member(m)
	var stat := "ATK %d" % int(m.get("attack", 0)) if slot == "weapon" else "DEF %d" % int(m.get("defense", 0))
	_shop_done("Thank you!", "%s equips\n%s.\n%s" % [who, item, stat])

func _update_shop_cursor() -> void:
	if _shop_hand_cursor:
		_shop_hand_cursor.position = Vector2(76, 298 + _shop_cursor * 36)
	var gs := get_node_or_null("/root/GameState")
	if _shop_gold_label and gs:
		_shop_gold_label.text = "%d G" % gs.gold

func _close_shop() -> void:
	_shop_active = false
	_shop_mode = "MAIN"
	_dialog_active = false
	_shop_panel.visible = false
	_dialog_panel.visible = false
	_hud_panel.visible = true
	_step_out_of_shop()

func _handle_shop_input(event: InputEvent) -> void:
	var up := event.is_action_pressed("move_up") or event.is_action_pressed("ui_up")
	var down := event.is_action_pressed("move_down") or event.is_action_pressed("ui_down")
	var accept := event.is_action_pressed("ui_accept")
	var cancel := event.is_action_pressed("ui_cancel")
	if _shop_mode in ["LIST", "SELL", "WHO"]:
		var n: int = _shop_list.size()
		if _shop_mode == "WHO":
			n = get_node("/root/GameState").party.size()
		if up or down:
			_shop_list_cursor = (_shop_list_cursor + (-1 if up else 1) + n) % n
			if _shop_mode == "WHO":
				_shop_render_who()
			else:
				_shop_render_list()
		elif cancel:
			_shop_mode = "MAIN"
			_shop_show("Welcome", _shop_catalog)
		elif accept:
			if _shop_mode == "WHO":
				_shop_who_accept()
			else:
				_shop_list_accept()
		return
	if up:
		_shop_cursor = (_shop_cursor - 1 + SHOP_OPTIONS.size()) % SHOP_OPTIONS.size()
		_update_shop_cursor()
	elif down:
		_shop_cursor = (_shop_cursor + 1) % SHOP_OPTIONS.size()
		_update_shop_cursor()
	elif cancel:
		_close_shop()
	elif accept:
		match _shop_cursor:
			0: _shop_buy_pressed()
			1: _shop_sell_pressed()
			_: _close_shop()

func _transition_to_map_id(target_map_id: int, tx: int, ty: int, facing: String = "up") -> void:
	var gs := get_node_or_null("/root/GameState")
	if gs:
		gs.spawn_tile = Vector2i(tx, ty)
		gs.spawn_facing = facing
		gs.next_map_id = target_map_id
	var scene_name := "DynamicMap"
	match target_map_id:
		0: scene_name = "Coneria"
		8: scene_name = "ConeriaCastle1F"
		12: scene_name = "TempleOfFiends"
		24: scene_name = "ConeriaCastle2F"
	get_tree().change_scene_to_file.call_deferred("res://scenes/%s.tscn" % scene_name)

func _check_tile_triggers(pos: Vector2i) -> void:
	var gs := get_node_or_null("/root/GameState")

	# 0. Overworld special tiles (Airship desert, Caravan, Mirage Tower chime)
	if map_key_id == "overworld" and gs:
		if gs.in_airship:
			return
		var ow_tid := int(_grid[pos.y][pos.x]) & 0x7F
		var ow_sp := str(_tile_defs.get(ow_tid, {}).get("special", ""))
		if ow_sp == "floater_airship" and gs.floater_obtained and not gs.airship_obtained:
			gs.airship_obtained = true
			gs.airship_pos = pos
			gs.in_airship = true
			_refresh_vehicle_sprites()
			_refresh_hero_sprite_texture()
			_show_dialog("Airship", ["The FLOATER resonates beneath the Ryukahn Desert! An ancient AIRSHIP rises from the sands—press Confirm over grass to land!"])
			return
		if ow_sp == "caravan" and not gs.bottle_obtained:
			if gs.gold >= 50000:
				gs.gold -= 50000
				gs.bottle_obtained = true
				gs.add_key_item("BOTTLE", "A glowing fairy trapped inside a glass bottle.")
				_show_dialog("Desert Caravan", ["Welcome to the Caravan! For 50,000 G, you bought the mysterious BOTTLE containing a trapped Fairy!"])
			else:
				_show_dialog("Desert Caravan", ["Welcome to the Caravan! I have a rare BOTTLE with a Fairy inside for 50,000 G. Come back when you have enough gold!"])
			return
		if ow_sp == "need_chime" and not gs.chime_obtained:
			_show_dialog("Mirage Tower", ["The desert sands shimmer with a magical barrier. Only the Lefeinish CHIME can open the way to Mirage Tower."])
			return

	# 1. Check Shop Doors
	var shop_tr = _shop_at(pos)
	if shop_tr != null:
		_trigger_shop(int(shop_tr.get("shopId", 1)))
		return

	# 2. Check Teleports & Exits (All 61 Maps + Full 256x256 Overworld)
	for tp in _teleports:
		if tp is Dictionary and int(tp.get("x", -1)) == pos.x and int(tp.get("y", -1)) == pos.y:
			var ttype := str(tp.get("type", ""))
			if ttype == "enter_map":
				var tmid := int(tp.get("targetMapId", -1))
				if tmid == 23 and gs and not gs.chime_obtained:
					_show_dialog("Mirage Tower", ["A mystical seal blocks Mirage Tower. You need the CHIME from Lefein."])
					return
				var target_scene := str(tp.get("targetScene", "DynamicMap"))
				if gs:
					gs.spawn_tile = Vector2i(int(tp.get("targetX", 16)), int(tp.get("targetY", 21)))
					gs.spawn_facing = "up"
					gs.next_map_id = tmid
					gs.overworld_return_tile = Vector2i(pos.x, min(255, pos.y + 1))
				get_tree().change_scene_to_file.call_deferred("res://scenes/%s.tscn" % target_scene)
				return
			elif ttype == "normal_teleport":
				var tmid := int(tp.get("targetMapId", -1))
				if gs and gs.current_map_id == 41 and tmid == 47 and not gs.cube_obtained:
					_show_dialog("Transporter", ["Transporter operation requires a CUBE."])
					return
				var tx := int(tp.get("targetX", 12))
				var ty := int(tp.get("targetY", 17))
				if tmid == 24 and tx == 12 and ty == 18:
					ty = 17
				elif tmid == 8 and tx == 12 and ty == 18:
					ty = 19
				if tmid >= 0:
					_transition_to_map_id(tmid, tx, ty, "up" if tmid != 8 else "down")
					return
				var tmap_name := str(tp.get("targetMapName", ""))
				if "Coneria Castle 2F" in tmap_name:
					_transition_to_map_id(24, 12, 17, "up")
					return
				elif "Coneria Castle 1F" in tmap_name:
					_transition_to_map_id(8, 12, 19, "down")
					return
			elif ttype in ["exit_to_overworld", "warp_previous_floor"]:
				if gs:
					var ret: Vector2i = gs.overworld_return_tile
					if tp.has("targetOverworldX") and tp.has("targetOverworldY") and tp["targetOverworldX"] != null:
						ret = Vector2i(int(tp["targetOverworldX"]), min(255, int(tp["targetOverworldY"]) + 1))
					elif name == "Coneria":
						ret = Vector2i(153, 162)
					elif name == "ConeriaCastle1F":
						ret = Vector2i(153, 160)
					elif name == "TempleOfFiends":
						ret = Vector2i(130, 124)
					elif ret == Vector2i(153, 162):
						var reg: Dictionary = gs.map_registry.get(str(gs.current_map_id), {})
						var oe: Array = reg.get("overworldExit", [])
						if oe.size() == 2:
							ret = Vector2i(int(oe[0]), int(oe[1]))
					gs.spawn_tile = ret
					gs.spawn_facing = "down"
				get_tree().change_scene_to_file.call_deferred("res://scenes/WorldMap.tscn")
				return

	# 3. Scripted first IMP on the road, then zone-scaled random encounters (overworld + dungeons)
	if not gs:
		return
	_steps_since_battle += 1
	if name == "WorldMap":
		gs.overworld_steps += 1
		if not gs.first_encounter_won and gs.overworld_steps >= 14:
			_start_battle("IMP", {}, func():
				gs.first_encounter_won = true
			)
			return
	_maybe_random_encounter(pos)

func _maybe_random_encounter(pos: Vector2i) -> void:
	var gs := get_node_or_null("/root/GameState")
	if not gs or not gs.encounters_enabled or _steps_since_battle <= ENCOUNTER_GRACE_STEPS:
		return
	var table: Array = []
	if name == "WorldMap":
		if gs.in_airship or not gs.first_encounter_won:
			return
		var tid := int(_grid[pos.y][pos.x]) & 0x7F
		if not bool((_tile_defs.get(tid, {}) as Dictionary).get("encounter", false)):
			return
		if gs.in_ship:
			table = ["2-3 SAHAG", "1-2 SHARK", "2-4 KYZOKU", "1-2 SEASNAKE"]
		elif pos.y < 100:
			table = ["1-2 WYVERN", "1-2 TROLL", "1-2 FROST_D", "2-3 OGRE"]
		elif pos.x < 110:
			table = ["2-3 ZOMBIE", "1-2 GHOUL", "1-2 OGRE", "2-3 WOLF"]
		else:
			table = ["1-3 IMP", "1-2 WOLF", "1-2 GRIMP"]
	elif name == "TempleOfFiends":
		if gs.garland_defeated:
			return
		table = TEMPLE_ENCOUNTERS
	else:
		var reg_tier := int((gs.map_registry.get(str(gs.current_map_id), {}) as Dictionary).get("encounterTier", 0))
		if reg_tier <= 0:
			return
		var raw_slots: Array = _map_data.get("encounterSlots", [])
		if not raw_slots.is_empty():
			table = raw_slots
		else:
			var tier_tables := {
				2: ["2-3 GHOUL", "1-2 GARGOYLE", "2-3 SCORP", "1-2 CRAWL"],
				3: ["1-2 TROLL", "2-3 MUMMY", "1-2 EARTH", "2-3 COBRA"],
				4: ["1-2 GARGOYLE", "1-2 MEDUSA", "2-3 ZOMBIE"],
				5: ["1-2 FIRE", "1-2 RED_D", "1-2 FROST_D", "1-2 FRGIANT"],
				6: ["2-3 SAHAG", "1-2 SHARK", "1-2 WATER", "1-2 SEATROLL"],
				7: ["1-2 BLUE_D", "1-2 SENTRY", "1-2 AIR", "1-2 CHIMERA"],
				8: ["1-2 GAS_D", "1-2 IRONGOL", "1-2 WORM", "1-2 EVILMAN"],
			}
			table = tier_tables.get(reg_tier, ["2-3 IMP", "1-2 WOLF"])
	if table.is_empty() or randi() % ENCOUNTER_ODDS != 0:
		return
	var slot = table[randi() % table.size()]
	var summary := str(slot.get("summary", "")) if slot is Dictionary else str(slot)
	_start_formation_from_summary(summary)

func _open_menu() -> void:
	if _menu_index >= _menu_count():
		_menu_index = 0
	_menu_open = true
	_menu_panel.visible = true
	_update_menu_cursor()

func _update_menu_cursor() -> void:
	for i in range(_menu_item_labels.size()):
		var prefix := "▶ " if i == _menu_index else "  "
		_menu_item_labels[i].text = prefix + MENU_ITEMS[i]
		_menu_item_labels[i].visible = i < _menu_count()
		_menu_item_labels[i].add_theme_color_override("font_color", NESWindow.NES_GOLD if i == _menu_index else NESWindow.NES_WHITE)

func _execute_command() -> void:
	var cmd: String = MENU_ITEMS[_menu_index]
	_menu_open = false
	_menu_panel.visible = false
	match cmd:
		"TALK":
			_cmd_talk()
		"SEARCH":
			_cmd_search()
		"STATUS":
			_cmd_status()
		"ITEM":
			_cmd_item()
		"MAGIC":
			_cmd_magic()
		"WARP":
			_cmd_warp()

func _interact_in_front() -> void:
	var gs := get_node_or_null("/root/GameState")
	# Boarding / Landing the Airship on WorldMap
	if map_key_id == "overworld" and gs:
		if gs.airship_obtained and not gs.in_airship and _hero_tile == gs.airship_pos:
			gs.in_airship = true
			gs.in_ship = false
			_refresh_vehicle_sprites()
			_refresh_hero_sprite_texture()
			return
		if gs.in_airship:
			var tid := int(_grid[_hero_tile.y][_hero_tile.x]) & 0x7F
			var td: Dictionary = _tile_defs.get(tid, {})
			if bool(td.get("airshipLanding", false)) or (bool(td.get("walkable", false)) and not bool(td.get("forest", false))):
				gs.in_airship = false
				gs.airship_pos = _hero_tile
				_refresh_vehicle_sprites()
				_refresh_hero_sprite_texture()
				return
			_show_dialog("Airship", ["Cannot land here! Fly over open grassland to land."])
			return
	var f_tile := _hero_tile + _hero_facing
	var shop_here = _shop_at(_hero_tile)
	if shop_here == null:
		shop_here = _shop_at(f_tile)
	if shop_here != null:
		_trigger_shop(int(shop_here.get("shopId", 1)))
		return
	if _npc_sprites.has("%d,%d" % [f_tile.x, f_tile.y]):
		_cmd_talk()
	elif _chest_at(_hero_tile) != null or _chest_at(f_tile) != null:
		_cmd_search()
	else:
		_cmd_talk()

func _cmd_talk() -> void:
	var f_tile := _hero_tile + _hero_facing
	var shop_here = _shop_at(_hero_tile)
	if shop_here == null:
		shop_here = _shop_at(f_tile)
	if shop_here != null:
		_trigger_shop(int(shop_here.get("shopId", 1)))
		return

	var key := "%d,%d" % [f_tile.x, f_tile.y]
	var entry: Dictionary = _npc_sprites.get(key, {})
	if entry.is_empty():
		for d in [Vector2i(0, -1), Vector2i(0, 1), Vector2i(-1, 0), Vector2i(1, 0)]:
			var k2 := "%d,%d" % [_hero_tile.x + d.x, _hero_tile.y + d.y]
			if _npc_sprites.has(k2):
				entry = _npc_sprites[k2]
				key = k2
				break
	if entry.is_empty():
		_show_dialog("System", ["There is no one there."])
		return

	var npc: Dictionary = entry.get("data", {})
	var nspr = entry.get("sprite")
	var gid := int(entry.get("gfx_id", -1))
	if nspr is Sprite2D and nspr.texture != null and nspr.texture.get_width() >= 48 and not (gid in ANIMATED_NPC_GFX):
		var nx := int(npc.get("x", 0))
		var ny := int(npc.get("y", 0))
		var diff := _hero_tile - Vector2i(nx, ny)
		if abs(diff.x) > abs(diff.y):
			nspr.region_rect = Rect2(32, 0, 16, 16)
			nspr.flip_h = (diff.x > 0)
		elif diff.y < 0:
			nspr.region_rect = Rect2(16, 0, 16, 16)
			nspr.flip_h = false
		else:
			nspr.region_rect = Rect2(0, 0, 16, 16)
			nspr.flip_h = false
	var oid := int(npc.get("objectId", 0))
	var dlgs: Dictionary = npc.get("dialogues", {})
	var gs := get_node_or_null("/root/GameState")

	# 1. King of Coneria (objectId 1 in ConeriaCastle2F)
	if oid == 1:
		if gs and gs.bridge_built:
			var d3 := str(dlgs.get("dialogue_3", "The Princess always worries about you."))
			_show_dialog("King of Coneria", [d3])
		elif gs and gs.princess_rescued:
			var d2 := str(dlgs.get("dialogue_2", "Thank you for saving the Princess. To aid your quest I ordered a bridge built to the continent. Go now, and make the ORBS shine again!!"))
			_show_dialog("King of Coneria", [d2], func():
				if gs:
					gs.bridge_built = true
			)
		else:
			var d1 := str(dlgs.get("dialogue_1", "LIGHT WARRIORS.... Just as in Lukahn's prophecy. Garland has kidnapped the Princess. Please help her!!"))
			_show_dialog("King of Coneria", [d1], func():
				if gs:
					gs.king_intro_done = true
			)
		return

	# 2. Princess Sara in Castle (objectId 18)
	if oid == 18:
		if gs and gs.lute_obtained:
			var s2 := str(dlgs.get("dialogue_2", "Now, get ready for your trip, and make the ORBS shine again."))
			_show_dialog("Princess Sara", [s2])
		else:
			var s1 := str(dlgs.get("dialogue_1", "This LUTE has been passed down from Queen to Princess for 2000 years. Garland stole it when he kidnapped me. Please accept it as my gift, it just might come in handy."))
			_show_dialog("Princess Sara", [s1], func():
				if gs:
					gs.lute_obtained = true
					if not _has_item("Lute"):
						gs.inventory.append({"name": "Lute", "type": "key", "desc": "Passed down from Queen to Princess."})
			)
		return

	# 3. Garland Boss in Temple of Fiends (objectId 2)
	if oid == 2:
		var g_text := str(dlgs.get("dialogue_1", "No one touches my Princess!! LIGHT WARRIORS?? You impertinent fools. I, Garland, will knock you all down!!"))
		_show_dialog("Garland", [g_text], func():
			_start_battle("GARLAND", {}, func():
				if _npc_sprites.has(key):
					var spr_node = _npc_sprites[key].get("sprite")
					if spr_node:
						spr_node.visible = false
					_npc_sprites.erase(key)
				_show_dialog("Princess Sara", [
					"So, you are the LIGHT WARRIORS! Thank you."
				], func():
					if gs:
						gs.garland_defeated = true
						gs.princess_rescued = true
				)
			)
		)
		return

	# 4. Bikke the Pirate (objectId 4 in Pravoka) -> Ship
	if oid == 4:
		if gs and gs.bikke_defeated:
			_show_dialog("Bikke the Pirate", ["Okay, you got me. Take my SHIP. I won't be any more bother. I promise."])
		else:
			_show_dialog("Bikke the Pirate", ["Aye, I am Bikke the Pirate, and surprised I am that you scurvy dogs have the nerve to face me. Mates! Get those landlubbers!"], func():
				_start_battle("PIRATE", {}, func():
					if gs:
						gs.bikke_defeated = true
						gs.ship_obtained = true
						gs.ship_pos = Vector2i(211, 152)
					_show_dialog("Bikke the Pirate", ["Okay, you got me. Take my SHIP—it's docked right outside Pravoka!"])
				)
			)
		return

	# 5 & 6. Elf Doctor & Sleeping Elf Prince (objectIds 5, 6 in Elfland Castle) -> Mystic Key
	if oid in [5, 6]:
		if gs and gs.mystic_key_obtained:
			_show_dialog("Elf Prince", ["I feel fine now. Thank you. Peace will return to ElfLand."])
		elif gs and gs.herb_obtained:
			_show_dialog("Elf Doctor", ["Oh, this HERB will release the Prince from Astos' curse. Look! He is waking...."], func():
				if gs:
					gs.elf_prince_awake = true
					gs.mystic_key_obtained = true
					gs.add_key_item("Mystic Key", "Unlocks the sealed treasure vaults across the world.")
				_show_dialog("Elf Prince", ["Is this a dream?.... Are you, the LIGHT WARRIORS?.... So, as legend says, I give you the mystic KEY."])
			)
		else:
			_show_dialog("Elf Doctor", ["For five years the Prince has slept under Astos' spell. Only HERB can wake him!"])
		return

	# 7. Astos, King of the Dark Elves (objectId 7 in Northwest Castle) -> Crystal
	if oid == 7:
		if gs and gs.astos_defeated:
			_show_dialog("Northwest Castle", ["The Dark Elf King Astos has been vanquished."])
		elif gs and gs.crown_obtained:
			_show_dialog("Astos", ["HA, HA, HA! I am Astos, King of the Dark Elves. I have Matoya's CRYSTAL, and you shall give me that CROWN, now!!!"], func():
				_start_battle("ASTOS", {}, func():
					if gs:
						gs.astos_defeated = true
						gs.crystal_obtained = true
						gs.add_key_item("CRYSTAL", "Matoya's Crystal Eye.")
					_show_dialog("Victory", ["Astos is defeated! You recovered Matoya's CRYSTAL!"])
				)
			)
		else:
			_show_dialog("King of Northwest Castle", ["Astos double-crossed us. Go south, to the Cave of Marsh, to retrieve the CROWN. Then, bring it directly back to me!"])
		return

	# 8. Nerrick the Dwarf (objectId 8 in Dwarf Cave) -> Canal
	if oid == 8:
		if gs and gs.canal_opened:
			_show_dialog("Nerrick", ["My canal is open! Sail west through it to reach the outer ocean!"])
		elif gs and gs.tnt_obtained:
			_show_dialog("Nerrick", ["Oh, wonderful! Nice work! Yes, yes indeed, this TNT is just what I need to finish my canal. Now excuse me while I get to work!"], func():
				if gs:
					gs.canal_opened = true
				_show_dialog("Canal Opened", ["KABOOM! Nerrick blasted open the Canal! Your Ship can now sail beyond the Aldi Sea!"])
			)
		else:
			_show_dialog("Nerrick", ["A rock blocks construction of my canal. If I only had TNT."])
		return

	# 9. Smyth the Dwarf (objectId 9 in Dwarf Cave) -> Excalibur
	if oid == 9:
		if gs and gs.excalibur_forged:
			_show_dialog("Smyth", ["Wield EXCALIBUR with honor, Light Warriors!"])
		elif gs and gs.adamant_obtained:
			_show_dialog("Smyth", ["ADAMANT!! Now let me make the sword for you.... Here, the best work I've ever done. It is my gift."], func():
				if gs:
					gs.excalibur_forged = true
					gs.inventory.append({"name": "Excalibur", "type": "item", "desc": "Legendary blade forged from Adamant."})
					if not gs.party.is_empty() and gs.can_equip(gs.party[0], "Excalibur"):
						gs.party[0]["weapon"] = "Excalibur"
						gs.recompute_member(gs.party[0])
				_show_dialog("Excalibur", ["Smyth forged the legendary EXCALIBUR!"])
			)
		else:
			_show_dialog("Smyth", ["For the LIGHT WARRIORS I will make a truly legendary sword. However, my supply of ADAMANT is exhausted."])
		return

	# 10. Matoya the Witch (objectId 10 in Matoya's Cave) -> Herb
	if oid == 10:
		if gs and gs.herb_obtained:
			_show_dialog("Matoya", ["You have no more business here. Go!!"])
		elif gs and gs.crystal_obtained:
			_show_dialog("Matoya", ["The Prince needs HERB? I'll trade the most powerful HERB to get my CRYSTAL back.... Oh! I can see!!"], func():
				if gs:
					gs.herb_obtained = true
					gs.add_key_item("HERB", "Wakes the sleeping Elf Prince.")
				_show_dialog("Matoya", ["You received Matoya's HERB! Bring it to the Elf Prince in Elfland Castle."])
			)
		else:
			_show_dialog("Matoya", ["Where is my CRYSTAL? I can't see anything without it.... Who stole my CRYSTAL?"])
		return

	# 11. Dr. Unne (objectId 11 in Melmond) -> Lefeinish
	if oid == 11:
		if gs and gs.lefeinish_learned:
			_show_dialog("Dr. Unne", ["Now you understand the ancient Lefeinish language! Visit Lefein in the northeast."])
		elif gs and gs.slab_obtained:
			_show_dialog("Dr. Unne", ["A SLAB!! This SLAB will lead us to solve the riddle of the Lefeinish!! Now, listen to me...."], func():
				if gs:
					gs.lefeinish_learned = true
				_show_dialog("Dr. Unne", ["You learned the ancient Lefeinish language!"])
			)
		else:
			_show_dialog("Dr. Unne", ["Everybody knows me. What?! You've never heard of Dr. Unne?"])
		return

	# 12. Vampire (objectId 12 in Earth Cave B3)
	if oid == 12:
		if gs and gs.vampire_defeated:
			_show_dialog("Earth Cave", ["The Vampire's chamber is silent."])
		else:
			_show_dialog("Vampire", ["All living things are born to die. No one can defeat me, the Vampire!!"], func():
				_start_battle("VAMPIRE", {}, func():
					if gs:
						gs.vampire_defeated = true
						gs.ruby_obtained = true
						gs.add_key_item("RUBY", "A dazzling red ruby—Titan's favorite treat.")
					if _npc_sprites.has(key):
						var sn = _npc_sprites[key].get("sprite")
						if sn: sn.visible = false
						_npc_sprites.erase(key)
					_show_dialog("Victory", ["The Vampire is destroyed! You obtained the Star RUBY!"])
				)
			)
		return

	# 13. Sarda the Sage (objectId 13 in Sarda's Cave) -> Rod
	if oid == 13:
		if gs and gs.rod_obtained:
			_show_dialog("Sarda", ["Take the ROD back to the Earth Cave and destroy the Earth Fiend!"])
		else:
			_show_dialog("Sarda", ["Use this ROD behind the Vampire's room. Hiding deep inside you will find the cause of the earth's rot."], func():
				if gs:
					gs.rod_obtained = true
					gs.add_key_item("ROD", "Opens the sealed stone plate in Earth Cave B3.")
			)
		return

	# 14. Bahamut, King of Dragons (objectId 14 in Bahamut's Room B2) -> Class Promotion!
	if oid == 14:
		if gs and gs.class_promoted:
			_show_dialog("Bahamut", ["Well, well.... You have become fine Warriors. Go forth and restore the four ORBS!"])
		elif gs and gs.tail_obtained:
			_show_dialog("Bahamut", ["The TAIL of a rat proves your courage. I shall give you the honor due true Warriors."], func():
				if gs:
					var promo_msgs: Array = gs.promote_party_classes()
					_refresh_hero_sprite_texture()
					_update_camera_and_sprites()
					_show_dialog("CLASS PROMOTION!", promo_msgs if not promo_msgs.is_empty() else ["The Light Warriors have been promoted!"])
			)
		else:
			_show_dialog("Bahamut", ["I am BAHAMUT, King of the Dragons. Bring me proof of your courage, to receive the honor due true Warriors."])
		return

	# 15 / 187. Lefeinish Elder (objectId 187 in Lefein) -> Chime
	if oid in [15, 187]:
		if gs and gs.chime_obtained:
			_show_dialog("Lefeinish Elder", ["Use the CHIME to enter Mirage Tower in the northern desert."])
		elif gs and gs.lefeinish_learned:
			_show_dialog("Lefeinish Elder", ["You speak our ancient tongue! Take this CHIME—it will open the Mirage Tower."], func():
				if gs:
					gs.chime_obtained = true
					gs.add_key_item("CHIME", "Opens the Mirage Tower in the Yahnikurm Desert.")
			)
		else:
			_show_dialog("Lefeinish Elder", ["Lu... pa... ka... (You cannot understand Lefeinish without Dr. Unne's help!)"])
		return

	# 16. Submarine Girl (objectId 16 in Onrac) -> Sea Shrine B3 (Map 44)
	if oid == 16:
		if gs and gs.oxyale_obtained:
			_show_dialog("Submarine Girl", ["WARRIORS, you have OXYALE. The mermaids wait, please help them! Boarding the submarine to the Sea Shrine!"], func():
				_transition_to_map_id(44, 21, 42, "up")
			)
		else:
			_show_dialog("Submarine Girl", ["I made a submarine to save the mermaids. But, to go deep enough it will require OXYALE."])
		return

	# 17. Waterfall Robot (objectId 17 in Waterfall) -> Cube
	if oid == 17:
		if gs and gs.cube_obtained:
			_show_dialog("Robot", ["Please.... save the Floating Castle...."])
		else:
			_show_dialog("Robot", ["Take this CUBE. With it, you can transfer to the FLOATING CASTLE."], func():
				if gs:
					gs.cube_obtained = true
					gs.add_key_item("CUBE", "Activates the teleporter atop Mirage Tower 3F.")
			)
		return

	# 19. Fairy in Gaia Spring (objectId 19 in Gaia) -> Oxyale
	if oid == 19:
		if gs and gs.oxyale_obtained:
			_show_dialog("Fairy", ["Thank you for saving me. Remember! OXYALE will give you air."])
		elif gs and gs.bottle_obtained:
			_show_dialog("Fairy", ["That pirate trapped me in the BOTTLE. I will draw OXYALE from the bottom of the spring for you."], func():
				if gs:
					gs.oxyale_obtained = true
					gs.add_key_item("OXYALE", "Allows breathing underwater in Onrac's Submarine.")
			)
		else:
			_show_dialog("Fairy Spring", ["The waters shimmer... Only a Fairy released from a BOTTLE can draw OXYALE from this spring."])
		return

	# 20. Titan (objectId 20 in Titan's Tunnel) -> Eats Ruby
	if oid == 20:
		if gs and gs.ruby_obtained:
			_show_dialog("Titan", ["If you want pass, give me the RUBY.... Crunch, crunch, crunch, mmm, it tastes so sweet. Rubies are my favorite."], func():
				if gs:
					gs.titan_fed = true
				if _npc_sprites.has(key):
					var sn = _npc_sprites[key].get("sprite")
					if sn: sn.visible = false
					_npc_sprites.erase(key)
			)
		else:
			_show_dialog("Titan", ["No one passes this road. Bring me a RUBY!"])
		return

	# 21. Lukahn / Circle of Sages (objectId 21 in Crescent Lake) -> Canoe
	if oid == 21:
		if gs and gs.canoe_obtained:
			_show_dialog("Lukahn", ["With this CANOE go to GURGU VOLCANO and the ICE CAVE, and restore the ORBS!"])
		elif gs and gs.orb_earth_lit:
			_show_dialog("Lukahn", ["Great job vanquishing the Earth FIEND. Now, the Fire FIEND wakes. With this CANOE go to the VOLCANO, and defeat that FIEND also!"], func():
				if gs:
					gs.canoe_obtained = true
					gs.add_key_item("CANOE", "Allows paddling across rivers on the World Map.")
			)
		else:
			_show_dialog("Lukahn", ["400 years ago, we lost control of the Wind. 200 years later Water, then Earth, and Fire followed. Defeat the Earth Fiend in the Earth Cave!"])
		return

	# 27, 28, 29, 30. The Four Elemental Fiends (Lich, Kary, Kraken, Tiamat)
	if oid in [27, 28, 29, 30]:
		var fiend_cfg := {
			27: ["Lich", "LICH", "The FIEND's ball cracks open... It is LICH, Fiend of Earth!", "orb_earth_lit", "EARTH"],
			28: ["Kary", "KARY", "I, KARY, Fiend of Fire, will burn you to ashes!!", "orb_fire_lit", "FIRE"],
			29: ["Kraken", "KRAKEN", "Ho, Ho, Ho... I, KRAKEN, Fiend of Water, shall drag you to the abyss!!", "orb_water_lit", "WATER"],
			30: ["Tiamat", "TIAMAT", "So, you have come this far... I, TIAMAT, Fiend of Wind, shall strike you down!!", "orb_wind_lit", "WIND"],
		}
		var cfg: Array = fiend_cfg[oid]
		_show_dialog(cfg[0], [cfg[2]], func():
			_start_battle(cfg[1], {}, func():
				if gs:
					match oid:
						27:
							gs.lich_defeated = true
							gs.orb_earth_lit = true
						28:
							gs.kary_defeated = true
							gs.orb_fire_lit = true
						29:
							gs.kraken_defeated = true
							gs.orb_water_lit = true
						30:
							gs.tiamat_defeated = true
							gs.orb_wind_lit = true
				if _npc_sprites.has(key):
					var sn = _npc_sprites[key].get("sprite")
					if sn: sn.visible = false
					_npc_sprites.erase(key)
				_show_dialog("ORB RESTORED!", ["The %s ORB shines brightly once again! (%d/4 ORBS LIT)" % [cfg[4], gs.orbs_lit_count() if gs else 1]])
			)
		)
		return

	# 202. Black Orb Time Gate (Temple of Fiends Present -> Temple of Fiends Revisited 1F, Map 52)
	if oid == 202:
		if gs and gs.all_orbs_lit():
			_show_dialog("Black Orb", ["The four ORBS now cover the black ORB.... To take a step forward is to go back 2000 years in time!"], func():
				_transition_to_map_id(52, 20, 22, "up")
			)
		else:
			_show_dialog("Black Orb", ["The black ORB glitters ominously.... But nothing happens. (%d/4 ORBS LIT)" % (gs.orbs_lit_count() if gs else 0)])
		return

	# 24, 25, 26. Garland / CHAOS Final Boss (Temple of Fiends Revisited B5, Map 59)
	if oid in [24, 25, 26]:
		_show_dialog("Garland / CHAOS", [
			"Remember me, Garland? The Four FIENDS sent me back 2000 years into the past.",
			"After 2000 years, the Time-Loop will close. I will live forever as CHAOS, and you shall meet doom!!"
		], func():
			_start_battle("CHAOS", {}, func():
				if gs:
					gs.chaos_defeated = true
					gs.game_completed = true
				_show_dialog("FINALE — THE LIGHT RESTORED", [
					"CHAOS HAS FALLEN! The 2000-year Time-Loop is broken forever.",
					"The Four Crystals shine with radiant light across Coneria, Pravoka, Elfland, Melmond, Crescent Lake, Onrac, Gaia, and Lefein.",
					"Congratulations, LIGHT WARRIORS! You have completed Fantasy: Light Warriors!"
				])
			)
		)
		return

	# Default NPC dialogue from NES text dump (switches to dialogue_2 after Princess Sara is rescued)
	var speaker_name := str(npc.get("speaker", "Villager"))
	var chosen_text := "This is Coneria, the dream city."
	var prefer_keys := ["dialogue_2", "dialogue_1", "dialogue_3"] if (gs and gs.princess_rescued) else ["dialogue_1", "dialogue_2", "dialogue_3"]
	for k in prefer_keys:
		if dlgs.has(k) and str(dlgs[k]).strip_edges() != "":
			chosen_text = str(dlgs[k])
			break
	_show_dialog(speaker_name, [chosen_text], func():
		if gs and name == "Coneria":
			gs.talked_coneria_guard = true
	)

func _chest_at(pos: Vector2i) -> Variant:
	for ch in _chests:
		if ch is Dictionary and int(ch.get("x", -1)) == pos.x and int(ch.get("y", -1)) == pos.y:
			return ch
	return null

func _cmd_search() -> void:
	var ch = _chest_at(_hero_tile)
	if ch == null:
		ch = _chest_at(_hero_tile + _hero_facing)
	if ch == null:
		for d in [Vector2i(0, -1), Vector2i(0, 1), Vector2i(-1, 0), Vector2i(1, 0)]:
			ch = _chest_at(_hero_tile + d)
			if ch != null:
				break
	if ch == null:
		_show_dialog("Search", ["Nothing found here."])
		return

	var cx := int(ch.get("x", 0))
	var cy := int(ch.get("y", 0))
	var key := "%s:%d,%d" % [map_key_id, cx, cy]
	var gs := get_node_or_null("/root/GameState")
	if gs and gs.opened_chests.has(key):
		_show_dialog("Treasure Chest", ["The treasure chest is empty."])
		return

	var contents := str(ch.get("contents", "HEAL Potion"))
	if gs:
		var cl := contents.to_upper()
		if contents.ends_with("G") and contents.split(" ")[0].is_valid_int():
			gs.gold += contents.split(" ")[0].to_int()
		elif "CROWN" in cl:
			gs.crown_obtained = true
			gs.add_key_item("CROWN", "Stolen Crown of the Northwest Castle.")
		elif "TNT" in cl:
			gs.tnt_obtained = true
			gs.add_key_item("TNT", "Explosive powder for Nerrick's Canal.")
		elif "RUBY" in cl:
			gs.ruby_obtained = true
			gs.add_key_item("RUBY", "Titan's favorite gem.")
		elif "FLOATER" in cl:
			gs.floater_obtained = true
			gs.add_key_item("FLOATER", "Raises the ancient Airship in the Ryukahn Desert.")
		elif "TAIL" in cl:
			gs.tail_obtained = true
			gs.add_key_item("TAIL", "Rat Tail — proof of courage for Bahamut.")
		elif "SLAB" in cl:
			gs.slab_obtained = true
			gs.add_key_item("SLAB", "Rosetta Stone slab for Dr. Unne.")
		elif "ADAMANT" in cl:
			gs.adamant_obtained = true
			gs.add_key_item("ADAMANT", "Legendary ore for Smyth to forge Excalibur.")
		else:
			gs.inventory.append({"name": contents, "type": "item", "desc": "Found in %s." % map_key_id})

	var marker_key := "%d,%d" % [cx, cy]
	if _chest_markers.has(marker_key):
		_chest_markers[marker_key].color = Color(0.2, 0.85, 0.25, 0.35)
	_update_camera_and_sprites()
	_show_dialog("Treasure Chest", ["In the treasure chest, the LIGHT WARRIORS found %s!" % contents], func():
		if gs:
			gs.opened_chests[key] = true
			gs.opened_chests["%d,%d" % [cx, cy]] = true
	)

func _cmd_status() -> void:
	var gs := get_node_or_null("/root/GameState")
	var lines: Array[String] = ["=== LIGHT WARRIORS PARTY STATUS ==="]
	if gs:
		lines.append("GOLD: %d G   ORBS: %d/4 (E:%s F:%s W:%s A:%s)" % [
			gs.gold, gs.orbs_lit_count(),
			"*" if gs.orb_earth_lit else "-",
			"*" if gs.orb_fire_lit else "-",
			"*" if gs.orb_water_lit else "-",
			"*" if gs.orb_wind_lit else "-"
		])
		lines.append("BRIDGE:%s  SHIP:%s  CANOE:%s  AIRSHIP:%s" % [
			"YES" if gs.bridge_built else "NO",
			"YES" if gs.ship_obtained else "NO",
			"YES" if gs.canoe_obtained else "NO",
			"YES" if gs.airship_obtained else "NO"
		])
		lines.append("")
		for m in gs.party:
			if m is Dictionary:
				lines.append("%s (%s Lv.%d)  HP:%d/%d  MP:%d/%d  ATK:%d DEF:%d  WPN:%s ARM:%s" % [
					str(m.get("name", "")), str(m.get("class", "")), int(m.get("level", 1)),
					int(m.get("hp", 0)), int(m.get("hp_max", 0)),
					int(m.get("mp", 0)), int(m.get("mp_max", 0)),
					int(m.get("attack", 10)), int(m.get("defense", 0)),
					str(m.get("weapon", "")), str(m.get("armor", ""))
				])
	_status_label.text = "\n".join(lines)
	_status_open = true
	_status_panel.visible = true

func _class_abbr(cls: String) -> String:
	var abbr := {"Fighter": "FI", "Thief": "TH", "Black Belt": "BB", "Red Mage": "RM", "White Mage": "WM", "Black Mage": "BM"}
	return str(abbr.get(cls, cls.substr(0, 2).to_upper()))

func _menu_count() -> int:
	return MENU_ITEMS.size() if _debug_active else MENU_ITEMS.size() - 1

# Field MAGIC / ITEM pickers: list → target, drawn in the dialog window.
var _field_mode: String = ""
var _field_list: Array = []
var _field_cursor: int = 0
var _field_caster: int = -1
var _field_pick: String = ""
const FIELD_SPELLS := ["CURE"]
const FIELD_ITEMS := ["HEAL Potion", "TENT", "CABIN"]

func _field_open(mode: String, title: String, entries: Array, cursor: int = 0) -> void:
	_field_mode = mode
	_field_list = entries
	_field_cursor = clampi(cursor, 0, max(0, entries.size() - 1))
	_dialog_active = true
	_dialog_on_done = Callable()
	_dialog_pages = []
	_current_page = 0
	_speaker_label.text = title
	_dialog_panel.visible = true
	_field_render()

func _field_render() -> void:
	var lines: Array[String] = []
	for i in range(_field_list.size()):
		lines.append(("▶ " if i == _field_cursor else "   ") + str(_field_list[i].get("label", "")))
	_dialog_label.text = "\n".join(lines)

func _field_close(msg: String = "") -> void:
	var speaker := "Magic" if _field_mode.begins_with("MAGIC") else "Items"
	_field_mode = ""
	_dialog_active = false
	_dialog_panel.visible = false
	_update_camera_and_sprites()
	if msg != "":
		_show_dialog(speaker, [msg])

func _field_member_entries() -> Array:
	var gs := get_node_or_null("/root/GameState")
	var out: Array = []
	for i in range(gs.party.size()):
		var m: Dictionary = gs.party[i]
		out.append({"label": "%-5s HP %3d/%3d%s" % [str(m.get("name", "")), int(m.get("hp", 0)), int(m.get("hp_max", 0)), "" if gs.is_alive(m) else "  KO"], "value": i})
	return out

func _field_most_hurt() -> int:
	var gs := get_node_or_null("/root/GameState")
	var best := 0
	var best_missing := -1
	for i in range(gs.party.size()):
		var m: Dictionary = gs.party[i]
		var missing := int(m.get("hp_max", 0)) - int(m.get("hp", 0))
		if gs.is_alive(m) and missing > best_missing:
			best_missing = missing
			best = i
	return best

func _cmd_item() -> void:
	var gs := get_node_or_null("/root/GameState")
	if not gs or gs.inventory.is_empty():
		_show_dialog("Items", ["Your party carries no items yet."])
		return
	var entries: Array = []
	var seen := {}
	for it in gs.inventory:
		if not (it is Dictionary):
			continue
		var n := str(it.get("name", "Item"))
		if seen.has(n):
			continue
		seen[n] = true
		entries.append({"label": "%s x%d%s" % [n, _count_item(n), "" if n in FIELD_ITEMS else "  (gear)" if (gs.WEAPONS.has(n) or gs.ARMORS.has(n)) else "  (key)"], "value": n})
	_field_open("ITEM_PICK", "Items", entries)

func _cmd_magic() -> void:
	var gs := get_node_or_null("/root/GameState")
	var entries: Array = []
	for i in range(gs.party.size()):
		var m: Dictionary = gs.party[i]
		var spells: Array = m.get("spells", [])
		if spells.is_empty():
			continue
		entries.append({"label": "%-5s MP %d  %s" % [str(m.get("name", "")), int(m.get("mp", 0)), " ".join(spells)], "value": i})
	if entries.is_empty():
		_show_dialog("Magic", ["No one in the party knows any magic. Buy spells at the magic shops in Coneria."])
		return
	_field_open("MAGIC_CASTER", "Magic: who casts?", entries)

func _field_accept() -> void:
	var gs := get_node_or_null("/root/GameState")
	if _field_list.is_empty():
		_field_close()
		return
	var v = _field_list[_field_cursor].get("value")
	match _field_mode:
		"ITEM_PICK":
			var item := str(v)
			if item == "TENT" or item == "CABIN":
				if name != "WorldMap":
					_field_close("A %s can only be used on the world map." % item)
					return
				var amt := 30 if item == "TENT" else 60
				_remove_item(item)
				for m in gs.party:
					if gs.is_alive(m):
						m["hp"] = mini(int(m["hp_max"]), int(m["hp"]) + amt)
						if item == "CABIN":
							m["mp"] = m["mp_max"]
				gs.save_game(name, _hero_tile, "down")
				_field_close("The party rests. HP restored. Your journey has been recorded.")
			elif item == "HEAL Potion":
				_field_pick = item
				_field_open("ITEM_TARGET", "HEAL Potion: on whom?", _field_member_entries(), _field_most_hurt())
			else:
				var desc := ""
				for it in gs.inventory:
					if it is Dictionary and str(it.get("name", "")) == item:
						desc = str(it.get("desc", ""))
				_field_close("%s. %s" % [item, desc if desc != "" else "It can't be used here."])
		"ITEM_TARGET":
			var m: Dictionary = gs.party[int(v)]
			if not gs.is_alive(m):
				_field_close("%s has fallen. Visit the Clinic." % str(m.get("name", "")))
				return
			_remove_item(_field_pick)
			var before := int(m["hp"])
			m["hp"] = mini(int(m["hp_max"]), before + 30)
			_field_close("%s recovers %d HP." % [str(m.get("name", "")), int(m["hp"]) - before])
		"MAGIC_CASTER":
			_field_caster = int(v)
			var caster: Dictionary = gs.party[_field_caster]
			var entries: Array = []
			for sname in caster.get("spells", []):
				entries.append({"label": str(sname) + ("" if str(sname) in FIELD_SPELLS else "  (battle)"), "value": str(sname)})
			_field_open("MAGIC_SPELL", "%s casts:" % str(caster.get("name", "")), entries)
		"MAGIC_SPELL":
			var sname := str(v)
			var caster: Dictionary = gs.party[_field_caster]
			if not (sname in FIELD_SPELLS):
				_field_close("%s can only be cast in battle." % sname)
			elif not gs.is_alive(caster):
				_field_close("%s has fallen and can't cast." % str(caster.get("name", "")))
			elif int(caster.get("mp", 0)) <= 0:
				_field_close("%s has no MP left. Rest at the Inn." % str(caster.get("name", "")))
			else:
				_field_pick = sname
				_field_open("MAGIC_TARGET", "%s: on whom?" % sname, _field_member_entries(), _field_most_hurt())
		"MAGIC_TARGET":
			var caster: Dictionary = gs.party[_field_caster]
			var m: Dictionary = gs.party[int(v)]
			if not gs.is_alive(m):
				_field_close("CURE can't revive %s." % str(m.get("name", "")))
				return
			var eff := int(gs.get_spell(_field_pick).get("effectivity", 16))
			caster["mp"] = int(caster["mp"]) - 1
			var before := int(m["hp"])
			m["hp"] = mini(int(m["hp_max"]), before + randi_range(eff, eff * 2))
			_field_close("%s casts CURE. %s recovers %d HP." % [str(caster.get("name", "")), str(m.get("name", "")), int(m["hp"]) - before])

func _handle_field_input(event: InputEvent) -> void:
	var n := _field_list.size()
	if n > 0 and (event.is_action_pressed("move_up") or event.is_action_pressed("ui_up")):
		_field_cursor = (_field_cursor - 1 + n) % n
		_field_render()
	elif n > 0 and (event.is_action_pressed("move_down") or event.is_action_pressed("ui_down")):
		_field_cursor = (_field_cursor + 1) % n
		_field_render()
	elif event.is_action_pressed("ui_accept"):
		_field_accept()
	elif event.is_action_pressed("ui_cancel") or event.is_action_pressed("cmd_menu"):
		_field_close()

func _cmd_warp() -> void:
	if name == "Coneria":
		get_tree().change_scene_to_file.call_deferred("res://scenes/ConeriaCastle2F.tscn")
	elif name == "ConeriaCastle2F":
		get_tree().change_scene_to_file.call_deferred("res://scenes/TempleOfFiends.tscn")
	else:
		get_tree().change_scene_to_file.call_deferred("res://scenes/Coneria.tscn")

func _has_item(item_name: String) -> bool:
	var gs := get_node_or_null("/root/GameState")
	if not gs:
		return false
	for it in gs.inventory:
		if it is Dictionary and str(it.get("name", "")).to_lower() == item_name.to_lower():
			return true
	return false

func _show_dialog(speaker: String, pages: Array, on_done: Callable = Callable()) -> void:
	_dialog_pages.clear()
	for p in pages:
		_dialog_pages.append(str(p))
	_current_page = 0
	_dialog_active = true
	_dialog_on_done = on_done
	_speaker_label.text = speaker
	_dialog_label.text = _dialog_pages[0] if not _dialog_pages.is_empty() else ""
	_dialog_panel.visible = true

func _advance_dialog() -> void:
	_current_page += 1
	if _current_page < _dialog_pages.size():
		_dialog_label.text = _dialog_pages[_current_page]
	else:
		_dialog_active = false
		_dialog_panel.visible = false
		if _dialog_on_done.is_valid():
			var cb := _dialog_on_done
			_dialog_on_done = Callable()
			cb.call()

# ── Turn-Based NES Battle Engine ──────────────────────────────────────────────
# Party members queue FIGHT / MAGIC / ITEM / RUN, then the round resolves one
# action per ENTER press in agility order, as in the NES original.
const BTL_COMMANDS := ["FIGHT", "MAGIC", "ITEM", "RUN"]
const BTL_MENU_PHASES := ["PLAYER_MENU", "SPELL", "ITEM", "TARGET_ENEMY", "TARGET_ALLY"]
const BTL_END_PHASES := ["VICTORY", "DEFEAT", "ESCAPED"]
const TEMPLE_ENCOUNTERS := ["BONE (2-4)", "ZOMBIE (1-3)", "GrIMP (2-3)", "CREEP (1-2)", "SPIDER (1-2), WOLF (1-2)", "BONE (1-2), ZOMBIE (1-2)"]
const ENCOUNTER_ODDS := 24
const ENCOUNTER_GRACE_STEPS := 8

func _start_battle(enemy_name: String, override_data: Dictionary = {}, on_victory: Callable = Callable()) -> void:
	var gs := get_node_or_null("/root/GameState")
	var edata: Dictionary = override_data
	if edata.is_empty() and gs:
		edata = gs.get_enemy_by_name(enemy_name)
	if edata.is_empty():
		edata = {"name": enemy_name.to_upper(), "hp": 8, "attack": 4, "accuracy": 2, "defense": 4, "evade": 6, "xp": 6, "gold": 6}
	_start_battle_formation([edata], on_victory)

func _start_formation_from_summary(summary: String, on_victory: Callable = Callable()) -> void:
	var gs := get_node_or_null("/root/GameState")
	var list: Array = []
	for part in summary.split(","):
		var p := str(part).strip_edges()
		if p == "":
			continue
		var nm := p
		var lo := 1
		var hi := 1
		var paren := p.find("(")
		if paren >= 0:
			nm = p.substr(0, paren).strip_edges()
			var bits := p.substr(paren + 1).replace(")", "").strip_edges().split("-")
			lo = int(bits[0])
			hi = int(bits[bits.size() - 1])
		var cnt := randi_range(lo, hi)
		for _i in range(cnt):
			if list.size() < 4 and gs:
				list.append(gs.get_enemy_by_name(nm))
	if list.is_empty() and gs:
		list.append(gs.get_enemy_by_name("IMP"))
	_start_battle_formation(list, on_victory)

func _enemy_slug(enemy_name: String) -> String:
	return enemy_name.to_lower().replace(" ", "").replace(".", "")

func _start_battle_formation(enemy_list: Array, on_victory: Callable = Callable()) -> void:
	_btl_sync_visuals()
	for e in _btl_enemies:
		if is_instance_valid(e["sprite"]):
			e["sprite"].queue_free()
	_btl_enemies.clear()
	var n: int = max(1, enemy_list.size())
	var cols: int = 1 if n == 1 else (2 if n <= 4 else 3)
	var rows: int = int(ceil(float(n) / float(cols)))
	var sz: float = 112.0 if n == 1 else (82.0 if n <= 4 else 64.0)
	var floor_x := 14.0
	var floor_y := 68.0
	var floor_w := 228.0
	var floor_h := 208.0
	var cell_w := floor_w / float(cols)
	var cell_h := floor_h / float(rows)
	_btl_is_boss = false
	for i in range(enemy_list.size()):
		var ed: Dictionary = enemy_list[i]
		var nm := str(ed.get("name", "IMP"))
		if nm.to_upper() == "GARLAND":
			_btl_is_boss = true
		var spr := TextureRect.new()
		spr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		spr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		spr.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		spr.size = Vector2(sz, sz)
		spr.pivot_offset = spr.size / 2.0
		var col := i % cols
		var row := int(i / cols)
		spr.position = Vector2(
			floor_x + col * cell_w + (cell_w - sz) * 0.5,
			floor_y + row * cell_h + (cell_h - sz) * 0.5
		)
		var tex := _load_png_tex("res://assets/sprites/enemies/%s.png" % _enemy_slug(nm))
		if tex == null:
			tex = _load_png_tex("res://assets/sprites/enemies/imp.png")
		spr.texture = tex
		_btl_backdrop.add_child(spr)
		_btl_enemies.append({"data": ed, "name": nm, "hp": int(ed.get("hp", 8)), "max_hp": int(ed.get("hp", 8)), "sprite": spr, "home": spr.position, "sleep": 0, "evade_mod": 0})
	_btl_build_party_sprites()
	_btl_audio_start()
	_battle_on_victory = on_victory
	_battle_active = true
	_battle_panel.visible = true
	_btl_fog.clear()
	_btl_evade_bonus.clear()
	_btl_round.clear()
	_btl_actions.clear()
	_btl_pages.clear()
	_btl_pending = {}
	_menu_open = false
	_menu_panel.visible = false
	_begin_party_input("%s appeared!" % _btl_formation_text())

func _btl_formation_text() -> String:
	var counts := {}
	var order: Array = []
	for e in _btl_enemies:
		if int(e["hp"]) <= 0:
			continue
		var nm := str(e["name"])
		if not counts.has(nm):
			counts[nm] = 0
			order.append(nm)
		counts[nm] = int(counts[nm]) + 1
	var parts: Array[String] = []
	for nm in order:
		parts.append(nm if int(counts[nm]) == 1 else "%s x%d" % [nm, int(counts[nm])])
	return "  ".join(parts)

func _btl_living_enemies() -> Array:
	var out: Array = []
	for i in range(_btl_enemies.size()):
		if int(_btl_enemies[i]["hp"]) > 0:
			out.append(i)
	return out

func _btl_retarget(ti: int) -> int:
	if ti >= 0 and ti < _btl_enemies.size() and int(_btl_enemies[ti]["hp"]) > 0:
		return ti
	var alive := _btl_living_enemies()
	return int(alive[0]) if not alive.is_empty() else -1

func _btl_lowest_ally() -> int:
	var gs := get_node_or_null("/root/GameState")
	var best := -1
	var best_frac := 2.0
	if gs:
		for i in range(gs.party.size()):
			var m: Dictionary = gs.party[i]
			if not gs.is_alive(m):
				continue
			var frac := float(m.get("hp", 0)) / maxf(1.0, float(m.get("hp_max", 1)))
			if frac < best_frac:
				best_frac = frac
				best = i
	return best

func _btl_ally_frac(i: int) -> float:
	var gs := get_node_or_null("/root/GameState")
	if not gs or i < 0 or i >= gs.party.size():
		return 1.0
	var m: Dictionary = gs.party[i]
	return float(m.get("hp", 0)) / max(1.0, float(m.get("hp_max", 1)))

func _sync_primary_enemy() -> void:
	if _btl_enemies.is_empty():
		return
	var idx := _btl_retarget(-1)
	if idx < 0:
		idx = 0
	var e: Dictionary = _btl_enemies[idx]
	_battle_enemy = e["data"]
	_battle_enemy_hp = max(0, int(e["hp"]))
	_battle_enemy_max_hp = int(e["max_hp"])
	_battle_enemy_sprite = e["sprite"]

func _begin_party_input(msg: String = "") -> void:
	_btl_actions.clear()
	_btl_actor = -1
	_btl_advance_actor(msg)

func _btl_advance_actor(msg: String = "") -> void:
	var gs := get_node_or_null("/root/GameState")
	var i := _btl_actor + 1
	while gs and i < gs.party.size() and not gs.is_alive(gs.party[i]):
		i += 1
	if not gs or i >= gs.party.size():
		_btl_execute_round()
		return
	_btl_actor = i
	_battle_phase = "PLAYER_MENU"
	_battle_cursor = 0
	_refresh_battle_ui(msg if msg != "" else "%s: command?" % str(gs.party[i].get("name", "")))

func _btl_prev_actor() -> void:
	if _btl_actions.is_empty():
		return
	var last: Dictionary = _btl_actions.pop_back()
	_btl_actor = int(last["actor"])
	_battle_phase = "PLAYER_MENU"
	_battle_cursor = 0
	_refresh_battle_ui("")

func _btl_queue(action: Dictionary) -> void:
	var a := action.duplicate()
	a["actor"] = _btl_actor
	_btl_actions.append(a)
	_btl_pending = {}
	_btl_advance_actor()

func _btl_back_to_menu(msg: String = "") -> void:
	_battle_phase = "PLAYER_MENU"
	_btl_pending = {}
	_refresh_battle_ui(msg)

func _btl_open_enemy_target() -> void:
	var alive := _btl_living_enemies()
	if alive.size() <= 1:
		_btl_pending["target"] = int(alive[0]) if not alive.is_empty() else -1
		_btl_queue(_btl_pending)
		return
	_battle_phase = "TARGET_ENEMY"
	_btl_target_cursor = int(alive[0])
	_refresh_battle_ui("Which enemy?")

func _btl_open_ally_target() -> void:
	_battle_phase = "TARGET_ALLY"
	_btl_target_cursor = _btl_lowest_ally()
	_refresh_battle_ui("On whom?")

func _btl_choose_command(idx: int) -> void:
	var gs := get_node_or_null("/root/GameState")
	if not gs:
		return
	var m: Dictionary = gs.party[_btl_actor]
	_btl_sfx("menu_select")
	match BTL_COMMANDS[idx]:
		"FIGHT":
			_btl_pending = {"type": "fight"}
			_btl_open_enemy_target()
		"MAGIC":
			var spells: Array = m.get("spells", [])
			if spells.is_empty():
				_btl_back_to_menu("%s knows no magic." % str(m.get("name", "")))
				return
			if int(m.get("mp", 0)) <= 0:
				_btl_back_to_menu("%s has no MP left." % str(m.get("name", "")))
				return
			_btl_list = spells.duplicate()
			_btl_list_cursor = 0
			_battle_phase = "SPELL"
			_refresh_battle_ui("")
		"ITEM":
			if _count_item("HEAL Potion") <= 0:
				_btl_back_to_menu("No usable items.")
				return
			_btl_list = ["HEAL Potion"]
			_btl_list_cursor = 0
			_battle_phase = "ITEM"
			_refresh_battle_ui("")
		"RUN":
			_btl_queue({"type": "run"})

func _btl_choose_spell(spell: String) -> void:
	_btl_pending = {"type": "spell", "spell": spell}
	match spell:
		"FIRE", "LIT", "LOCK":
			_btl_open_enemy_target()
		"CURE", "FOG":
			_btl_open_ally_target()
		_:
			_btl_queue(_btl_pending)

func _btl_step_target(delta: int) -> void:
	var alive := _btl_living_enemies()
	if alive.is_empty():
		return
	var pos := alive.find(_btl_target_cursor)
	pos = (max(0, pos) + delta + alive.size()) % alive.size()
	_btl_target_cursor = int(alive[pos])

func _btl_step_ally(delta: int) -> void:
	var gs := get_node_or_null("/root/GameState")
	if not gs:
		return
	var n: int = gs.party.size()
	var i := _btl_target_cursor
	for _k in range(n):
		i = (i + delta + n) % n
		if gs.is_alive(gs.party[i]):
			_btl_target_cursor = i
			return

func _handle_battle_input(event: InputEvent) -> void:
	var up := event.is_action_pressed("move_up") or event.is_action_pressed("ui_up")
	var down := event.is_action_pressed("move_down") or event.is_action_pressed("ui_down")
	var left := event.is_action_pressed("move_left") or event.is_action_pressed("ui_left")
	var right := event.is_action_pressed("move_right") or event.is_action_pressed("ui_right")
	var accept := event.is_action_pressed("ui_accept")
	var cancel := event.is_action_pressed("ui_cancel")
	if not (up or down or left or right or accept or cancel):
		return
	match _battle_phase:
		"PLAYER_MENU":
			if accept:
				_btl_choose_command(_battle_cursor)
			elif cancel:
				_btl_prev_actor()
			else:
				if up or down:
					_battle_cursor = (_battle_cursor + 2) % 4
				else:
					_battle_cursor = _battle_cursor ^ 1
				_refresh_battle_ui(_battle_msg_label.text)
		"SPELL", "ITEM":
			if accept:
				var choice := str(_btl_list[_btl_list_cursor])
				if _battle_phase == "SPELL":
					_btl_choose_spell(choice)
				else:
					_btl_pending = {"type": "item", "item": choice}
					_btl_open_ally_target()
			elif cancel:
				_btl_back_to_menu()
			else:
				var d := -1 if (up or left) else 1
				_btl_list_cursor = (_btl_list_cursor + d + _btl_list.size()) % _btl_list.size()
				_refresh_battle_ui("")
		"TARGET_ENEMY":
			if accept:
				_btl_pending["target"] = _btl_target_cursor
				_btl_queue(_btl_pending)
			elif cancel:
				_btl_back_to_menu()
			else:
				_btl_step_target(-1 if (up or left) else 1)
				_refresh_battle_ui("Which enemy?")
		"TARGET_ALLY":
			if accept:
				_btl_pending["target"] = _btl_target_cursor
				_btl_queue(_btl_pending)
			elif cancel:
				_btl_back_to_menu()
			else:
				_btl_step_ally(-1 if (up or left) else 1)
				_refresh_battle_ui("On whom?")
		"MESSAGES":
			if accept or cancel:
				_btl_step()
		_:
			if accept or cancel:
				_btl_next_end_page()

# Public: one sensible input for automated play (PlayGameBrain, e2e tests).
func battle_auto_command() -> void:
	if not _battle_active:
		return
	if _battle_phase in BTL_MENU_PHASES:
		_battle_phase = "PLAYER_MENU"
		_btl_auto_choose()
	elif _battle_phase == "MESSAGES":
		_btl_step()
	else:
		_btl_next_end_page()

func _btl_auto_choose() -> void:
	var gs := get_node_or_null("/root/GameState")
	if not gs or _btl_actor < 0:
		return
	var m: Dictionary = gs.party[_btl_actor]
	var spells: Array = m.get("spells", [])
	var mp := int(m.get("mp", 0))
	var low := _btl_lowest_ally()
	var low_frac := _btl_ally_frac(low)
	if mp > 0 and "CURE" in spells and low >= 0 and low_frac < 0.45:
		_btl_queue({"type": "spell", "spell": "CURE", "target": low})
		return
	if low >= 0 and low_frac < 0.3 and _count_item("HEAL Potion") > 0 and not ("CURE" in spells and mp > 0):
		_btl_queue({"type": "item", "item": "HEAL Potion", "target": low})
		return
	if mp > 0 and "HARM" in spells and _btl_has_living_undead():
		_btl_queue({"type": "spell", "spell": "HARM"})
		return
	var tgt := _btl_auto_target()
	var total_hp := 0
	for i in _btl_living_enemies():
		total_hp += int(_btl_enemies[i]["hp"])
	if mp > 0 and (_btl_is_boss or total_hp > 40):
		for sp in ["FIRE", "LIT"]:
			if sp in spells:
				_btl_queue({"type": "spell", "spell": sp, "target": tgt})
				return
	_btl_queue({"type": "fight", "target": tgt})

func _btl_auto_target() -> int:
	var best := -1
	for i in _btl_living_enemies():
		var e: Dictionary = _btl_enemies[i]
		if str(e["name"]).to_upper() == "GARLAND":
			return i
		if best < 0 or int(e["hp"]) < int(_btl_enemies[best]["hp"]):
			best = i
	return best

func _btl_has_living_undead() -> bool:
	for i in _btl_living_enemies():
		if "Undead" in (_btl_enemies[i]["data"].get("categories", []) as Array):
			return true
	return false

func _btl_execute_round() -> void:
	var gs := get_node_or_null("/root/GameState")
	var order: Array = []
	for a in _btl_actions:
		var m: Dictionary = gs.party[int(a["actor"])]
		a["side"] = "party"
		a["init"] = int(m.get("agi", 5)) + randi() % 50
		order.append(a)
	for i in _btl_living_enemies():
		var ed: Dictionary = _btl_enemies[i]["data"]
		order.append({"side": "enemy", "enemy": i, "init": int(ed.get("agility", 6)) + randi() % 50})
	order.sort_custom(func(x, y): return int(x["init"]) > int(y["init"]))
	_btl_round = order
	_btl_actions.clear()
	_btl_actor = -1
	_battle_phase = "MESSAGES"
	_btl_step()

func _btl_step() -> void:
	if _btl_check_end():
		return
	while not _btl_round.is_empty():
		var act: Dictionary = _btl_round.pop_front()
		var enemy_side := str(act.get("side", "")) == "enemy"
		_btl_fx = {"side": "enemy" if enemy_side else "party", "actor": int(act.get("enemy", -1)) if enemy_side else int(act.get("actor", -1)),
			"kind": "fight" if enemy_side else str(act.get("type", "")), "spell": str(act.get("spell", "")), "hits": []}
		var msg := _btl_resolve(act)
		if msg != "":
			_refresh_battle_ui(msg)
			_btl_play_fx()
			return
	_btl_fx = {}
	if not _btl_check_end():
		_begin_party_input()

func _btl_check_end() -> bool:
	if _battle_phase in BTL_END_PHASES:
		return true
	var gs := get_node_or_null("/root/GameState")
	if _btl_living_enemies().is_empty():
		_btl_victory()
		return true
	if gs and gs.party_wiped():
		_btl_pages.clear()
		_battle_phase = "DEFEAT"
		_refresh_battle_ui("The LIGHT WARRIORS have fallen...")
		_btl_sync_visuals()
		_btl_end_music("battle_defeat", BTL_DEFEAT_MUSIC, 1.2)
		return true
	return false

func _btl_resolve(act: Dictionary) -> String:
	var gs := get_node_or_null("/root/GameState")
	if str(act.get("side", "")) == "enemy":
		return _btl_enemy_turn(int(act["enemy"]))
	var m: Dictionary = gs.party[int(act["actor"])]
	if not gs.is_alive(m):
		return ""
	var who := str(m.get("name", ""))
	match str(act.get("type", "")):
		"fight":
			var ti := _btl_retarget(int(act.get("target", -1)))
			if ti < 0:
				return ""
			return _btl_party_attack(m, ti)
		"spell":
			return _btl_cast(m, act)
		"item":
			return _btl_use_item(m, act)
		"run":
			if _btl_is_boss:
				return "%s tries to run...\nThere is no escape!" % who
			if randi() % 100 < 45 + int(m.get("luck", 5)) * 2:
				_battle_phase = "ESCAPED"
				_btl_round.clear()
				_btl_pages.clear()
				return "%s finds an opening.\nThe party escaped!" % who
			return "%s tries to run...\nCouldn't escape!" % who
	return ""

func _btl_kill_enemy(ti: int) -> String:
	var e: Dictionary = _btl_enemies[ti]
	e["hp"] = 0
	_btl_fx_hit("enemy", ti, "death")
	return "\n%s was slain!" % str(e["name"])

func _btl_party_attack(m: Dictionary, ti: int) -> String:
	var gs := get_node_or_null("/root/GameState")
	var e: Dictionary = _btl_enemies[ti]
	var ed: Dictionary = e["data"]
	var acc := int(m.get("accuracy", 10))
	var atk := int(m.get("attack", 5))
	var hits_max: int = 1 + int(acc / 32)
	if gs.base_class(str(m.get("class", ""))) == "Black Belt" and str(m.get("weapon", "")) == "":
		hits_max *= 2
	var evade: int = max(0, int(ed.get("evade", 6)) + int(e["evade_mod"]))
	var def_v := int(ed.get("defense", 0))
	var chance := 168 + acc - evade + (40 if int(e["sleep"]) > 0 else 0)
	var hits := 0
	var dmg := 0
	for _h in range(hits_max):
		if randi() % 200 < chance:
			hits += 1
			dmg += max(1, randi_range(atk, atk * 2) - def_v)
	var txt := "%s attacks %s.\n" % [str(m.get("name", "")), str(e["name"])]
	if hits == 0:
		_btl_fx_hit("enemy", ti, "miss")
		return txt + "Missed!"
	e["hp"] = int(e["hp"]) - dmg
	_btl_fx_hit("enemy", ti, "dmg", dmg)
	txt += "%s%d damage." % [("%d hits! " % hits) if hits > 1 else "", dmg]
	if int(e["hp"]) <= 0:
		txt += _btl_kill_enemy(ti)
	return txt

func _btl_pick_party_target() -> int:
	var gs := get_node_or_null("/root/GameState")
	var weights := [4, 2, 1, 1]
	var pool: Array = []
	var total := 0
	for i in range(gs.party.size()):
		if gs.is_alive(gs.party[i]):
			var w: int = weights[min(i, 3)]
			pool.append([i, w])
			total += w
	if pool.is_empty():
		return -1
	var r := randi() % total
	for p in pool:
		r -= int(p[1])
		if r < 0:
			return int(p[0])
	return int(pool[0][0])

func _btl_enemy_turn(ei: int) -> String:
	var gs := get_node_or_null("/root/GameState")
	var e: Dictionary = _btl_enemies[ei]
	if int(e["hp"]) <= 0:
		return ""
	var ename := str(e["name"])
	if int(e["sleep"]) > 0:
		e["sleep"] = int(e["sleep"]) - 1
		_btl_fx["kind"] = "asleep"
		return ("%s is asleep." % ename) if int(e["sleep"]) > 0 else ("%s woke up!" % ename)
	var ti := _btl_pick_party_target()
	if ti < 0:
		return ""
	var m: Dictionary = gs.party[ti]
	var ed: Dictionary = e["data"]
	var acc := int(ed.get("accuracy", 2))
	var atk := int(ed.get("attack", 4))
	var hits_max: int = max(1, int(ed.get("hits", 1)))
	var evade := int(m.get("evade", 50)) + int(_btl_evade_bonus.get(ti, 0))
	var def_v := int(m.get("defense", 0)) + int(_btl_fog.get(ti, 0))
	var chance := 168 + acc - evade
	var hits := 0
	var dmg := 0
	for _h in range(hits_max):
		if randi() % 200 < chance:
			hits += 1
			dmg += max(1, randi_range(atk, atk * 2) - def_v)
	var txt := "%s attacks %s.\n" % [ename, str(m.get("name", ""))]
	if hits == 0:
		_btl_fx_hit("party", ti, "miss")
		return txt + "Missed!"
	m["hp"] = max(0, int(m.get("hp", 0)) - dmg)
	_btl_fx_hit("party", ti, "dmg", dmg)
	txt += "%s%d damage." % [("%d hits! " % hits) if hits > 1 else "", dmg]
	if int(m["hp"]) <= 0:
		txt += "\n%s has fallen!" % str(m.get("name", ""))
	return txt

func _btl_ally_or_lowest(ti: int) -> int:
	var gs := get_node_or_null("/root/GameState")
	if ti >= 0 and ti < gs.party.size() and gs.is_alive(gs.party[ti]):
		return ti
	return _btl_lowest_ally()

func _btl_cast(m: Dictionary, act: Dictionary) -> String:
	var gs := get_node_or_null("/root/GameState")
	var spell := str(act.get("spell", ""))
	var who := str(m.get("name", ""))
	if int(m.get("mp", 0)) <= 0:
		_btl_fx["kind"] = "fizzle"
		return "%s tries to cast %s...\nNo MP left!" % [who, spell]
	m["mp"] = int(m.get("mp", 0)) - 1
	var sp: Dictionary = gs.get_spell(spell)
	var eff := int(sp.get("effectivity", 10))
	var head := "%s casts %s.\n" % [who, spell]
	match spell:
		"CURE":
			var ti := _btl_ally_or_lowest(int(act.get("target", -1)))
			if ti < 0:
				return head + "No effect."
			var t: Dictionary = gs.party[ti]
			var amt := randi_range(eff, eff * 2)
			t["hp"] = min(int(t.get("hp_max", 1)), int(t.get("hp", 0)) + amt)
			_btl_fx_hit("party", ti, "heal", amt)
			return head + "%s recovers %d HP." % [str(t.get("name", "")), amt]
		"FOG":
			var ti := _btl_ally_or_lowest(int(act.get("target", -1)))
			if ti < 0:
				return head + "No effect."
			_btl_fog[ti] = int(_btl_fog.get(ti, 0)) + eff
			_btl_fx_hit("party", ti, "buff")
			return head + "%s is shrouded in fog.\nDefense up!" % str(gs.party[ti].get("name", ""))
		"RUSE":
			var ai := int(act["actor"])
			_btl_evade_bonus[ai] = int(_btl_evade_bonus.get(ai, 0)) + eff
			_btl_fx_hit("party", ai, "buff")
			return head + "%s's image blurs.\nEvasion up!" % who
		"FIRE", "LIT":
			var ei := _btl_retarget(int(act.get("target", -1)))
			if ei < 0:
				return head + "No effect."
			var e: Dictionary = _btl_enemies[ei]
			var ed: Dictionary = e["data"]
			var dmg := randi_range(eff, eff * 2)
			if spell == "FIRE" and "Fire" in (ed.get("weaknesses", []) as Array):
				dmg = int(dmg * 1.5)
			if randi() % 200 >= 148 + int(sp.get("accuracy", 24)) - int(ed.get("magicDefense", 16)):
				dmg = int(dmg / 2)
			e["hp"] = int(e["hp"]) - dmg
			_btl_fx_hit("enemy", ei, "dmg", dmg)
			var txt := head + "%s takes %d damage." % [str(e["name"]), dmg]
			if int(e["hp"]) <= 0:
				txt += _btl_kill_enemy(ei)
			return txt
		"HARM":
			var lines: Array[String] = []
			for i in _btl_living_enemies():
				var e: Dictionary = _btl_enemies[i]
				if not ("Undead" in (e["data"].get("categories", []) as Array)):
					continue
				var dmg := randi_range(eff, eff * 2)
				e["hp"] = int(e["hp"]) - dmg
				_btl_fx_hit("enemy", i, "dmg", dmg)
				var line := "%s takes %d." % [str(e["name"]), dmg]
				if int(e["hp"]) <= 0:
					_btl_kill_enemy(i)
					line = "%s takes %d and crumbles." % [str(e["name"]), dmg]
				lines.append(line)
			if lines.is_empty():
				return head + "No effect."
			return head + "  ".join(lines)
		"SLEP":
			var slept: Array[String] = []
			for i in _btl_living_enemies():
				var e: Dictionary = _btl_enemies[i]
				if randi() % 100 < max(10, 80 - int(e["data"].get("magicDefense", 16))):
					e["sleep"] = randi_range(1, 3)
					_btl_fx_hit("enemy", i, "sleep")
					slept.append(str(e["name"]))
			if slept.is_empty():
				return head + "Ineffective."
			return head + "%s fell asleep." % ", ".join(slept)
		"LOCK":
			var ei := _btl_retarget(int(act.get("target", -1)))
			if ei < 0:
				return head + "No effect."
			_btl_enemies[ei]["evade_mod"] = int(_btl_enemies[ei]["evade_mod"]) - eff
			_btl_fx_hit("enemy", ei, "buff")
			return head + "%s is easier to hit." % str(_btl_enemies[ei]["name"])
	return head + "Nothing happens."

func _btl_use_item(m: Dictionary, act: Dictionary) -> String:
	var gs := get_node_or_null("/root/GameState")
	var item := str(act.get("item", ""))
	var who := str(m.get("name", ""))
	if not _remove_item(item):
		return "%s reaches for a %s...\nNone left!" % [who, item]
	var ti := _btl_ally_or_lowest(int(act.get("target", -1)))
	if ti < 0:
		return "%s uses %s.\nNo effect." % [who, item]
	var t: Dictionary = gs.party[ti]
	t["hp"] = min(int(t.get("hp_max", 1)), int(t.get("hp", 0)) + 30)
	_btl_fx_hit("party", ti, "heal", 30)
	return "%s uses %s.\n%s recovers 30 HP." % [who, item, str(t.get("name", ""))]

func _btl_victory() -> void:
	var gs := get_node_or_null("/root/GameState")
	var xp := 0
	var gp := 0
	for e in _btl_enemies:
		xp += int(e["data"].get("xp", 0))
		gp += int(e["data"].get("gold", 0))
	var living: int = max(1, gs.living_members().size())
	var each: int = max(1, int(ceil(float(xp) / living)))
	gs.gold += gp
	gs.battles_won += 1
	_btl_pages.clear()
	for msg in gs.gain_exp(each):
		_btl_pages.append(str(msg))
	_battle_phase = "VICTORY"
	_refresh_battle_ui("All enemies defeated!\nEach survivor gains %d EXP.  Found %d G." % [each, gp])
	_btl_victory_fx()

func _btl_next_end_page() -> void:
	if not _btl_pages.is_empty():
		_refresh_battle_ui(str(_btl_pages.pop_front()))
		return
	match _battle_phase:
		"VICTORY":
			_btl_close(true)
		"ESCAPED":
			_btl_close(false)
		"DEFEAT":
			_btl_game_over()

func _btl_close(call_cb: bool) -> void:
	_battle_active = false
	_battle_phase = "INACTIVE"
	_btl_sync_visuals()
	_btl_audio_end()
	_battle_panel.visible = false
	_steps_since_battle = 0
	_update_camera_and_sprites()
	var cb := _battle_on_victory
	_battle_on_victory = Callable()
	if call_cb and cb.is_valid():
		cb.call()

func _btl_game_over() -> void:
	var gs := get_node_or_null("/root/GameState")
	_battle_active = false
	_battle_phase = "INACTIVE"
	_btl_sync_visuals()
	if _btl_music:
		_btl_music.stop()
	_battle_panel.visible = false
	_battle_on_victory = Callable()
	if not gs:
		return
	var deaths_total := int(gs.deaths) + 1
	gs.deaths = deaths_total
	if gs.has_save():
		var scene := str(gs.load_game())
		if scene != "":
			gs.deaths = deaths_total
			get_tree().change_scene_to_file.call_deferred("res://scenes/%s.tscn" % scene)
			return
	gs.restore_party(true)
	gs.gold = int(gs.gold / 2)
	gs.spawn_tile = Vector2i(11, 19)
	gs.spawn_facing = "down"
	get_tree().change_scene_to_file.call_deferred("res://scenes/Coneria.tscn")

func _btl_build_party_sprites() -> void:
	for s in _btl_party_sprites:
		if is_instance_valid(s):
			s.queue_free()
	_btl_party_sprites.clear()
	_btl_party_home.clear()
	var gs := get_node_or_null("/root/GameState")
	if not gs:
		return
	for i in range(gs.party.size()):
		var spr := TextureRect.new()
		spr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		spr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		spr.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		spr.size = Vector2(46, 46)
		spr.pivot_offset = spr.size / 2.0
		var slug := str(gs.party[i].get("sprite_slug", str(gs.party[i].get("class", "fighter")).to_lower().replace(" ", "_")))
		var tex := _load_png_tex("res://assets/sprites/classes/%s_battle.png" % slug)
		if tex == null:
			tex = _load_png_tex("res://assets/sprites/classes/fighter_battle.png")
		spr.texture = tex
		var home := Vector2(56, 68 + i * 52)
		spr.position = home
		_btl_party_arena.add_child(spr)
		_btl_party_sprites.append(spr)
		_btl_party_home.append(home)

func _btl_stop_fx() -> void:
	if _btl_tween and _btl_tween.is_valid():
		_btl_tween.kill()
	_btl_tween = null
	for n in _btl_fx_nodes:
		if is_instance_valid(n):
			n.queue_free()
	_btl_fx_nodes.clear()
	if _btl_flash:
		_btl_flash.color.a = 0.0

# Puts every battle sprite back in its resting pose for the current battle state.
func _btl_sync_visuals(keep_dying: Array = []) -> void:
	_btl_stop_fx()
	for i in range(_btl_enemies.size()):
		var e: Dictionary = _btl_enemies[i]
		var spr = e["sprite"]
		if not is_instance_valid(spr):
			continue
		spr.position = e.get("home", spr.position)
		spr.modulate = Color(0.7, 0.8, 1.25) if int(e["sleep"]) > 0 else Color.WHITE
		spr.visible = int(e["hp"]) > 0 or i in keep_dying
	var gs := get_node_or_null("/root/GameState")
	if not gs:
		return
	var in_menu := _battle_phase in BTL_MENU_PHASES
	for i in range(_btl_party_sprites.size()):
		var spr := _btl_party_sprites[i]
		if not is_instance_valid(spr) or i >= gs.party.size():
			continue
		var alive: bool = gs.is_alive(gs.party[i])
		var home := _btl_party_home[i]
		if alive and in_menu and i == _btl_actor:
			home.x -= 18
		spr.position = home
		spr.rotation = 0.0 if alive else -PI / 2.0
		spr.modulate = Color.WHITE if alive else Color(0.55, 0.55, 0.6)
		spr.visible = true

func _btl_fx_hit(side: String, idx: int, kind: String, amount: int = 0) -> void:
	if not _btl_fx.has("hits"):
		_btl_fx["hits"] = []
	_btl_fx["hits"].append({"side": side, "idx": idx, "kind": kind, "amount": amount})

func _btl_fx_node(side: String, idx: int) -> Control:
	if side == "party" and idx >= 0 and idx < _btl_party_sprites.size():
		return _btl_party_sprites[idx]
	if side == "enemy" and idx >= 0 and idx < _btl_enemies.size() and is_instance_valid(_btl_enemies[idx]["sprite"]):
		return _btl_enemies[idx]["sprite"]
	return null

func _btl_fx_home(side: String, idx: int) -> Vector2:
	if side == "party":
		return _btl_party_home[idx]
	return _btl_enemies[idx].get("home", _btl_enemies[idx]["sprite"].position)

func _btl_impact_sfx(fx: Dictionary) -> String:
	var kinds: Array = []
	for h in fx["hits"]:
		kinds.append(str(h["kind"]))
	match str(fx["kind"]):
		"fight":
			if str(fx["side"]) == "enemy":
				return "party_hurt" if "dmg" in kinds else "sword_miss"
			return "sword_hit" if "dmg" in kinds else "sword_miss"
		"spell":
			match str(fx["spell"]):
				"FIRE": return "spell_fire"
				"LIT": return "spell_lit"
				"CURE": return "spell_cure"
				"SLEP": return "spell_sleep"
				"HARM": return "spell_harm"
			return "spell_buff"
		"item":
			return "spell_cure"
		"fizzle", "run":
			return "sword_miss"
	return ""

# Plays the animation for the action just resolved: the actor steps out, the targets
# react with a shake, a tint and a floating number, and the slain fade away.
func _btl_play_fx() -> void:
	var fx := _btl_fx
	_btl_fx = {}
	if fx.is_empty():
		return
	var hits: Array = fx.get("hits", [])
	var dying: Array = []
	for h in hits:
		if str(h["kind"]) == "death":
			dying.append(int(h["idx"]))
	_btl_sync_visuals(dying)
	var side := str(fx["side"])
	var actor := int(fx["actor"])
	var kind := str(fx["kind"])
	var spell := str(fx["spell"])
	if kind == "asleep":
		hits = [{"side": "enemy", "idx": actor, "kind": "sleep", "amount": 0}]
	var tw := create_tween().set_parallel(true)
	_btl_tween = tw
	var col: Color = BTL_SPELL_COLORS.get(spell if kind == "spell" else "ITEM", Color.WHITE)
	var magic := kind in ["spell", "item"]
	var actor_node := _btl_fx_node(side, actor)
	if kind == "run" and _battle_phase == "ESCAPED":
		_btl_sfx("battle_escape")
		for i in range(_btl_party_sprites.size()):
			var ps := _btl_party_sprites[i]
			tw.tween_property(ps, "position:x", _btl_party_home[i].x + 110, 0.45).set_delay(0.05 * i)
			tw.tween_property(ps, "modulate:a", 0.0, 0.45).set_delay(0.05 * i)
		return
	if actor_node and kind != "asleep":
		var home := _btl_fx_home(side, actor)
		tw.tween_property(actor_node, "position", home + (Vector2(-22, 0) if side == "party" else Vector2(14, 0)), 0.1)
		tw.tween_property(actor_node, "position", home, 0.12).set_delay(0.32)
		if side == "enemy":
			_btl_sfx("enemy_attack")
			tw.tween_property(actor_node, "modulate", Color(1.9, 1.9, 1.9), 0.06)
			tw.tween_property(actor_node, "modulate", Color.WHITE, 0.1).set_delay(0.14)
		elif magic or kind == "fizzle":
			_btl_sfx("item_use" if kind == "item" else "spell_cast")
			tw.tween_property(actor_node, "modulate", col.lightened(0.2) if kind != "fizzle" else Color(0.6, 0.6, 0.6), 0.1)
			tw.tween_property(actor_node, "modulate", Color.WHITE, 0.15).set_delay(0.3)
	var impact := _btl_impact_sfx(fx)
	if impact != "":
		tw.tween_callback(_btl_sfx.bind(impact)).set_delay(0.15)
	if spell in ["LIT", "HARM"] and _btl_flash:
		_btl_flash.color = Color(col.r, col.g, col.b, 0.0)
		tw.tween_property(_btl_flash, "color:a", 0.55, 0.04).set_delay(0.15)
		tw.tween_property(_btl_flash, "color:a", 0.0, 0.2).set_delay(0.2)
	var death_sfx := false
	for h in hits:
		var hs := str(h["side"])
		var hi := int(h["idx"])
		var hk := str(h["kind"])
		var node := _btl_fx_node(hs, hi)
		if node == null:
			continue
		var home := _btl_fx_home(hs, hi)
		if hk == "death":
			tw.tween_property(node, "modulate", Color(1.0, 0.25, 0.25, 1.0), 0.1).set_delay(0.38)
			tw.tween_property(node, "modulate:a", 0.0, 0.4).set_delay(0.48)
			if not death_sfx:
				death_sfx = true
				tw.tween_callback(_btl_sfx.bind("enemy_death")).set_delay(0.4)
			continue
		if hk == "dmg":
			var d := 0.15
			for dx in [5.0, -5.0, 3.0, -2.0, 0.0]:
				tw.tween_property(node, "position", home + Vector2(dx, 0), 0.04).set_delay(d)
				d += 0.04
			tw.tween_property(node, "modulate", Color(1.0, 0.35, 0.35), 0.04).set_delay(0.15)
			tw.tween_property(node, "modulate", Color.WHITE, 0.12).set_delay(0.3)
		elif hk in ["heal", "buff", "sleep"]:
			var tint := col if hk != "sleep" else Color(0.75, 0.6, 1.3)
			tw.tween_property(node, "modulate", tint.lightened(0.25), 0.08).set_delay(0.15)
			tw.tween_property(node, "modulate", Color.WHITE if hk != "sleep" else Color(0.7, 0.8, 1.25), 0.25).set_delay(0.4)
		var fx_parent: Control = _btl_party_arena if hs == "party" else _btl_backdrop
		if magic:
			_btl_fx_burst(tw, home + node.size / 2.0, col, fx_parent)
		var txt := ""
		var tc := NESWindow.NES_WHITE
		match hk:
			"dmg":
				txt = str(int(h["amount"]))
				tc = Color(1.0, 0.45, 0.4) if hs == "party" else NESWindow.NES_WHITE
			"heal":
				txt = str(int(h["amount"]))
				tc = Color(0.45, 1.0, 0.5)
			"miss":
				txt = "Miss"
			"sleep":
				txt = "Zz"
				tc = Color(1.0, 0.7, 0.95)
		if txt != "":
			_btl_fx_float(tw, txt, tc, home + Vector2(node.size.x / 2.0, 4), fx_parent)
	tw.tween_callback(_btl_fx_done).set_delay(0.95)

func _btl_fx_float(tw: Tween, txt: String, color: Color, at: Vector2, parent_box: Control = _btl_backdrop) -> void:
	var lbl := NESWindow.make_label(txt, at + Vector2(-30, -6), Vector2(60, 22), 16, color)
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl.add_theme_constant_override("outline_size", 5)
	lbl.add_theme_color_override("font_outline_color", Color.BLACK)
	lbl.z_index = 4
	lbl.modulate.a = 0.0
	parent_box.add_child(lbl)
	_btl_fx_nodes.append(lbl)
	tw.tween_property(lbl, "modulate:a", 1.0, 0.01).set_delay(0.15)
	tw.tween_property(lbl, "position:y", lbl.position.y - 22, 0.45).set_delay(0.15).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.tween_property(lbl, "modulate:a", 0.0, 0.25).set_delay(0.68)

func _btl_fx_burst(tw: Tween, center: Vector2, color: Color, parent_box: Control = _btl_backdrop) -> void:
	for k in range(8):
		var p := ColorRect.new()
		p.size = Vector2(5, 5)
		p.color = color
		p.mouse_filter = Control.MOUSE_FILTER_IGNORE
		p.position = center - p.size / 2.0
		p.modulate.a = 0.0
		p.z_index = 3
		parent_box.add_child(p)
		_btl_fx_nodes.append(p)
		var dir := Vector2.RIGHT.rotated(TAU * k / 8.0)
		tw.tween_property(p, "modulate:a", 1.0, 0.01).set_delay(0.15)
		tw.tween_property(p, "position", p.position + dir * 26.0, 0.35).set_delay(0.15).set_ease(Tween.EASE_OUT)
		tw.tween_property(p, "modulate:a", 0.0, 0.2).set_delay(0.4)

func _btl_fx_done() -> void:
	_btl_tween = null
	if _battle_phase != "ESCAPED":
		_btl_sync_visuals()

func _btl_victory_fx() -> void:
	_btl_sync_visuals()
	_btl_end_music("battle_win", BTL_VICTORY_MUSIC, 0.9)
	var gs := get_node_or_null("/root/GameState")
	if not gs:
		return
	var tw := create_tween().set_parallel(true)
	_btl_tween = tw
	for i in range(_btl_party_sprites.size()):
		if i >= gs.party.size() or not gs.is_alive(gs.party[i]):
			continue
		var spr := _btl_party_sprites[i]
		var y := _btl_party_home[i].y
		for j in range(2):
			var d := 0.08 * i + 0.36 * j
			tw.tween_property(spr, "position:y", y - 10, 0.16).set_delay(d).set_ease(Tween.EASE_OUT)
			tw.tween_property(spr, "position:y", y, 0.16).set_delay(d + 0.16).set_ease(Tween.EASE_IN)

func _btl_sfx(sound: String) -> void:
	if not _btl_sfx_cache.has(sound):
		var p := BTL_SFX_DIR + sound + ".wav"
		_btl_sfx_cache[sound] = load(p) if ResourceLoader.exists(p) else null
	var st = _btl_sfx_cache[sound]
	if st == null:
		return
	if _btl_sfx_players.is_empty():
		for i in range(6):
			var pl := AudioStreamPlayer.new()
			pl.volume_db = -4.0
			add_child(pl)
			_btl_sfx_players.append(pl)
	var player := _btl_sfx_players[_btl_sfx_next]
	_btl_sfx_next = (_btl_sfx_next + 1) % _btl_sfx_players.size()
	player.stream = st
	player.play()

func _btl_audio_start() -> void:
	if _btl_music == null:
		_btl_music = AudioStreamPlayer.new()
		_btl_music.volume_db = -6.0
		add_child(_btl_music)
	_scene_music_pos = -1.0
	if _music and _music.playing:
		_scene_music_pos = _music.get_playback_position()
		_music.stop()
	if ResourceLoader.exists(BTL_MUSIC):
		var st = load(BTL_MUSIC)
		if st is AudioStreamMP3:
			st.loop = true
		_btl_music.stream = st
		_btl_music.play()
	_btl_sfx("battle_start")

# Stops the battle theme, plays the closing sting, then the result theme once it ends.
func _btl_end_music(sting: String, music: String, delay: float) -> void:
	if _btl_music:
		_btl_music.stop()
	_btl_sfx(sting)
	var phase := _battle_phase
	get_tree().create_timer(delay).timeout.connect(func():
		if _battle_phase == phase and _btl_music and ResourceLoader.exists(music):
			_btl_music.stream = load(music)
			_btl_music.play())

func _btl_audio_end() -> void:
	if _btl_music:
		_btl_music.stop()
	if _music and _scene_music_pos >= 0.0:
		_music.play(_scene_music_pos)

func _refresh_battle_ui(msg: String) -> void:
	_sync_primary_enemy()
	var gs := get_node_or_null("/root/GameState")
	_battle_enemy_label.text = _btl_formation_text().replace("  ", "\n")
	var in_menu := _battle_phase in BTL_MENU_PHASES
	var in_cmd_select := _battle_phase in ["PLAYER_MENU", "TARGET_ENEMY", "TARGET_ALLY"]
	var plines: Array[String] = []
	if gs:
		for i in range(gs.party.size()):
			var m: Dictionary = gs.party[i]
			var mark := " "
			if in_menu and i == _btl_actor:
				mark = "▶"
			if _battle_phase == "TARGET_ALLY" and i == _btl_target_cursor:
				mark = "◆"
			var hp := int(m.get("hp", 0))
			var state := "HP%d/%d MP%d" % [hp, int(m.get("hp_max", 0)), int(m.get("mp", 0))]
			if hp <= 0:
				state = "-- FALLEN --"
			plines.append("%s%s  L%d %s\n   %s" % [mark, str(m.get("name", "")), int(m.get("level", 1)), _class_abbr(str(m.get("class", ""))), state])

			# Update far-right individual NES Hero Status box
			if i < _btl_hero_boxes.size():
				var hb: Dictionary = _btl_hero_boxes[i]
				var is_active := in_menu and i == _btl_actor
				var is_ally_tgt := _battle_phase == "TARGET_ALLY" and i == _btl_target_cursor
				var hero_name := str(m.get("name", "")).to_upper()
				hb["name"].text = ("▶" if is_ally_tgt else "") + hero_name
				hb["name"].add_theme_color_override("font_color", Color(0.85, 0.3, 0.3) if hp <= 0 else (NESWindow.NES_GOLD if (is_active or is_ally_tgt) else NESWindow.NES_WHITE))
				hb["hp"].text = "HP" if hp > 0 else "KO"
				hb["val"].text = str(max(0, hp))
				hb["val"].add_theme_color_override("font_color", Color(0.95, 0.35, 0.35) if hp <= max(1, int(m.get("hp_max", 1)) / 4) else NESWindow.NES_WHITE)
	_battle_party_label.text = "\n\n".join(plines)
	if in_menu or _btl_tween == null or not _btl_tween.is_running():
		_btl_sync_visuals()
	_btl_ally_marker.visible = _battle_phase == "TARGET_ALLY" and _btl_target_cursor >= 0 and _btl_target_cursor < _btl_party_sprites.size()
	if _btl_ally_marker.visible:
		_btl_ally_marker.position = _btl_party_sprites[_btl_target_cursor].position + Vector2(-18, 12)
	for i in range(_btl_cmd_labels.size()):
		var sel := _battle_phase == "PLAYER_MENU" and i == _battle_cursor
		_btl_cmd_labels[i].text = ("▶" if sel else " ") + BTL_COMMANDS[i]
		_btl_cmd_labels[i].add_theme_color_override("font_color", NESWindow.NES_GOLD if sel else NESWindow.NES_WHITE)

	_btl_target_marker.visible = _battle_phase == "TARGET_ENEMY"
	if _btl_target_marker.visible and _btl_target_cursor >= 0 and _btl_target_cursor < _btl_enemies.size():
		var spr: TextureRect = _btl_enemies[_btl_target_cursor]["sprite"]
		_btl_target_marker.position = spr.position + Vector2(-14, spr.size.y / 2.0 - 12)

	if _battle_phase in ["SPELL", "ITEM"]:
		var opts: Array[String] = []
		for i in range(_btl_list.size()):
			var label := str(_btl_list[i])
			if _battle_phase == "ITEM":
				label += " x%d" % _count_item(label)
			opts.append(("▶" if i == _btl_list_cursor else " ") + label)
		var head := "Which spell?" if _battle_phase == "SPELL" else "Which item?"
		if _battle_phase == "SPELL" and gs and _btl_actor >= 0:
			head += "  (MP %d)" % int(gs.party[_btl_actor].get("mp", 0))
		msg = head + "\n" + "   ".join(opts)
	elif msg == "" and _battle_phase == "PLAYER_MENU" and gs and _btl_actor >= 0:
		msg = "%s: command?" % str(gs.party[_btl_actor].get("name", ""))
	_battle_msg_label.text = msg

	# Switch bottom-left NES panels between Menu mode, Combat Action triple-boxes (ACTOR / TARGET / DMG), and Full Message mode
	var show_triple := false
	if _battle_phase == "MESSAGES" and msg.find(" attacks ") >= 0:
		var lines := msg.split("\n")
		var first_line := lines[0].trim_suffix(".")
		var parts := first_line.split(" attacks ")
		if parts.size() == 2:
			show_triple = true
			_btl_actor_label.text = parts[0].strip_edges().to_upper()
			_btl_target_label.text = parts[1].strip_edges().to_upper()
			var dmg_txt := "\n".join(lines.slice(1)).strip_edges()
			dmg_txt = dmg_txt.replace(" damage.", "DMG").replace(" damage", "DMG").to_upper()
			_btl_dmg_label.text = dmg_txt if dmg_txt != "" else "HIT!"

	_btl_enemy_list_box.visible = in_cmd_select
	_btl_cmd_panel.visible = in_cmd_select
	_btl_actor_box.visible = show_triple
	_btl_target_box.visible = show_triple
	_btl_dmg_box.visible = show_triple
	_btl_msg_box.visible = (not in_cmd_select) and (not show_triple)

func _count_item(item_name: String) -> int:
	var gs := get_node_or_null("/root/GameState")
	var n := 0
	if gs:
		for it in gs.inventory:
			if it is Dictionary and str(it.get("name", "")).to_lower() == item_name.to_lower():
				n += 1
	return n

func _remove_item(item_name: String) -> bool:
	var gs := get_node_or_null("/root/GameState")
	if not gs:
		return false
	for i in range(gs.inventory.size()):
		var it = gs.inventory[i]
		if it is Dictionary and str(it.get("name", "")).to_lower() == item_name.to_lower():
			gs.inventory.remove_at(i)
			return true
	return false
