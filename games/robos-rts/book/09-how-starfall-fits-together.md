# Chapter 9 — From Outpost to Starfall Command

At the end of Chapter 8 you had a whole game. Workers gather crystal, a barracks trains soldiers, soldiers fight, and a match ends with a winner. You built every piece of it yourself, one system per chapter.

Now open Starfall Command again, the game you played in Chapter 1. It is much bigger than Outpost, with three factions, dozens of units, a 3D terrain with ramps and water, an AI opponent and online co-op. But underneath it is the same game you just built. It has a camera that turns a click into a ground point, a selection, units stored as dictionaries, a simulation that steps at a fixed rate, pathfinding, an economy, combat, and a view that draws what the simulation decided.

Back in Chapter 1 you made Pioneers faster by changing one number, and you were left with three questions. Where is that number read? Who decides which way the Pioneer walks? Why does it go around the Colony Hub instead of through it? This chapter answers all three, by showing you where each part of Outpost lives in Starfall.

## What you'll learn

- The three layers of Starfall (input, simulation, view) and the main script in each one.
- Starfall's names for things you already built: a **tag**, an **order**, and a **tick**.
- Where each Outpost system (camera, selection, fixed-rate simulation, pathfinding, economy, combat, HUD) lives in Starfall.
- How to find your way around very large scripts without reading them top to bottom.
- Which file to open when you want to change something.

## The idea: the same three layers, just bigger

Outpost has three layers, and each one has one job:

1. **Input** turns mouse clicks and keys into commands, like "these units, move to here".
2. **Simulation** owns the state of the match. It steps at a fixed rate, applies commands, moves units, pays for things and resolves fights.
3. **View** reads that state and draws it: models, health bars, the command card, the minimap. It never changes the state.

Starfall has the same three layers. The difference is size, not shape.

![Diagram of Starfall Command's structure: player controls produce orders, orders feed the simulation which steps 64 fixed ticks per second, the simulation updates the match state, and the 3D world and HUD read that state. Unit and map data, the skirmish AI, the bot API and tests, and co-op sessions feed into the same flow.](images/game-architecture.png)

*Every source of orders, whether the player, the AI or a test bot, enters the same simulation, and the 3D world and HUD only read the result.*

Here are the main scripts for each layer, next to their Outpost counterparts. All paths are relative to [`games/robos-rts/`](../).

| Layer | In Outpost | In Starfall |
| --- | --- | --- |
| Input | `main.gd` (selection, orders, hotkeys) and `camera_rig.gd` | [`scripts/RTSMain.gd`](../scripts/RTSMain.gd) |
| Simulation | `sim.gd`, the `Sim` autoload | [`scripts/engine/SimEngine.gd`](../scripts/engine/SimEngine.gd), also an autoload |
| View, 3D | `main.gd`'s `_process`, `unit_view.gd` and `building_view.gd` | [`scripts/RTSWorld3D.gd`](../scripts/RTSWorld3D.gd) |
| View, 2D | The health bars, command card and minimap in `main.gd` | [`scripts/RTSHud.gd`](../scripts/RTSHud.gd) |
| Data | `units.json`, read by `Defs.KINDS` | [`config/units.json`](../config/units.json), read by [`RTSData.gd`](../scripts/engine/RTSData.gd) |
| Map | `_setup_map` in `sim.gd` | A scenario file in [`scenarios/`](../scenarios/), such as [`frontier-hunters.jsonld`](../scenarios/frontier-hunters.jsonld) |

You edited [`config/units.json`](../config/units.json) in Chapter 1. [`RTSData.gd`](../scripts/engine/RTSData.gd) indexes those definitions by ID, just as `Defs` does in Outpost. A scenario then gives the match its starting state.

When you press Play, Godot opens the main scene named in [`project.godot`](../project.godot). For Starfall that is [`scenes/RTSStart.tscn`](../scenes/RTSStart.tscn), the menu you clicked through in Chapter 1. When you start a battle, the menu switches to [`scenes/RTSMain.tscn`](../scenes/RTSMain.tscn). That scene's root runs [`RTSMain.gd`](../scripts/RTSMain.gd), which creates the 3D world and the HUD. `SimEngine` is an autoload, so it exists the whole time, before and after a match, just like `Sim`.

## Starfall's names for three things you already built

You'll see these three words on almost every page of Starfall's code, so learn them first.

**Tag.** A tag is Starfall's name for a unit's integer ID, the `id` your Outpost units are keyed by in `Sim.units`. `SimEngine.units` is a dictionary from tag to unit record. Tags start at 1001 and count up, and they never get reused in a match. One detail differs from Outpost: your crystals have their own numbers in `Sim.crystals`, but Starfall's crystal deposits get tags from the same counter as units, and live in `SimEngine.resources`. So a single number can name a Pioneer or the crystal field it's mining, and an order can point at either.

**Order.** An order is one entry in a unit's `orders` list, the same idea as the orders list you built in Chapter 4. Each order is a small dictionary with a `type` and whatever that type needs. A move order looks like this:

```gdscript
{"type": "move", "target_pos": Vector2(140, 96), "arrival_radius": 0.9}
```

A harvest order has a `target_tag` (the deposit) instead of a position. The first order in the list is the one the unit is working on. Shift-click appends another order to the end, just as it does in Outpost. A plain click clears the list first, as your `_give_order` does.

**Tick.** A tick is one fixed step of the simulation, one call of your `step()`. Outpost runs 20 ticks per second; Starfall runs 64. Each tick advances the match by exactly 1/64 of a second, no matter how fast the screen redraws. So 64 ticks is one second of game time and 192 ticks is three seconds. You'll see `TICK_RATE` and `TICK_DT` (the length of one tick in seconds) near the top of [`SimEngine.gd`](../scripts/engine/SimEngine.gd).

## Step 1: Find your way around a huge script

Starfall's three main scripts are big. [`SimEngine.gd`](../scripts/engine/SimEngine.gd) alone is far longer than the whole of Outpost. Nobody reads it top to bottom, and you don't need to. You find the function you care about and read that.

Open Starfall in Godot and open [`scripts/engine/SimEngine.gd`](../scripts/engine/SimEngine.gd) from the FileSystem dock. Then try two ways in:

1. **Find in Files.** Press **Ctrl+Shift+F** (on macOS, **Cmd+Shift+F**), type `func _step_single_tick`, and press **Find**. Godot lists every match across the project. Double-click the result to jump to it.
2. **The method list.** On the left of the script editor, under the list of open scripts, there's a list of the functions in the current script, with a filter box above it. Type `step_move` and click `_step_move_order` to jump to it.

Use **Ctrl+F** to search inside the open file. When you want to know who calls a function, search for its name followed by an opening parenthesis, such as `_step_move_order(`, so you find the calls and not just the definition.

You'll use these three searches for the rest of the book. Every Starfall function named in this chapter can be found with them.

## Step 2: Walk through Outpost, one system at a time

Now take the systems you built in Chapters 3 to 8 in order, and find each one in Starfall.

### The camera and the click point (Chapter 3)

In Chapter 3 you wrote `CameraRig.screen_to_map`: cast a ray from the camera through the mouse and find where it hits the ground. That turned a screen position into a `Vector2` map point.

Starfall does the same in [`RTSWorld3D.gd`](../scripts/RTSWorld3D.gd), in a function called `screen_to_world`. It asks the `Camera3D` for a ray, with the same two calls you used:

```gdscript
# scripts/RTSWorld3D.gd
func screen_to_world(spos: Vector2) -> Vector2:
	var orig := camera_3d.project_ray_origin(spos)
	var dir := camera_3d.project_ray_normal(spos)
	# ...
```

Your ground was one flat plane, `GROUND`, so one intersection was enough. Starfall's ground has hills, ramps and water, so instead of one intersection the function walks along the ray in small steps until it dips below the terrain, then narrows down the exact hit. The result is still a `Vector2` on the map. There's also `world_to_screen`, which goes the other way, for things like placing a label over a unit.

Panning and zooming live in [`RTSMain.gd`](../scripts/RTSMain.gd). `_handle_camera_pan` scrolls when the mouse touches the screen edge or arrow keys are held, and the mouse wheel calls `world_3d.zoom_by`. The camera itself, `camera_3d`, belongs to `RTSWorld3D`.

### Selection and control groups (Chapter 4)

Your selection was `selected`, a list of unit IDs in `main.gd`. Starfall's is a list of tags in [`RTSMain.gd`](../scripts/RTSMain.gd):

```gdscript
# scripts/RTSMain.gd
var selected_tags: Array[int] = []
```

Box selection ends in `_complete_box_selection`, which receives the two corners of the box, whether Shift is held, and whether to pick every unit of one type. Control groups are in a dictionary called `control_groups`, set by `_set_control_group`, where yours were in `groups`. And `selected_owned()` returns only the selected units you actually own, because in Starfall you can click on an enemy to look at it without being able to command it.

Notice where the selection lives. It's in the input layer, not in `SimEngine`. That's the same choice you made in Outpost, and for the same reason: selection is about what one player is looking at, not about the state of the match. Two players can have different selections in the same match.

### The fixed-rate simulation (Chapter 5)

In Chapter 5 you moved all the game state into the `Sim` autoload and stepped it at a fixed rate with an accumulator. Each frame, `Sim._process` added the frame's time to `_accumulator`, and while there was at least one tick's worth of time stored, it called `step()`.

Here is Starfall's version, in `SimEngine._process`, trimmed to its heart:

```gdscript
# scripts/engine/SimEngine.gd, in _process(delta)
if _at_title or paused or _scenario_finished():
	return
# ...
_accum_time = minf(_accum_time + delta * sim_speed, max_accum)
# ...
while _accum_time >= TICK_DT and steps < max_steps:
	_accum_time -= TICK_DT
	step_ticks(1)
	steps += 1
	# ... stop early if this frame has used too much time
```

It's your loop. Two of its guards you already have: `max_steps` is your `MAX_STEPS_PER_FRAME`, and `max_accum` stops time piling up after a stall, as your `minf(_accumulator, TICK_DT)` does. Starfall adds two more:

- `sim_speed` lets the player run the match faster or slower.
- A time budget stops the loop early if a frame is taking too long, so the mouse and the screen stay responsive. The game slows down instead of freezing.

`step_ticks(1)` calls `_step_single_tick()`, the function that does one tick: Starfall's `step()`. It does the same jobs as yours, in a similar order:

```gdscript
# scripts/engine/SimEngine.gd, trimmed
func _step_single_tick() -> void:
	tick += 1
	if nav_dirty:
		_rebuild_astar_grid()
	_rebuild_spatial_grid()
	if tick % 8 == 0:
		RTSCommanderAI.step_ai(TICK_DT * 8.0)
	_update_structures(TICK_DT)
	var all_tags = units.keys()
	all_tags.sort()
	for tag in all_tags:
		_step_unit_order(tag, mineral_walkers)
	_apply_steering_and_push_resolution(all_tags, TICK_DT, mineral_walkers)
	# ... spell effects, fog of war, checking for a winner
	emit_signal("simulation_ticked", tick)
```

Read it as a list of steps, and compare each with your `step()`:

1. Count the tick. (Yours counts at the end.)
2. If a building appeared or disappeared since the last tick, rebuild the pathfinding grid. Your `nav_dirty` has the same name and the same job.
3. Rebuild a lookup of which units are near each other, so "find enemies in range" is fast. Your `_nearest_enemy` simply checks every unit, which is fine for a few dozen.
4. Every eighth tick, let the AI think. Your `EnemyAI` thinks every 20th tick, once a second. Starfall's AI is covered in Chapter 16.
5. Update buildings: construction progress and production queues, your `_step_building`.
6. Run every unit's current order, in tag order, your `_step_unit`.
7. Steer and push units apart so they don't overlap, your `_separate`.
8. Tell anyone listening that a tick finished.

Step 6 sorts the tags before looping, exactly as you sort `ids`. In Chapter 5 you made the simulation deterministic, so the same commands and the same random seed always give the same match. Sorting is part of that. Starfall's random number generator also starts from a fixed seed, `rng_seed`, as your `rng` does.

One thing from Chapter 5 looks different: **Starfall has no separate command queue.** In Outpost, a right-click called `Sim.issue_command`, which only appended the command to `command_queue`, and `step()` applied the queue at the start of the next tick. Starfall's function has the same name, but `SimEngine.issue_command` writes the new order straight into each unit's `orders` list.

That's safe because of when it happens. Input events and `SimEngine._process` both run on Godot's main thread, one after the other. A click is handled between two ticks, never in the middle of one, so writing the order immediately has the same effect as queueing it for the next tick. Starfall also records each accepted command so a replay can feed it back at exactly the same tick. In an online or co-op match, the click does go through a queue of sorts. It's sent to the host, and the host's simulation applies it. Chapter 18 covers that.

### The unit record

In Outpost a unit was a dictionary with an `id`, a `kind`, a `team`, a `pos` and a few more fields. A Starfall unit is the same kind of dictionary, with many more fields. Here's part of a real Pioneer's record, taken from a skirmish on Frontier Hunters a few seconds after it started:

```gdscript
{
	"tag": 1182,
	"unit_type": "pioneer",
	"owner": 1,
	"is_structure": false,
	"pos": Vector2(123, 230),
	"hp": 45.0,
	"speed": 7.0,
	"orders": [{"type": "harvest", "target_tag": 1053}],
	"path": [],
	"facing": 0.0,
	"vel": Vector2(0, 0),
	# ... about fifty more fields
}
```

Most of these match fields you already had. `tag` is your `id`, `unit_type` is your `kind`, and `owner` is your `team`; player 1 is you, as in Outpost. `pos` is a `Vector2` on the map. `orders` is the orders list. `path` holds the waypoints the unit is following, and it's empty here because this Pioneer is standing at its crystal field. Buildings are unit records too, with `is_structure` set to `true` where you asked `Sim.is_building`. A Colony Hub's record has a `production_queue` list for the Pioneers it's training, the building's `queue` you made in Chapter 7.

The tag in the harvest order, 1053, is a crystal deposit's tag. That's the shared tag counter at work.

Players have records too. `SimEngine.players` maps a player number to a dictionary holding `crystal`, `supply_used` and `supply_cap`, the same three names as your `Sim.players`. The HUD reads your crystal from there.

![Diagram of Starfall's runtime pieces in three groups. Match data: RTSData defines a unit or structure, which has an order queue. Navigation: terrain and building footprints fill an AStarGrid2D, which gives a unit its path, which steering follows. Presentation: SimEngine's state is read by RTSWorld3D, which updates Godot's visual nodes.](images/runtime-entities.png)

*Data flows one way: definitions make unit records, the navigation grid gives them paths, and the 3D world only reads the result.*

Now you can answer the first question from Chapter 1. When a unit is created, `SimEngine.spawn_unit` looks up its definition in [`RTSData.gd`](../scripts/engine/RTSData.gd) and copies the stats it needs into the new record:

```gdscript
# scripts/engine/SimEngine.gd, in spawn_unit(), trimmed
var def = RTSData.get_unit_def(unit_type)
# ...
var u = {
	"tag": tag,
	# ...
	"speed": float(def.get("speed", 7.0)),
	# ...
}
```

So the `"speed"` you changed in Chapter 1 is read once, when each Pioneer spawns, and stored on that Pioneer. Every tick after that uses the copy on the record. Outpost does it the other way: `_walk` looks up `Defs.KINDS[unit.kind].speed` every tick. Starfall keeps a copy because a single unit's speed can change during a match, through upgrades and spells.

### Pathfinding and movement (Chapter 6)

In Chapter 6 you built `Nav`, which fills an `AStarGrid2D` from everything solid, finds a route with `find_path` and smooths the waypoints. Then `_separate` pushed units apart so a crowd didn't pile into one spot. Starfall uses the same Godot class. `SimEngine` keeps one in a variable called `astar_grid`, plus extra grids for bigger units that need wider gaps to squeeze through.

The flow for a moving unit is your flow, step for step:

1. When a unit has a move order but no path yet, `_prepare_path` asks `compute_smooth_path` for a route, as your `_walk` asks `nav.find_path`. That function first checks whether the unit can walk straight there. If not, it asks the `AStarGrid2D` and smooths the result into a short list of waypoints, which goes into the unit's `path`.
2. Each tick, `_follow_path` aims at the first waypoint and drops it when the unit gets close, the rest of your `_walk`.
3. `_move_toward_point` turns "aim at this waypoint" into a velocity.
4. After every unit has had its turn, `_apply_steering_and_push_resolution` adds separation between nearby units, your `_separate`, and finally writes each unit's new `pos`.

Here's the part of `_move_toward_point` that matters in a normal skirmish:

```gdscript
# scripts/engine/SimEngine.gd, in _move_toward_point(), trimmed
var dir = (wp - u["pos"])
# ...
dir = dir.normalized()
var speed := effective_move_speed(u)
var heading: float = dir.angle()
# ...
u.vel = dir * speed
u.facing = heading
```

That answers the other two questions from Chapter 1. `effective_move_speed` starts from the `speed` on the unit's record (the number you doubled) and applies bonuses such as upgrades. The direction comes from the next waypoint, and the waypoints come from the `AStarGrid2D`. The Pioneer walks around the Colony Hub because, when the grid is built, every building's footprint marks its cells as solid, just as your `Nav.rebuild` marks everything `_blockers()` returns. A new building sets `nav_dirty`, and the next tick rebuilds the grid. That's step 2 of `_step_single_tick` above.

### Harvesting, building and training (Chapter 7)

Your worker's harvest order went round three phases in `_step_harvest`: walk to the crystal, mine, carry it home to the base. Starfall's Pioneer runs the same loop inside a single `harvest` order, but it doesn't store a phase: it looks at its cargo. While the Pioneer carries nothing, the order walks it to the deposit and mines. Once it carries crystal, the same order walks it back to the nearest drop-off building and delivers. The work is done by `_process_worker_harvest_order`, which `_update_unit_orders` calls. `_update_unit_orders` is a long function that runs the current order for one unit, with one branch per order type. Search it for `"harvest"` to find the branch. (There's also a separate `return_cargo` order, used when you right-click the Colony Hub with a loaded Pioneer.)

The rest of Chapter 7 maps across the same way:

| You built | Starfall |
| --- | --- |
| `_pay`: check the team can afford it, then subtract the cost | The `crystal` and `aether` fields in `SimEngine.players`. Aether is Starfall's second resource. |
| `site_is_clear`: check a building fits before placing it | `can_place_structure` |
| `_count_supply`, and the supply check in `_order_train` | `_recompute_supplies`, which you met in Chapter 7's peek |
| A building's `queue`, advanced in `_step_building` | The `production_queue` on the building's record, advanced in `_update_structures` and finished in `_try_finish_production` |
| A move order on a building sets its `rally` | Set with the Rally command and stored on the building |
| `_reject` and the `rejected` signal | `issue_command` returns a result with `ok` and an `error`, and the `notice` signal shows a message on screen |

A worker building a structure gets a `build` order with the building type and a place. The order walks the worker there and checks the site again on arrival, because something may have moved onto it in the meantime. If the site is clear, the worker pays (unless the cost was already taken when you gave the order) and creates the foundation. The foundation is a unit record with `is_structure` set and a `build_progress` that grows each tick. If the site is blocked, the order is dropped and any money already taken is refunded, the same "reject and give it back" rule you wrote in Chapter 7.

### Combat and the end of a match (Chapter 8)

Your soldiers found a target with `_nearest_enemy`, closed to range in `_fight`, aimed in `_wind_up`, dealt damage, and left the dead for `_remove_dead`. You met three of Starfall's versions in Chapter 8's peek. Here are the main functions, in the order a fight uses them:

1. `_acquire_automatic_target` and `_find_best_attack_target` pick a target for a unit that has none. They are your `_nearest_enemy`, with preferences about what to shoot first.
2. The unit closes in until the target is within range. Range comes from `weapon_range_against`, which starts from the weapon's `range` in [`config/units.json`](../config/units.json), and is measured with `_edge_distance`, your `_gap`.
3. `_begin_attack_on` stops the unit, turns it to face the target and, once the weapon's cooldown has run out, starts the windup.
4. `_execute_weapon_hit` fires when the windup finishes, as your `_wind_up` does when it reaches zero, and `_apply_damage_to_target` works out bonus damage and armor and lowers the target's `hp`.
5. When `hp` reaches zero, the unit is removed and `SimEngine` emits `unit_destroyed`, which the 3D world and the audio listen to, as your view listens to `unit_removed`.
6. At the end of each tick, `_check_match_result` checks whether a player has lost all their buildings. When one has, it ends the match, like your `_check_victory`.

Signals play the same role here as in Outpost: the simulation announces what happened, and the view decides how to show it. Near the top of [`SimEngine.gd`](../scripts/engine/SimEngine.gd) you'll find the full list. Some you'll meet often are `unit_spawned`, `unit_destroyed`, `notice` and `match_finished`.

### The HUD: command card and minimap (Chapter 8)

Your command card was a row of `Button` nodes filled by `_fill_command_card`, and your minimap was a `Control` drawn by `_draw_minimap`. In Starfall these live in [`RTSHud.gd`](../scripts/RTSHud.gd), with `_draw_command_card` and a `_draw_minimap` of its own doing the drawing and `_draw_selection_panel` showing what's selected. Unlike yours, Starfall's buttons aren't `Button` nodes: `_draw_command_card` paints them, and [`RTSMain.gd`](../scripts/RTSMain.gd) works out which one was clicked by checking each button's `rect` against the mouse position. Like your HUD, it only reads.

The buttons themselves are decided in two places. Each unit's record in [`config/units.json`](../config/units.json) has an `"abilities"` list, such as `["move", "stop", "hold_position", "attack"]`, where yours came from a kind's `builds` and `trains`. `RTSMain.get_card_buttons()` turns the current selection and those abilities into a list of buttons, and `_draw_command_card` draws whatever that list says. Clicking a button goes back through [`RTSMain.gd`](../scripts/RTSMain.gd) as a command, just as your buttons call `_use_hotkey`.

The 3D side, [`RTSWorld3D.gd`](../scripts/RTSWorld3D.gd), does what `main.gd`'s `_process` did for your unit views. Every frame, `RTSMain._process` calls `world_3d.sync_3d_entities(...)`. That function walks over `SimEngine.units`, finds or creates a Godot node for each visible tag, and copies the unit's position and facing onto it. It also draws the colored selection rings, building ghosts and effects. It never changes a unit record.

## Data and scenarios

Everything you can change without touching game logic lives in two places.

**Unit data** lives in [`config/units.json`](../config/units.json). Each JSON-LD record has a schema class and a gameplay ID. [`RTSConfigGraph.gd`](../scripts/engine/RTSConfigGraph.gd) reads the graph, preserves the author’s order and converts typed fields such as a building’s grid footprint. `RTSData.get_unit_def("rifleman")` resolves the definition and applies the active mode’s overrides. Then the simulation copies the fields it needs into the live unit record.

The Rifleman record contains its cost and speed alongside its weapon’s `damage`, `range`, `damage_point` and `period`. The period is the interval from one shot to the next. In Outpost that interval was the windup plus the cooldown you built in Chapter 8. Chapter 9A traces [the schema check and the load and spawn functions](09a-kgraph-config.md) for a Pioneer.

**Maps** are scenario files in the [`scenarios/`](../scenarios/) folder. They're JSON, a plain text format for nested data that looks a lot like a GDScript dictionary. Here's the start of [`frontier-hunters.jsonld`](../scenarios/frontier-hunters.jsonld):

```json
{
  "@context": {"robos": "https://robos.dev/schema#"},
  "@type": "robos:RTSScenario",
  "name": "Frontier Hunters — 1 Player vs AI",
  "mode": "skirmish",
  "map": {
    "width": 256, "height": 256,
    "starts": [
      {"x": 32, "y": 28}, {"x": 144, "y": 28},
      ...
    ],
    "expansions": [ ... ],
    "water_channels": [ ... ],
    "bridges": [ ... ]
  }
}
```

The `.jsonld` extension means JSON-LD, JSON with a couple of extra fields (`@context` and `@type`) that say what kind of document it is. You can ignore those two. The rest describes the map: its size, the starting places, where extra crystal fields are, and the water and bridges that shape the paths. When a match starts, `SimEngine` reads this file, builds the terrain, places the starting buildings and workers, and fills in the pathfinding grid. In Outpost, `_setup_map` placed the rocks, crystals and starting units with code. Chapter 15 shows how to make Starfall maps in the Map Editor instead of by typing JSON.

## Other places orders come from

In Outpost, orders came from the player's mouse and from the `EnemyAI` you wrote in Chapter 8, both through `Sim.issue_command`. Starfall has several more sources, and they all use the same door. Each one calls `SimEngine.issue_command` with a list of tags, an order type and a target, exactly as a right-click does:

- **The built-in AI** ([`scripts/engine/RTSCommanderAI.gd`](../scripts/engine/RTSCommanderAI.gd) and [`RTSSkirmishAI.gd`](../scripts/engine/RTSSkirmishAI.gd)) plays the opponent. You saw it run every eighth tick in `_step_single_tick`. Chapter 16 opens it up.
- **The bot API and the tests** ([`scripts/GameControlServer.gd`](../scripts/GameControlServer.gd) and the Python file [`robos_rts_bot_sdk.py`](../robos_rts_bot_sdk.py)) let a script outside the game play it, which is how Starfall's end-to-end tests work. Chapter 19 covers this.
- **Co-op** ([`scripts/RTSCoopSession.gd`](../scripts/RTSCoopSession.gd)) carries a guest's orders across the network to the host's simulation. Chapters 17 and 18 cover the co-op mission and the networking.

Because everything enters through one function, a rule in `issue_command` (such as "you can't order a unit that doesn't exist") applies to the player, the AI, the bots and co-op guests alike. You had the same benefit in Outpost: `EnemyAI` can't cheat, because it only has `issue_command`.

## Where to look when you want to change something

The gameplay rules live in [`scripts/engine/`](../scripts/engine/), input and drawing live directly in [`scripts/`](../scripts/), and the unit catalogs and their schema live in [`config/`](../config/). Maps live in [`scenarios/`](../scenarios/). [Starfall Command repository layout](03-game-architecture.md#where-the-files-live)

When you want to change something, ask which layer it belongs to, then start in that file:

| You want to change… | Start in |
| --- | --- |
| A unit's speed, cost, health or weapon | [`config/units.json`](../config/units.json) |
| What a click or a hotkey does, or how selection works | [`scripts/RTSMain.gd`](../scripts/RTSMain.gd) |
| How an order behaves: moving, harvesting, building, attacking | [`scripts/engine/SimEngine.gd`](../scripts/engine/SimEngine.gd) |
| How something looks in the 3D world | [`scripts/RTSWorld3D.gd`](../scripts/RTSWorld3D.gd) |
| The command card, minimap or selection panel | [`scripts/RTSHud.gd`](../scripts/RTSHud.gd) |
| Where players start, or a map's layout | The scenario file in [`scenarios/`](../scenarios/) |
| How the Map Editor saves maps | [`scripts/editor/RTSMapDocument.gd`](../scripts/editor/RTSMapDocument.gd) |
| How the AI opponent plays | [`scripts/engine/RTSSkirmishAI.gd`](../scripts/engine/RTSSkirmishAI.gd) |
| Co-op | [`scripts/RTSCoopSession.gd`](../scripts/RTSCoopSession.gd) |
| Bots and external tests | [`scripts/GameControlServer.gd`](../scripts/GameControlServer.gd) and [`robos_rts_bot_sdk.py`](../robos_rts_bot_sdk.py) |

Appendix A has a longer version of this table, [Where to make a change](appendix-a-where-to-make-a-change.md).

## When it goes wrong

**You changed a number in [`config/units.json`](../config/units.json) and nothing happened.** Starfall reads the catalog at startup, and the simulation copies stats as units spawn. Stop and rerun the game. Search for `"id": "pioneer"` to find the right record.

**Your search finds nothing.** Code uses lowercase IDs, not on-screen names. Search for `rifleman`, not `Rifleman`, and `colony_hub`, not `Colony Hub`. Commands are often built from pieces, too. A Train Rifleman button is the ability `train_rifleman`, so search for `"train_"` if a full name turns up nothing.

**You changed [`RTSWorld3D.gd`](../scripts/RTSWorld3D.gd) expecting a unit to behave differently, and it only looks different.** That's the view layer working as designed. It reads unit records and never writes them. Behavior lives in [`SimEngine.gd`](../scripts/engine/SimEngine.gd).

**The editor feels slow on a big script.** Large scripts take a moment to open and highlight. Use Find in Files and the method list to jump to the function you need instead of scrolling.

## Try it yourself

1. **Follow a command card.** Select a Rifleman in a skirmish and look at its command card. Then find three things in the code: the variable that stores which units are selected, the place that lists which commands a Rifleman has, and the function that draws the buttons.

   *Hint:* Each of the three is in a different layer. One is in [`RTSMain.gd`](../scripts/RTSMain.gd), one is in [`config/units.json`](../config/units.json), and one is in [`RTSHud.gd`](../scripts/RTSHud.gd). All three are named in this chapter.

2. **Find where weapon range is used.** Find the Rifleman's `range` in [`config/units.json`](../config/units.json), then find where [`SimEngine.gd`](../scripts/engine/SimEngine.gd) reads a weapon's range during a fight.

   *Hint:* Search [`SimEngine.gd`](../scripts/engine/SimEngine.gd) for `func weapon_range_against`. Read how it starts from the weapon's `range`, then search for `weapon_range_against(` to see who calls it.

## Recap and what's next

Starfall has the same three layers as Outpost: [`RTSMain.gd`](../scripts/RTSMain.gd) turns input into commands, [`SimEngine.gd`](../scripts/engine/SimEngine.gd) steps the match 64 times a second, and [`RTSWorld3D.gd`](../scripts/RTSWorld3D.gd) and [`RTSHud.gd`](../scripts/RTSHud.gd) draw the result without changing it. A unit is a dictionary keyed by its **tag**, it works through a list of **orders**, and the simulation advances in fixed **ticks**. Every system you built in Outpost has a home in Starfall, usually with more rules but always the same shape. In the next chapter you'll stop reading and start watching: you'll put breakpoints along the path and follow a single right-click from the mouse, through `issue_command` and the tick, to a Pioneer moving on screen.
