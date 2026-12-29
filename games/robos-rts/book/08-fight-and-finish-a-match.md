# Chapter 8 — Fight and finish a match

At the end of Chapter 7 Outpost had an economy: workers mine, crystal buys buildings, buildings train units. But nothing can go wrong. Your soldiers have no weapons, nobody is across the ridge, and the game never ends.

This chapter makes Outpost a match you can win or lose. Units get health and weapons. They attack when you tell them to, and they defend themselves when you don't. Dead units disappear. A small computer player builds a base across the ridge, trains soldiers and comes for you. The match ends when one side has no buildings left. Along the way the screen picks up three things every RTS player expects: health bars, a row of buttons for the selected unit, and a minimap.

## What you'll build

- Health for everything, and a weapon for every unit: damage, range, a short aim before each hit and a rest after it.
- An enemy base and workers east of the ridge, tinted red.
- Two new orders: **attack** a particular enemy, and **attack-move** to a spot, fighting anything met on the way. Right-click on an enemy attacks it; press A, then click, to attack-move.
- Units that shoot back when an enemy comes in range, even with no orders.
- Death: units and buildings at zero health are removed, everywhere, at the end of the tick.
- A victory check, and a big "Victory!" or "Defeat" across the screen.
- A short line for every shot, health bars over hurt units, a command card of buttons and a minimap you can click.
- A tiny computer opponent that uses exactly the same commands you do.
- A combat test, and a determinism test that plays a whole computer-against-computer match twice.

Start from your Chapter 7 project. The finished version is in [`games/robos-rts/book/outpost/chapter-08/`](outpost/chapter-08/).

![Outpost mid-fight. Three selected blue soldiers stand at the gap in the ridge, with thin yellow lines running from them to a red enemy base whose health bar is partly drained. Enemy workers mine red-tinted beside a curve of crystals. A minimap in the bottom-left corner shows green and red dots and a white outline of the camera's view, and an "[A] Attack" button sits in the bottom-right.](images/ch08-first-fight.png)

## The idea: a shot is a small timer, and death is a cleanup

An attack in an RTS looks like one event: the soldier fires, the target loses health. Inside the simulation it is a few ticks long, and it has three parts.

- **Range.** A unit can only hit what is close enough. Outpost measures range between the two units' *edges*, not their centres, so a big building can be shot from as far away as a small worker. The distance from edge to edge is called the **gap**.
- **Windup.** Before the hit lands, the unit spends a moment aiming. Starfall calls this the damage point; most RTS players never notice it, but it decides a lot. If the unit is given a new order during the windup, the shot never happens.
- **Cooldown.** After a hit, the weapon rests before the next windup can start. Windup plus cooldown is how often a unit hits.

So a soldier's attack is a little state machine: walk until in range, count down the windup, apply the damage, count down the cooldown, repeat. All of it is counted in ticks, so two runs of the same match still agree to the last point of health.

The other big idea is **cleanup**. A unit killed halfway through a tick can't simply vanish there and then: the loop over unit IDs is still running, and another unit might be in the middle of aiming at it. Outpost marks it dead (its health is zero or less), lets everything else finish the tick, then removes all the dead at once and tells the rest of the game with a signal.

Finally, **victory**. StarCraft's rule is that you lose when you have no buildings left. Outpost checks this at the end of every tick.

## Build it

### Step 1: Health and weapons in `Defs`

Replace the project’s `units.json` with the [Chapter 8 catalog](outpost/chapter-08/units.json). Every kind now has `hp`. Workers and soldiers also have damage, range, windup and cooldown fields. Here is the complete worker record.

```json
{
  "@id": "urn:robos:outpost:unit:worker",
  "@type": "robos:OutpostUnitDefinition",
  "id": "worker",
  "building": false,
  "radius": 0.5,
  "speed": 6.0,
  "cost": 50,
  "supply": 1,
  "seconds": 12.0,
  "hotkey": "Q",
  "builds": [
    "depot",
    "barracks"
  ],
  "trains": [],
  "hp": 40,
  "damage": 5,
  "range": 0.2,
  "windup": 0.2,
  "cooldown": 1.5
}
```

The worker must get almost within contact range. The soldier can hit from five map units away. Windup is the time before damage lands, and cooldown is the time after the hit before another windup can start. The Base, Depot and Barracks have health and no weapon. Use the existing `Defs.KINDS` lookup to read the new fields.

### Step 2: Someone across the ridge

The computer plays team 2. It needs crystal and supply like you, so `start` creates both players:

```gdscript
	players = {
		1: {"crystal": START_CRYSTAL, "supply_used": 0, "supply_cap": 0},
		2: {"crystal": START_CRYSTAL, "supply_used": 0, "supply_cap": 0},
	}
```

At the end of `_setup_map`, build its side as a mirror image of yours:

```gdscript
	# The computer's start, east of the ridge: a mirror image, minus the soldiers.
	for i in 7:
		add_crystal(Vector2(59.0 - absf(i - 3) * 0.7, 14 + i * 2))
	for i in 4:
		spawn_unit("worker", 2, Vector2(45, 17 + i * 2))
	spawn_unit("base", 2, Vector2(49, 20))
```

The computer starts without soldiers, which gives you a head start while you learn to fight.

In `main.gd`, add `const ENEMY_TEAM := 2` and a red `ENEMY_TINT` next to the other colours, and tint everything that isn't yours:

```gdscript
	var color: Color = COLORS[unit.kind]
	if unit.team != PLAYER_TEAM:
		color = color.lerp(ENEMY_TINT, 0.6)
	view.setup(color, Defs.KINDS[unit.kind].radius)
```

`lerp` blends two colours; 0.6 means "mostly red, but still recognisable". Run it and scroll right: a pinkish base and four orange workers stand east of the ridge. You can't select them, because `_unit_at` only looks at your team.

### Step 3: A shot, one tick at a time

Here is the heart of the chapter. Start with the gap between two units, which is the centre distance minus both radii:

```gdscript
## The space between two units' edges: centre distance minus both radii.
func _gap(a: Dictionary, b: Dictionary) -> float:
	return a.pos.distance_to(b.pos) - Defs.KINDS[a.kind].radius - Defs.KINDS[b.kind].radius
```

`_fight` is what a unit does every tick it wants to hit something. Out of range, it walks closer. In range, it stops and, if the weapon has rested, starts the windup:

```gdscript
## Walks until the target is in range, then starts a shot, as long as the
## weapon has cooled down.
func _fight(unit: Dictionary, target: Dictionary) -> void:
	var kind: Dictionary = Defs.KINDS[unit.kind]
	if _gap(unit, target) > kind.range:
		var reach: float = kind.range + kind.radius + Defs.KINDS[target.kind].radius
		_walk(unit, target.pos, reach)
		return
	unit.path = []
	if unit.cooldown == 0:
		unit.windup = maxi(ticks_for(kind.windup), 1)
		unit.aim = target.id
```

`_walk` measures from centre to centre, so the reach it's given adds both radii back on. The windup is at least one tick, so even a very fast weapon aims for a moment.

`_wind_up` counts the windup down. When it reaches zero, the weapon goes on cooldown and the hit lands, if the target is still alive:

```gdscript
## Counts the windup down. When it reaches zero the hit lands (if the target
## is still alive) and the cooldown starts.
func _wind_up(unit: Dictionary) -> void:
	unit.windup -= 1
	if unit.windup > 0:
		return
	var kind: Dictionary = Defs.KINDS[unit.kind]
	unit.cooldown = ticks_for(kind.cooldown)
	if units.has(unit.aim) and units[unit.aim].hp > 0:
		var target: Dictionary = units[unit.aim]
		target.hp -= kind.damage
		shot_fired.emit(unit, target)
```

Add the new signal at the top of `sim.gd`, with two more you'll need soon:

```gdscript
signal shot_fired(attacker: Dictionary, target: Dictionary)
signal unit_removed(id: int)
signal match_over(winner: int)
```

Now the start of `_step_unit`. Every tick, the cooldown ticks down. A unit that is aiming does nothing else. And a unit with no orders looks for an enemy within its weapon's range and fights it, without chasing:

```gdscript
func _step_unit(unit: Dictionary) -> void:
	if unit.cooldown > 0:
		unit.cooldown -= 1
	if unit.windup > 0:
		_wind_up(unit)
		return   # a unit stands still while it aims
	if unit.orders.is_empty():
		# Idle units shoot at anything in range, but don't chase it.
		var target := _nearest_enemy(unit, Defs.KINDS[unit.kind].range)
		if not target.is_empty():
			_fight(unit, target)
		return
```

`_nearest_enemy` is a plain search over all units:

```gdscript
## The closest living enemy no further than reach from the unit, edge to edge.
func _nearest_enemy(unit: Dictionary, reach: float) -> Dictionary:
	var best := {}
	var best_gap := INF
	for id in units:
		var other: Dictionary = units[id]
		if other.team == unit.team or other.hp <= 0:
			continue
		var gap := _gap(unit, other)
		if gap <= reach and gap < best_gap:
			best = other
			best_gap = gap
	return best
```

Work out what that means for a soldier. At 20 ticks a second, a 0.05 second windup rounds to 1 tick and a 0.6 second cooldown is 12 ticks. The cooldown starts when the hit lands, and the next windup can't begin until it is back to zero, so a soldier hits once every 13 ticks, a bit under two hits a second. A worker has 40 health and a hit does 6, so it takes 7 hits to kill one.

Last, one line in `_give_order`: a new order throws away a shot that hasn't landed. Add it where the old orders are cleared:

```gdscript
		unit.orders.clear()
		unit.path = []
		unit.windup = 0   # a new order cancels a shot that hasn't landed yet
```

Run it. Move your soldiers through the gap and stop them just short of the enemy workers. Once they stand still within 5 units, they start shooting. You can't see it yet. The next step draws it.

### Step 4: See the shots

A shot happens inside one tick, so there is nothing to animate in the simulation. What the player sees is a decoration the view adds when it hears `shot_fired`: a thin line from shooter to target that disappears after a moment. Shooters often stand still for a second between shots, so a line that lasts 120 milliseconds reads as a flash.

In `main.tscn`, add a `MeshInstance3D` under `Main` called `Tracers`, set up exactly like `PathLines` in Chapter 6: a new `ImmediateMesh`, and an unshaded material, this time a pale yellow. In `main.gd`, add `@onready var tracers: MeshInstance3D = $Tracers`, a list of shots still on screen, `var _shots: Array[Dictionary] = []`, and `const TRACER_MS := 120`. Connect the signal in `_ready` with `Sim.shot_fired.connect(_on_shot_fired)`, and remember each shot:

```gdscript
func _on_shot_fired(attacker: Dictionary, target: Dictionary) -> void:
	var until := Time.get_ticks_msec() + TRACER_MS
	_shots.append({"from": attacker.pos, "to": target.pos, "until": until})
```

Every frame, drop the old ones and draw the rest. Call this from `_process`, after `_draw_paths()`:

```gdscript
## Each shot is a short line from the shooter to the target that fades fast.
func _draw_tracers() -> void:
	var lines: ImmediateMesh = tracers.mesh
	lines.clear_surfaces()
	var now := Time.get_ticks_msec()
	_shots = _shots.filter(func(shot): return shot.until > now)
	if _shots.is_empty():
		return   # an ImmediateMesh surface can't be empty
	lines.surface_begin(Mesh.PRIMITIVE_LINES)
	for shot in _shots:
		lines.surface_add_vertex(Map.to_world(shot.from, 1.0))
		lines.surface_add_vertex(Map.to_world(shot.to, 1.0))
	lines.surface_end()
```

`PRIMITIVE_LINES` takes vertices in pairs, one line per pair, so all the shots are one surface. The timer uses the real clock, not ticks: the line is decoration, and how long it lingers has no effect on the match.

Run it and walk up to the enemy workers again. Yellow flashes jump from your soldiers to a worker. But the worker doesn't die. Its health goes below zero, and it keeps on mining.

### Step 5: Attack and attack-move orders

Before fixing death, give the player two real orders. An **attack** order names one enemy and lasts until it's dead. An **attack-move** order is a move that stops to fight anything within sight on the way, then carries on. Players use it all the time, because a plain move walks straight past enemies while getting shot.

Add `const SIGHT := 8.0` at the top of `sim.gd`. In `_apply_command`, an attack-move is set up exactly like a move, and an attack gets its own function:

```gdscript
	match command.type:
		"move", "attack_move":
			_order_move(command, command.target)
		"attack":
			_order_attack(command)
```

In `_order_move`, give the order the command's own type instead of always `"move"`, so the spread-out group keeps whichever kind of move it was given:

```gdscript
			_give_order(unit, {"type": command.type, "target": target + offset}, command.queue)
```

```gdscript
func _order_attack(command: Dictionary) -> void:
	for id in command.ids:
		if _owns(command, id) and not is_building(units[id]):
			_give_order(units[id], {"type": "attack", "enemy": command.enemy}, command.queue)
```

Then teach `_step_unit` the two new orders, next to `"move"`:

```gdscript
		"attack":
			if units.has(order.enemy) and units[order.enemy].hp > 0:
				_fight(unit, units[order.enemy])
			else:
				unit.orders.pop_front()   # it's dead: the order is done
		"attack_move":
			var enemy := _nearest_enemy(unit, SIGHT)
			if not enemy.is_empty():
				_fight(unit, enemy)
			elif _walk(unit, order.target, 0.0):
				unit.orders.pop_front()
```

There's one problem with chasing. In Chapter 6, `_walk` plans a route once and follows it to the end. But an enemy worker walks around, and an attack-moving soldier switches between the enemy and its destination. So `_walk` must notice when it's been given a different target. That is what the `goal` field from Step 1 is for: it remembers where the current route leads, and if the target is more than a unit away from that, `_walk` plans again:

```gdscript
	if unit.path.is_empty() or unit.goal.distance_to(target) > 1.0:
		# No route yet, or the target has moved since this route was planned.
		unit.path = nav.find_path(unit.pos, target)
		unit.goal = target
		if unit.path.is_empty():
```

You can't send these orders from the mouse yet; Step 8 does that.

### Step 6: Death and cleanup

A unit whose health is zero or below is dead, but it stays in `units` until the end of the tick. The unit loop in `step()` skips it, and afterwards `_remove_dead` takes it away and tells everyone:

```gdscript
	var ids := units.keys()
	ids.sort()
	for id in ids:
		var unit: Dictionary = units[id]
		if unit.hp <= 0:
			continue   # killed earlier in this tick
		unit.prev_pos = unit.pos
		if is_building(unit):
			_step_building(unit)
		else:
			_step_unit(unit)
	_remove_dead()
	ids = units.keys()
	ids.sort()
	_separate(ids)
	_count_supply()
	_check_victory()
	tick += 1
```

The list of IDs is rebuilt after the cleanup, because `_separate` must not push units that no longer exist. And because supply is counted from scratch at the end of each tick (Chapter 7), a dead soldier frees its supply, and a destroyed depot takes its supply away, with no extra code.

```gdscript
## Takes away everything that died this tick.
func _remove_dead() -> void:
	for id in units.keys():
		var unit: Dictionary = units[id]
		if unit.hp > 0:
			continue
		units.erase(id)
		if is_building(unit):
			nav_dirty = true   # its ground is walkable again
		unit_removed.emit(id)
```

`units.keys()` makes a copy of the keys, so erasing while looping over it is safe.

The view must forget a removed unit everywhere it remembers it: its node, the selection and the control groups. In `main.gd`, connect `Sim.unit_removed.connect(_on_unit_removed)` in `_ready` and add:

```gdscript
## A unit or building died. Forget it everywhere before its node goes.
func _on_unit_removed(id: int) -> void:
	if selected.has(id):
		selected.erase(id)
		set_selection(selected.duplicate())
	for number in groups:
		groups[number].erase(id)
	unit_views[id].queue_free()
	unit_views.erase(id)
```

`queue_free` deletes the node at the end of the frame, which is the safe way to delete a node from inside a signal.

Run it and walk your soldiers up to the enemy workers. After a few flashes, a worker disappears.

### Step 7: Win or lose

The match is over when only one team still has buildings:

```gdscript
## The match ends when only one team still has buildings.
func _check_victory() -> void:
	var standing := {}
	for id in units:
		if is_building(units[id]):
			standing[units[id].team] = true
	if standing.size() == 1 and winner == 0:
		winner = standing.keys()[0]
		running = false
		match_over.emit(winner)
```

Add `var winner := 0` next to `running`, and set it back to 0 in `start`. When `running` is false, `_process` stops stepping, so the world freezes where it ended. Add the winner to `state_hash`, so the determinism test also checks who won:

```gdscript
	var parts := [tick, winner, players]
```

For the announcement, add a `Label` called `Banner` under `UI`. Set its layout to **Full Rect**, **Horizontal Alignment** and **Vertical Alignment** to **Center**, the font size to 64 with a black outline, and untick **Visible**. Labels ignore the mouse already, so it won't catch clicks. Connect `Sim.match_over.connect(_on_match_over)` and show it:

```gdscript
func _on_match_over(winner: int) -> void:
	banner.text = "Victory!" if winner == PLAYER_TEAM else "Defeat"
	banner.visible = true
```

Run it, walk your soldiers to the enemy base and leave them there. Idle soldiers fire at the nearest enemy in range, and when the workers are gone that's the base. With 1000 health it takes three soldiers a little while, then "Victory!" fills the screen.

### Step 8: Attack from the mouse

StarCraft has a **smart right-click**: on the ground it moves, on a crystal it mines, on an enemy it attacks. Your `_right_click` already does the first two. Move the decision into its own function, because the minimap will need it too, and add the enemy case:

```gdscript
## The "smart" order for a spot: attack the enemy there, mine the crystal
## there, or else just move there.
func _order_at(target: Vector2, shift: bool) -> void:
	var command := {
		"type": "move",
		"team": PLAYER_TEAM,
		"ids": selected.duplicate(),
		"target": target,
		"queue": shift,
	}
	var enemy := _unit_at(target, ENEMY_TEAM)
	var crystal := _crystal_at(target)
	if enemy != 0:
		command.type = "attack"
		command.enemy = enemy
	elif crystal != -1:
		command.type = "harvest"
		command.crystal = crystal
	Sim.issue_command(command)
```

`_unit_at` gets a `team` parameter with your team as the default, so the old calls don't change: `func _unit_at(map_point: Vector2, team := PLAYER_TEAM) -> int:`, and compare `unit.team == team` inside. `_right_click` now ends with `_order_at(target, shift)` and the marker.

Attack-move is two inputs: press A, then left-click. Add `var aiming := false`. In `_use_hotkey`, A starts aiming for anything that isn't a building:

```gdscript
	if key == "A" and not kind.building:
		aiming = true
		placing = ""
		return
```

In `_unhandled_input`, a left press while aiming goes to `_aim_at` instead of starting a selection, right next to the check for `placing`:

```gdscript
			elif event.pressed and aiming:
				_aim_at(event.position, event.shift_pressed)
```

```gdscript
## The left-click after A: attack the enemy under the mouse, or, on empty
## ground, attack-move there and fight anything met on the way.
func _aim_at(screen_pos: Vector2, shift: bool) -> void:
	aiming = false
	var target := camera_rig.screen_to_map(screen_pos)
	var command := {
		"type": "attack_move",
		"team": PLAYER_TEAM,
		"ids": selected.duplicate(),
		"target": target,
		"queue": shift,
	}
	var enemy := _unit_at(target, ENEMY_TEAM)
	if enemy != 0:
		command.type = "attack"
		command.enemy = enemy
	Sim.issue_command(command)
	marker.position = Map.to_world(target)
```

Escape and right-click cancel aiming, just as they cancel placing a building: set `aiming = false` beside `placing = ""` in both. As a hint that the next click is special, `_process` switches the mouse to a crosshair while aiming:

```gdscript
	Input.set_default_cursor_shape(Input.CURSOR_CROSS if aiming else Input.CURSOR_ARROW)
```

Run it. Select your soldiers, press A and click beyond the enemy base. They walk through the gap and fight the first workers they meet, then the base, then carry on.

### Step 9: Health bars

Players need to see who is winning a fight without clicking on everything. Outpost draws a bar above every unit that is hurt or selected.

Bars are 2D, drawn on top of the 3D view. Godot lets you draw on any `Control` from code: when it needs drawing, the control emits its `draw` signal, and inside that you can call `draw_rect`, `draw_circle`, `draw_line` and friends on it. Calling `queue_redraw()` asks for another `draw` on the next frame.

Add a `Control` called `HealthBars` under `UI`. Set its layout to **Full Rect** and **Mouse > Filter** to **Ignore** (Chapter 4 explains why), and drag it to the top of `UI`'s children so it draws first, underneath the text. In `main.gd`, add the `@onready` variable and `const BAR_HEIGHT := 2.4`, then connect it in `_ready` with `health_bars.draw.connect(_draw_health_bars)`, and call `health_bars.queue_redraw()` in `_process`.

```gdscript
## A bar over every unit that is hurt or selected: red when nearly dead.
func _draw_health_bars() -> void:
	for id in Sim.units:
		var unit: Dictionary = Sim.units[id]
		var full: int = Defs.KINDS[unit.kind].hp
		if unit.hp >= full and not selected.has(id):
			continue
		var above: Vector3 = unit_views[id].position + Vector3.UP * BAR_HEIGHT
		if camera_rig.camera.is_position_behind(above):
			continue
		var center := camera_rig.camera.unproject_position(above)
		var width: float = 16.0 + Defs.KINDS[unit.kind].radius * 16.0
		var bar := Rect2(center.x - width / 2, center.y, width, 5)
		health_bars.draw_rect(bar, Color(0, 0, 0, 0.7))
		var left := float(unit.hp) / full
		bar.size.x *= left
		health_bars.draw_rect(bar, Color.RED.lerp(Color.GREEN, left))
```

The bar is placed above the unit's *view*, which has already been moved to the smoothed position for this frame, so bars glide with their units instead of jumping once a tick. `unproject_position` is the same "where on screen is this 3D point?" you used for box selection in Chapter 4. Bigger units get wider bars. The colour slides from green to red as health drops.

Run it and select your soldiers: three green bars. Start a fight and watch the enemy's bars appear and turn red.

### Step 10: A command card

In Chapter 7 the keys were listed in the text at the top. RTS games put them on a grid of buttons, the **command card**, so new players can click instead of remembering keys. Outpost's is one row.

Add an `HBoxContainer` called `CommandCard` under `UI`. Anchor it to the bottom-right corner (**Anchor Preset > Bottom Right**), set **Grow Direction > Horizontal** to **Begin** so it grows to the left, and set its **Mouse > Filter** to **Ignore**, so only the buttons catch clicks. Then rebuild it whenever the selection changes, by calling `_fill_command_card()` at the end of `set_selection`:

```gdscript
## One button for each order the first selected unit understands.
## A button does exactly what its key does.
func _fill_command_card() -> void:
	for button in command_card.get_children():
		button.queue_free()
	if selected.is_empty():
		return
	var kind: Dictionary = Defs.KINDS[Sim.units[selected[0]].kind]
	if not kind.building:
		_add_button("A", "Attack")
	for option in kind.builds + kind.trains:
		_add_button(Defs.KINDS[option].hotkey, "%s\n%d" % [option.capitalize(), Defs.KINDS[option].cost])


func _add_button(key: String, label: String) -> void:
	var button := Button.new()
	button.text = "[%s] %s" % [key, label]
	button.custom_minimum_size = Vector2(110, 64)
	button.focus_mode = Control.FOCUS_NONE   # leave the keyboard to the game
	button.pressed.connect(_use_hotkey.bind(key))
	command_card.add_child(button)
```

`_use_hotkey.bind(key)` makes a new callable that calls `_use_hotkey` with `key` filled in, so pressing the button does exactly what pressing the key does. There is one path for both, and they can't disagree.

Run it and select a worker. Three buttons appear in the corner: Attack, Depot 100 and Barracks 150. Click Barracks and the green ghost follows the mouse, as if you had pressed B.

### Step 11: A minimap

The map is wider than the screen. A **minimap** shows all of it, small, in a corner: where your units are, where the enemy is, and which part the camera is looking at. Clicking it moves the camera; right-clicking it sends your selection there.

Add a `Control` called `Minimap` under `UI`. Anchor it bottom-left, make it 192 by 120 pixels (the map is 64 by 40, so 3 pixels per map unit) a little in from the corner, and tick **Clip Contents** so nothing draws outside it. Leave its mouse filter at **Stop**: clicks on the minimap belong to the minimap. Add `const MINIMAP_SCALE := 3.0` and connect two signals in `_ready`:

```gdscript
	minimap.draw.connect(_draw_minimap)
	minimap.gui_input.connect(_on_minimap_input)
```

Call `minimap.queue_redraw()` in `_process` too. Drawing is the whole map multiplied by 3:

```gdscript
## The whole map, small, in the corner: rocks, crystals, every unit as a dot,
## and a white outline around the part the camera can see.
func _draw_minimap() -> void:
	minimap.draw_rect(Rect2(Vector2.ZERO, minimap.size), Color(0.12, 0.17, 0.1))
	for rock in Sim.rocks:
		minimap.draw_circle(rock.pos * MINIMAP_SCALE, rock.radius * MINIMAP_SCALE, ROCK_COLOR)
	for crystal in Sim.crystals:
		minimap.draw_circle(crystal.pos * MINIMAP_SCALE, 2.0, CRYSTAL_COLOR)
	for id in Sim.units:
		var unit: Dictionary = Sim.units[id]
		var color := Color.LIME if unit.team == PLAYER_TEAM else Color.RED
		var size := maxf(Defs.KINDS[unit.kind].radius * MINIMAP_SCALE, 2.0)
		minimap.draw_circle(unit.pos * MINIMAP_SCALE, size, color)
	var screen := get_viewport().get_visible_rect().size
	var view := PackedVector2Array()
	for corner in [Vector2.ZERO, Vector2(screen.x, 0), screen, Vector2(0, screen.y), Vector2.ZERO]:
		var seen := camera_rig.screen_to_map(corner).clamp(Vector2.ZERO, Map.SIZE)
		view.append(seen * MINIMAP_SCALE)
	minimap.draw_polyline(view, Color.WHITE)
```

The outline uses `screen_to_map` from Chapter 3 on the four corners of the screen. Because the camera is tilted, it's a trapezoid, wider at the far edge, just like StarCraft's. The top corners can land far beyond the map, so each point is clamped to the map's edges.

`gui_input` gives the minimap its own mouse events, with positions measured from its top-left corner. Dividing by the scale turns them into map points:

```gdscript
## Left-click or drag on the minimap moves the camera there.
## Right-click gives the selected units the same order as on the map.
func _on_minimap_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed:
		var map_point: Vector2 = event.position / MINIMAP_SCALE
		if event.button_index == MOUSE_BUTTON_LEFT:
			camera_rig.position = Map.to_world(map_point)
		elif event.button_index == MOUSE_BUTTON_RIGHT and not selected.is_empty():
			_order_at(map_point, event.shift_pressed)
	elif event is InputEventMouseMotion and event.button_mask & MOUSE_BUTTON_MASK_LEFT:
		camera_rig.position = Map.to_world(event.position / MINIMAP_SCALE)
```

Moving the rig is all panning takes, because the camera always looks at the rig (Chapter 3). Run it: green dots on the left, red on the right, and the white outline follows as you pan with the arrow keys. Click the red side and the camera jumps there.

### Step 12: A tiny enemy

The computer player is the last piece. The rule that matters more than anything else in this step: **the computer plays by the same rules as you.** It may read the game state, but it changes it only through `issue_command`, the same door your mouse uses. It can't conjure crystal or move a unit directly. That keeps it fair, keeps it inside the tick and keeps the determinism test honest.

Make a new script, `enemy_ai.gd`. Like `Nav`, it's a `RefCounted` with a class name:

```gdscript
class_name EnemyAI
extends RefCounted
## A tiny computer player. It reads the game state, as anyone may, and it
## acts only through issue_command(), exactly like the player's mouse.
## It keeps no memory of its own: every decision comes from what it sees.

const THINK_TICKS := 20       # it decides once a second
const WORKERS_WANTED := 8
const WAVE_SIZE := 6          # soldiers it gathers before it attacks
const GUARD_RADIUS := 14.0    # enemies this close to its base get attacked
```

It needs to know which simulation to read and which team it plays. `_init` runs when you write `EnemyAI.new(...)`, and stores both:

```gdscript
var sim: Node
var team: int


func _init(game: Node, my_team: int) -> void:
	sim = game
	team = my_team
```

It thinks once a second. Each time, it sorts its own units by kind and works through four short jobs:

```gdscript
func think() -> void:
	var mine := {}
	for kind in Defs.KINDS:
		mine[kind] = []
	for id in sim.units:
		var unit: Dictionary = sim.units[id]
		if unit.team == team:
			mine[unit.kind].append(unit)
	if mine.base.is_empty():
		return   # without a base there is nothing left to plan
	var base: Dictionary = mine.base[0]
	_keep_mining(mine.worker, base)
	_build(mine, base)
	_train(mine)
	_use_army(mine.soldier, base)


func _command(fields: Dictionary) -> void:
	fields.merge({"team": team, "queue": false})
	sim.issue_command(fields)
```

`_keep_mining` sends any idle worker to the crystal nearest the base. `_train` asks the base for workers until there are eight, and the barracks for soldiers, one at a time. `_build` places one building at a time: a barracks first, then a depot whenever supply is about to run out. It tries a few spots around the base, mirrored so they face the middle of the map, and uses the first one `site_is_clear` accepts:

```gdscript
	var me: Dictionary = sim.players[team]
	var kind := ""
	if mine.barracks.is_empty():
		kind = "barracks"
	elif me.supply_cap - me.supply_used < 2:
		kind = "depot"
	if kind == "" or mine.worker.is_empty() or me.crystal < Defs.KINDS[kind].cost:
		return
	var toward_middle := signf(Map.SIZE.x / 2 - base.pos.x)
	for spot in SITES:
		var site: Vector2 = base.pos + Vector2(spot.x * toward_middle, spot.y)
		if sim.site_is_clear(kind, site):
			_command({"type": "build", "ids": [mine.worker[0].id], "kind": kind, "target": site})
			return
```

`SITES` is a list of offsets from the base, such as `Vector2(4, -7)`. Checking the crystal first isn't required, because the simulation would refuse anyway, but it saves the computer from asking. When the simulation does refuse, it emits `rejected` with team 2, and the team check you wrote in Chapter 7 keeps the message off your screen.

The army is the part you'll feel. Idle soldiers defend the base if anything of yours comes near it. Otherwise they wait at home until there are six of them and attack-move to your first building. Soldiers already out on the map keep going:

```gdscript
func _use_army(soldiers: Array, base: Dictionary) -> void:
	var home := []
	var away := []
	for soldier in soldiers:
		if soldier.orders.is_empty():
			if soldier.pos.distance_to(base.pos) < GUARD_RADIUS:
				home.append(soldier.id)
			else:
				away.append(soldier.id)
	var threat := _enemy_near(base.pos)
	var goal := threat if not threat.is_empty() else _enemy_building()
	if goal.is_empty():
		return
	if threat.is_empty() and home.size() < WAVE_SIZE:
		home.clear()   # not enough of them to attack yet
	if not (home + away).is_empty():
		_command({"type": "attack_move", "ids": home + away, "target": goal.pos})
```

The AI keeps no plan between thoughts. It doesn't remember "I'm attacking"; it sees idle soldiers far from home and sends them on. That makes it easy to read and hard to confuse, and it's why one line in the simulation is enough to run it. In `sim.gd`, add `var ais: Array[EnemyAI] = []`, create the opponent in `start` with `ais = [EnemyAI.new(self, 2)]`, and let it think at the top of `step()`, just before the commands are applied:

```gdscript
	if tick % EnemyAI.THINK_TICKS == 0:
		for ai in ais:
			ai.think()
```

Because it thinks inside the tick, its commands are applied on the same tick, in the same order, every time. Run the game and do nothing for a few minutes. Red workers mine, a barracks goes up across the ridge, soldiers gather, and then six of them come through the gap.

### Step 13: Test it

Two tests. The first, `tests/combat_test.gd`, checks the numbers from Step 3. It clears `ais` so the enemy stands still, orders soldier 5 to attack enemy worker 9 and records the tick of every hit. Then it sends all three soldiers to attack-move into the enemy base and checks that you win. Run it as before:

```
godot --headless --script res://tests/combat_test.gd
```

```
Tick 66: the worker is hit, 34 hp left
Tick 79: the worker is hit, 28 hp left
Tick 92: the worker is hit, 22 hp left
Tick 105: the worker is hit, 16 hp left
Tick 118: the worker is hit, 10 hp left
Tick 131: the worker is hit, 4 hp left
Tick 144: the worker is hit, -2 hp left
Winner: team 1 on tick 1000
PASS: soldiers fight and win
```

Thirteen ticks between hits and seven hits to kill, as worked out in Step 3.

The second is the determinism test, and it gets much stronger. One line lets the same AI play your side too:

```gdscript
	sim.ais.append(EnemyAI.new(sim, 1))   # the same AI can play your side too
```

The test plays a whole match between the two computer players, once at 30 frames a second and once at 144, and compares the final state:

```
Team 1 won on tick 5134 (4:16), state 1227095723
Team 1 won on tick 5134 (4:16), state 1227095723
PASS: both matches ended the same way
```

Four minutes of mining, building, training and fighting, and the two runs agree on every number. Team 1 wins because it starts with three soldiers. Your Chapter 6 and 7 tests still pass too, once they clear `ais` and count only team 1's units, so the computer doesn't wander into them.

## Peek at Starfall

Starfall's Rifleman is your soldier with a longer gun. In [`config/units.json`](../config/units.json) it has 45 health, like yours, and its R-9 Carbine does 6 damage with a 0.05 second windup. It reaches 12.5 units and fires every 0.61 seconds.

![A Rifleman attack starts with target selection and a queued order. Fixed ticks advance the windup and resolve damage. The projectile_fired signal then creates a tracer and bursts that fade over rendered frames.](images/rifleman-combat.png)

The windup starts in `_begin_attack_on`, in [`scripts/engine/SimEngine.gd`](../scripts/engine/SimEngine.gd). Here is how it ends:

```gdscript
	if u["weapon_cooldown"] > 0.0:
		return
	var wpn := _active_weapon(u, target)
	if not _weapon_can_hit(wpn, target) or _edge_distance(u, target) < float(wpn.get("min_range", 0.0)):
		return
	if u.unit_type == "sporeburst":
		_detonate_sporeburst(u, target.tag)
		return
	var atk_speed_mult := _attack_speed_multiplier(u)
	u["attack_state"] = "windup"
	u["attack_target_tag"] = target["tag"]
	u["windup_weapon"] = wpn
	u["attack_windup_duration"] = float(wpn.get("damage_point", 0.08)) / atk_speed_mult
	u["attack_state_timer"] = u["attack_windup_duration"]
```

That's your `_fight`: wait for the cooldown, remember the target (Starfall calls an ID a *tag*), and start the windup timer. Starfall needs more because it has more kinds of weapon. Some units have two weapons and pick one per target, some can't fire at things too close, one explodes instead of firing, and speed-up abilities shorten the windup. `_edge_distance`, a few thousand lines earlier, is your `_gap`, clamped so it's never negative.

The end of the match is `_check_match_result`. It counts each player's living structures and finishes the match when either count reaches zero, the same rule as your `_check_victory`.

## When it goes wrong

**The game stops with an error about a missing key the moment a selected unit dies.** Something still uses an ID that `Sim.units` no longer has, usually `_draw_paths` or `_describe` reading `Sim.units[id]` for each selected unit. Check that `_on_unit_removed` is connected and removes the ID from `selected` (through `set_selection`) before the next frame draws.

**Soldiers walk right up to the target but never fire.** They're chasing with the wrong reach. `_gap` measures edge to edge, but `_walk` measures centre to centre, so the reach passed to `_walk` must be the range *plus both radii*. With just the range, the soldier stops a radius short of being in range, every tick, forever.

**After clicking a button, pressing a key repeats the button.** The button took the keyboard focus, and Space or Enter "presses" whatever has focus. Every button needs `focus_mode = Control.FOCUS_NONE`.

**The determinism test fails after you change the AI.** The AI used something outside the simulation: `randf()` instead of `sim.rng`, the clock, or a list it kept between thoughts and filled in a different order. Everything the AI decides must come from the simulation's state, read during the tick.

## Try it yourself

1. **Pull the workers.** When an enemy reaches the computer's base and it has fewer than three soldiers, StarCraft players send their workers to fight. In `_use_army`, when there is a threat and `home` is short, add the IDs of the workers within `GUARD_RADIUS` to the attack-move. Afterwards, `_keep_mining` sends them back to work on its own, because they'll be idle.
2. **Shoot the shooters first.** Idle soldiers fire at the nearest enemy, even a building, while enemy soldiers shoot at them. Give `_nearest_enemy` a preference: skip buildings while any enemy unit is within reach, and only fall back to a building when there isn't one. Watch the difference when your three soldiers meet the computer's first wave next to its barracks.

## Recap and what's next

A shot is a small timer in the simulation: walk until the gap between edges is within range, aim for the windup, apply the damage, rest for the cooldown. The view hears `shot_fired` and draws a flash that has no effect on the game. Dead units stay until the end of the tick, then `_remove_dead` takes them away and `unit_removed` tells the view to forget them everywhere. The match ends when one team has no buildings. Health bars, the command card and the minimap are drawn by the view from the same state; the buttons share one path with the keys, and the minimap's right-click shares one with the map's. And the computer player is just another source of commands, so a whole match between two of them still comes out the same every time.

That's Outpost: a small but complete RTS that you built yourself, from an empty project. Starfall Command is the same game grown much larger, and you now know what every part of it is for. In Chapter 9 you'll open Starfall's project and find each piece you built (the camera, selection, the tick and the command queue, pathfinding, the economy and combat) in its files, under the names Starfall gives them.
