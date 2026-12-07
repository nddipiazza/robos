extends "res://scripts/DungeonMap.gd"

const MAP_W := 22
const MAP_H := 22

## The stairs down sit hidden behind the Dragonlord's empty throne, as on the
## NES: they look like barrier until the hero SEARCHes the spot.
const THRONE_TILE := Vector2i(11, 4)
const SECRET_STAIRS_TILE := Vector2i(11, 2)
const SECRET_COVER_TILE := Vector2i(10, 2)   # barrier tile painted over the stairs
const BARRIER_TILE_ID := 31

var _stairs_image: Image = null   # pixels of the stairs, restored when found

func _map_image_path() -> String:
    return "res://assets/maps/charlock-castle-1f.png"

func _get_map_w() -> int:
    return MAP_W

func _get_map_h() -> int:
    return MAP_H

func _get_music_path() -> String:
    return "res://assets/music/mp3/dungeon_6.mp3"

func _ready() -> void:
    super._ready()
    # Arriving up the stairs from B1 means the passage is known.
    var gs := get_node_or_null("/root/GameState")
    if gs and str(gs.come_from) == "charlockb1-to-1f-a":
        _mark_passage_found()
    if not is_passage_found():
        _hide_secret_stairs()

func is_passage_found() -> bool:
    var gs := get_node_or_null("/root/GameState")
    return gs != null and "charlock_passage_found" in gs and bool(gs.charlock_passage_found)

func is_stair_hidden(tile: Vector2i) -> bool:
    return tile == SECRET_STAIRS_TILE and not is_passage_found()

func _mark_passage_found() -> void:
    var gs := get_node_or_null("/root/GameState")
    if gs and "charlock_passage_found" in gs:
        gs.charlock_passage_found = true

func _tile_px() -> int:
    if not _map_image:
        return 0
    return _map_image.get_width() / MAP_W

func _hide_secret_stairs() -> void:
    var px := _tile_px()
    if px <= 0:
        return
    var src := Rect2i(SECRET_STAIRS_TILE * px, Vector2i(px, px))
    _stairs_image = _map_image.get_region(src)
    _map_image.blit_rect(_map_image, Rect2i(SECRET_COVER_TILE * px, Vector2i(px, px)), SECRET_STAIRS_TILE * px)
    if _bg:
        _bg.texture = ImageTexture.create_from_image(_map_image)
    if _tile_grid.size() > SECRET_STAIRS_TILE.y:
        _tile_grid[SECRET_STAIRS_TILE.y][SECRET_STAIRS_TILE.x] = BARRIER_TILE_ID

func _reveal_secret_stairs() -> void:
    var px := _tile_px()
    if px > 0 and _stairs_image:
        _map_image.blit_rect(_stairs_image, Rect2i(Vector2i.ZERO, Vector2i(px, px)), SECRET_STAIRS_TILE * px)
        if _bg:
            _bg.texture = ImageTexture.create_from_image(_map_image)
    _stairs_image = null
    if _tile_grid.size() > SECRET_STAIRS_TILE.y:
        _tile_grid[SECRET_STAIRS_TILE.y][SECRET_STAIRS_TILE.x] = 33

func _try_stairs() -> bool:
    if is_stair_hidden(_hero_tile):
        return false
    return super._try_stairs()

func _cmd_search() -> void:
    if is_stair_hidden(_hero_tile):
        _mark_passage_found()
        _reveal_secret_stairs()
        _play_sfx("res://assets/music/mp3/special_item.mp3")
        var gs := get_node_or_null("/root/GameState")
        var hero_name := "Thou"
        if gs and "hero_stats" in gs and gs.hero_stats is Dictionary:
            hero_name = str(gs.hero_stats.get("name", hero_name))
        _show_dialog("", ["%s discovered the\nSecret Passage!" % hero_name])
        return
    if _hero_tile == THRONE_TILE and not is_passage_found():
        _show_dialog("", ["Thou dost feel a breeze\nblowing from behind\nthe throne."])
        return
    super._cmd_search()

func _is_walkable(tile: Vector2i) -> bool:
    if tile.x < 0 or tile.y < 0 or tile.x >= MAP_W or tile.y >= MAP_H:
        return false
    # Bottom gate: the grid marks it as wall but it is the castle's only exit.
    if (tile == Vector2i(10, MAP_H - 1)):
        return true
    return super._is_walkable(tile)

func _check_transitions() -> void:
    if _hero_tile == Vector2i(10, MAP_H - 1):
        _transition_to("res://scenes/WorldMap.tscn", Vector2i(50, 50), _vec_to_facing(_hero_facing), "world_map")
        return
