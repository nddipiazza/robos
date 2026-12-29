# Chapter 10 — Follow a right-click through Starfall

In Chapter 9 you put Outpost and Starfall side by side and found where each of your systems lives in Starfall's code. That was a map. In this chapter you'll walk one route on it, with the game running.

The route is the one you know best: select a unit, right-click the ground, and watch it walk there. You built that path yourself in Outpost, one chapter at a time:

1. `main.gd`'s `_unhandled_input` passed the right button to `_right_click`, which asked `camera_rig.screen_to_map` for the ground point under the mouse (Chapters 3 and 4).
2. `_order_at` turned the click and your `selected` IDs into a command: move, attack or harvest, depending on what was under the cursor (Chapters 4, 7 and 8).
3. `Sim.issue_command` appended the command to `command_queue`, and the next `step()` handed it to `_apply_command`, which wrote an order into each unit's `orders` list with `_give_order` (Chapter 5).
4. Each tick after that, `_step_unit` called `_walk`, which asked `nav.find_path` for a route and followed it until the unit was close enough, and `_separate` kept units from overlapping (Chapter 6).
5. `main.gd`'s `_process` drew each unit view between its `prev_pos` and `pos`, using `Sim.alpha()` (Chapter 5).

Starfall does the same five things. This time you won't read about them. You'll stop the game at each one with the debugger and look at the data as it passes through.

## What you'll learn

- How to stop a large game at the exact moment that matters, even when the same function runs for hundreds of units.
- How to read the call stack to see who called whom, and how to look at a caller's variables.
- How to inspect unit dictionaries, order lists and paths while the game is frozen.
- The full route of a Starfall move order, from the mouse to the 3D model, and how each stop matches a step in Outpost.
- Where to look when a click is ignored, an order is rejected, or a unit goes somewhere you didn't expect.

## The idea: one click, separate call stacks

Before you start, here is the most useful thing this chapter will show you.

When you right-click, Godot calls `_unhandled_input` in [`RTSMain.gd`](../scripts/RTSMain.gd), and a chain of function calls follows. That chain ends by writing a new order into a unit's `orders` list. Then the chain returns, and the click is over. The unit hasn't moved at all yet.

A moment later, `SimEngine` runs its next tick. That's a completely separate chain of calls. It starts from `SimEngine._process`, not from the mouse. It finds the order in the unit's list and moves the unit a little. Later still, when Godot draws the next frame, a third chain reads the unit's new position and moves its 3D model.

So a right-click turns into separate call stacks joined by shared data: the order dictionary, and then the unit's record. Outpost worked the same way, with `command_queue` as the meeting point. You'll see each stack in the debugger, and you'll see that none of them ever calls another.

## Getting ready

You need Starfall running from the editor, because breakpoints only work when Godot started the game.

1. Open Starfall in Godot, as in Chapter 1, and press **F5** (or the Play button) to run it.
2. Start a skirmish on Frontier Hunters, the same way you did in Chapter 1.
3. When the match starts, **left-click one Pioneer** to select it. It's probably mining crystal, because skirmish Pioneers start the match with a harvest order.

Don't right-click yet. First you'll set the trap.

Keep the Debugger panel in view at the bottom of the editor, on its **Stack Trace** tab. You used it in Chapter 2. The left side lists the stack frames, the function calls that led to the current line, newest at the top. The right side shows the variables: **Locals** for the current function, **Members** for the script's own variables. Dictionaries and arrays have a small arrow you can click to open them.

One warning before you start. When the game stops at a breakpoint, the game window freezes completely. That's expected. Click **Continue** in the Debugger panel to let it run again.

## Stop 1: The click arrives

Open [`scripts/RTSMain.gd`](../scripts/RTSMain.gd) and find `_on_mouse_button`. Use the method list on the left of the script editor, or **Ctrl+F**. This function receives every mouse button press and release over the battlefield.

Scroll to the end of the function. The last two lines handle the right button:

```gdscript
# scripts/RTSMain.gd, end of _on_mouse_button()
elif mb.button_index == MOUSE_BUTTON_RIGHT and mb.pressed:
	_context_click(screen_to_world(mpos), mb.shift_pressed, mpos)
```

Click in the gutter left of the `_context_click(...)` line to put a breakpoint there. Put it on that line, not on the `func` line at the top. Left-clicks also go through `_on_mouse_button`, and a breakpoint at the top would stop the game every time you selected something.

Now switch to the game window and right-click some open ground near your Pioneer. Pick a spot well away from the crystal fields; you'll see why at Stop 2.

The game freezes and the editor shows the line.

[![Godot stopped on the call to _context_click. Stack Frames shows _on_mouse_button above _unhandled_input, and Locals shows mb and the x and y components of mpos.](images/starfall-right-click-debugger.webp)](images/starfall-right-click-debugger.webp)

*At Stop 1, the gutter marks the paused line. Select a frame on the left to inspect its variables in **Locals**.*

Look at the stack frames:

```text
0 - res://scripts/RTSMain.gd - at function: _on_mouse_button
1 - res://scripts/RTSMain.gd - at function: _unhandled_input
```

(Godot also shows a line number after each file name. They're left out here because they change whenever the file is edited.)

Godot called `_unhandled_input`, which handed mouse buttons to `_on_mouse_button`. In Locals, open `mb`, the mouse event. You'll see `button_index` and `shift_pressed`. `mpos` is the click position in screen pixels.

Look at what happens on the breakpoint line. `screen_to_world(mpos)` turns the screen pixel into a point on the map. It's the ray-to-ground you wrote in Chapter 3, and Chapter 9 showed you its terrain-walking version in [`RTSWorld3D.gd`](../scripts/RTSWorld3D.gd). The result goes to `_context_click`, together with whether Shift was held.

Scroll up through `_on_mouse_button` and notice how much of it is about *not* reaching this line. The mouse wheel zooms and returns. The middle button starts a camera drag and returns. A click on the HUD at the bottom of the screen (the check against `HUD_TOP`) never reaches the battlefield. In `_unhandled_input`, even earlier, an open menu or a confirmation dialog swallows the click. Outpost has a small version of this: your `_right_click` returns early if you were placing a building or aiming an attack, or if nothing is selected. Starfall just has more of these guards.

**Outpost step:** `_unhandled_input` → `_right_click`, and `camera_rig.screen_to_map` for the ground point.

Click **Continue**.

## Stop 2: Deciding what the click means

A right-click in an RTS means different things depending on what's under the cursor. On open ground it's "move". On an enemy it's "attack". On a crystal field, for a worker, it's "go mine that".

`_context_click` is short. It first checks for a pending ability: if you had clicked an ability button and were choosing a target, a right-click cancels that and stops. Otherwise it passes everything on to `_issue_smart_right_click`, which makes the decision.

Find `_issue_smart_right_click` in [`RTSMain.gd`](../scripts/RTSMain.gd) and put a breakpoint on this line near its start:

```gdscript
var target := _order_target_at(wpos, screen)
```

Right-click the ground again. The game stops at Stop 1 first; click **Continue** and it stops here.

Look at Locals. `own` is an array of dictionaries: the selected units you own, from `selected_owned()`. Open it and open the first entry. That's your Pioneer's full unit record, the same kind you met in Chapter 9. Find `tag` and write it down; you'll need it at Stop 5. Open `orders` and you'll see the harvest order it was working on.

`tags` is just the tag numbers, and `wpos` is the map point from Stop 1.

Click **Step Over** once. Now `target` has a value: the unit under the cursor, or an empty dictionary if there's only ground there.

The rest of the function is a list of cases, checked in order. In plain words:

1. If nothing you own is selected, stop. (This is the very first check in the function.)
2. If the selected units are all buildings, the click sets a rally point.
3. If you selected workers and clicked near a visible crystal field or aether vent, they get a `harvest` order.
4. If you clicked an enemy, they get an `attack_target` order. If none of their weapons can hit it, you get the message "Selected weapons cannot hit that target."
5. If you clicked your own drop-off building and some workers are carrying cargo, those workers get `return_cargo`.
6. If you clicked one of your own units, they `follow` it.
7. Otherwise, it's a plain move: `_issue_ground_move`.

There are a few more cases for special units (bunkers, repairs, medics), but they all follow the same pattern. Case 3 is why you clicked away from the crystal. A Pioneer clicked near a deposit means "mine there", not "walk there".

Your Pioneer, clicked on open ground, falls all the way through to the last line. `_issue_ground_move` keeps only the units that can move and sends them one command:

```gdscript
# scripts/RTSMain.gd
func _issue_ground_move(units: Array[Dictionary], point: Vector2, queue: bool) -> void:
	var mobile := units.filter(func(unit):
		return (not unit.is_structure and not unit.is_immobile) or SimEngine.howitzer_mobilizing(unit)
	).map(func(unit): return unit.tag)
	if not mobile.is_empty() and _issue_player_command(mobile, "move", point, 0, "", queue).ok:
		_spawn_ground_order_marker(point, "move")
```

Notice the last two lines. The move marker on the ground appears only if the command comes back with `ok` set to `true`. The marker isn't decoration. It's the game telling you the order was accepted. (Outpost's marker appears on every right-click, because `Sim.issue_command` only queues the command and can't tell you yet whether it will be accepted.)

**Outpost step:** `_order_at`, which checks for an enemy, then a crystal, then falls back to a move, as Starfall does with many more cases.

## Stop 3: Leaving the input layer

Every command a player gives goes through one small function in [`RTSMain.gd`](../scripts/RTSMain.gd). Find `_issue_player_command`:

```gdscript
# scripts/RTSMain.gd
func _issue_player_command(tags: Array, command: String, point := Vector2.ZERO, target := 0, extra := "", queue := false) -> Dictionary:
	if SimEngine.replay_playing or observer_player >= 0:
		return {"ok": false, "error": "Observing match."}
	if RTSCoop.active():
		return RTSCoop.issue_order(tags, command, point, target, extra, queue)
	if RTSNetwork.match_active:
		return RTSNetwork.issue_order(tags, command, point, target, extra, queue)
	return SimEngine.issue_command(tags, command, point, target, extra, queue)
```

This is the border between input and simulation. If you're watching a replay or observing, nothing gets through. In a co-op or online match the command is sent over the network instead (Chapter 18 explains that path). In your skirmish it goes straight to `SimEngine.issue_command`.

Put a breakpoint on the last line, `return SimEngine.issue_command(...)`. Click **Continue** until the game runs again, then right-click the ground once more. Click **Continue** at Stops 1 and 2 until you arrive here.

Now the stack is deeper:

```text
0 - res://scripts/RTSMain.gd - at function: _issue_player_command
1 - res://scripts/RTSMain.gd - at function: _issue_ground_move
2 - res://scripts/RTSMain.gd - at function: _issue_smart_right_click
3 - res://scripts/RTSMain.gd - at function: _context_click
4 - res://scripts/RTSMain.gd - at function: _on_mouse_button
5 - res://scripts/RTSMain.gd - at function: _unhandled_input
```

That's the whole input side of the trip, written out for you. **Click frame 2**, `_issue_smart_right_click`. The editor jumps to the line in that function that's waiting, and the variable panel now shows *its* locals: `own`, `tags`, `target`, `wpos`. Click frame 4 and you see `mb` and `mpos` again. Every caller is still there, frozen in the middle of its own work. This is the most useful trick the debugger has. When a value looks wrong, walk down the stack until you find the function where it went wrong.

Click frame 0 again before you go on.

**Outpost step:** `Sim.issue_command`, which only appends the command to `command_queue`. In Starfall the command is handed straight to the simulation instead. Chapter 9 explained why that's safe: the click is handled between ticks, never during one.

## Stop 4: The order is written

`SimEngine.issue_command` is called by more than just your mouse. The skirmish AI gives its orders through it, and so do replays, campaign scripts and the test bots you'll meet in Chapter 19. A breakpoint at the top of `issue_command` might stop for the AI before it stops for you.

So use a different trick. You're frozen at Stop 3, in the middle of your own click. Anything you hit next, before this click finishes, must be part of it.

Open [`scripts/engine/SimEngine.gd`](../scripts/engine/SimEngine.gd), go to `_issue_command_inner` (the function that does the work for `issue_command`), and search inside it for `if ctype == "move":`. Put a breakpoint on the line just below it:

```gdscript
# scripts/engine/SimEngine.gd, in _issue_command_inner(), per unit
if not enqueue_for_unit:
	_release_mining_slot(u)
	u.erase("choke_yield")
	_discard_unit_orders(u)
	u["path"].clear()

if ctype == "move":
	u["orders"].append({        # <- breakpoint here
		"type": "move",
		"target_pos": target_pos,
		"arrival_radius": dynamic_arrival
	})
	# ... extra fields when several units move together
	u["has_home_pos"] = false
	accepted += 1
```

Click **Continue**. The game stops here, still inside your click. The stack now has eight frames: the six from [`RTSMain.gd`](../scripts/RTSMain.gd), with `issue_command` and `_issue_command_inner` from [`SimEngine.gd`](../scripts/engine/SimEngine.gd) on top. The call has crossed from one script into the other, and the stack shows exactly where.

Look at Locals. `u` is your Pioneer's record; check that its `tag` is the one you wrote down. Open `u.orders`. It's **empty**. The harvest order is gone. A few lines up, because you didn't hold Shift, `enqueue_for_unit` was `false`, and `_discard_unit_orders` cleared the old orders and `u["path"].clear()` dropped the old route, as your `_give_order` clears `orders` and `path` when `queue` is false. `_release_mining_slot` also gave up the Pioneer's place at the crystal so another Pioneer can take it.

Click **Step Over**. Open `u.orders` again, and there's the new order:

```gdscript
{"type": "move", "target_pos": Vector2(...), "arrival_radius": 1.5}
```

`arrival_radius` is `dynamic_arrival`, worked out earlier in the function from how many units got the command. For one unit it's 1.5, so the Pioneer counts as arrived when it's within 1.5 map units of the point. When several units move together, they also get a `_formation` entry so they spread out instead of all trying to stand on the same spot, the job your `_order_move` does by adding a small random `offset` to each unit's target.

At the end of the function, `_issue_command_inner` returns `{"ok": true, "accepted": 1, "tick": ...}`. That's the `ok` that `_issue_ground_move` checks before showing the marker. On the way back out, `issue_command` also records the command so a replay can repeat it at the same tick.

This is the end of the first call stack. Nothing has moved. The Pioneer is standing exactly where it was, with a new dictionary in its `orders` list.

**Outpost step:** the next `step()` passing the command to `_apply_command`, then `_order_move`, then `_give_order` for each unit.

Now remove the four breakpoints you've placed so far. Click each red dot to clear it. Then click **Continue**. The Pioneer starts walking, and the marker appears on the ground.

## Stop 5: The tick picks up the order

Now for the second call stack. Each tick, `SimEngine` runs the current order of every unit. A move order is run by `_step_move_order`. Find it in [`SimEngine.gd`](../scripts/engine/SimEngine.gd). Here is its main part, trimmed:

```gdscript
# scripts/engine/SimEngine.gd, in _step_move_order(unit, order, dt)
var target := _prepare_order_path(unit, order)
var radius: float = order.get("arrival_radius", 0.9)
var arrived: bool = unit.path.size() == 1 and unit.pos.distance_to(target) <= radius
var can_finish := _can_finish_path_order(unit, order)
if can_finish and (arrived or _should_settle_in_group_arrival(unit, target, radius)):
	unit.orders.pop_front()
	unit.path.clear()
	# ... remember where it stopped
elif not arrived:
	_follow_path(unit, dt, marching)
```

In plain words: make sure there's a path, check whether the unit is close enough to the end, and either finish the order or take one more step along the path. That's your `"move"` branch in `_step_unit`, which calls `_walk` and pops the order when `_walk` returns `true`.

Right-click a spot some distance away, so your Pioneer has a fresh move order and a long walk ahead of it. Then put a breakpoint on the first line shown above, `var target := _prepare_order_path(unit, order)`. Breakpoints can be added while the game is running; the next tick will hit it.

The game stops almost at once. Look at the stack:

```text
0 - res://scripts/engine/SimEngine.gd - at function: _step_move_order
1 - res://scripts/engine/SimEngine.gd - at function: _update_unit_orders
2 - res://scripts/engine/SimEngine.gd - at function: _step_unit_order
3 - res://scripts/engine/SimEngine.gd - at function: _step_single_tick
4 - res://scripts/engine/SimEngine.gd - at function: step_ticks
5 - res://scripts/engine/SimEngine.gd - at function: _process
```

There's no [`RTSMain.gd`](../scripts/RTSMain.gd) in it, and no mouse. This stack began in `SimEngine._process`, the accumulator loop from Chapter 9. It went through `_step_single_tick`, which loops over every unit in tag order, and `_update_unit_orders`, which picks the branch for the unit's current order type. The only thing connecting this stack to your click is the order dictionary that's now sitting in `order`.

### Make sure it's your unit

`_step_move_order` runs for every unit that has a move order, on every tick. The AI's units move too. So the first stop might not be your Pioneer.

Check `unit` in Locals and look at its `tag` and `owner`. If the tag isn't the one you wrote down, click **Continue** and check again. Early in a skirmish only a few units are walking, so you'll usually get yours within a couple of tries.

In a busy late-game match, this gets tedious. GDScript’s `breakpoint` keyword stops the game when it runs, so you can wrap it in a condition. You can add a temporary line at the top of `_step_move_order`:

```gdscript
if unit.owner == 1:
	breakpoint  # temporary, delete when you're done
```

Run the game again, and it stops only for your own units. You can narrow it further with `unit.tag ==` and a tag number. Always delete the line afterwards, because a forgotten `breakpoint` will freeze the game every time it's reached.

### Watch it walk

Once you're stopped on your Pioneer, open `unit.path` in Locals. If this is the first tick of the order, it's empty, because Stop 4 cleared it. (If the Pioneer has already taken a few steps, the path is already there; that's fine.) Click **Step Over** once to run `_prepare_order_path`, and look again. The path now holds a list of `Vector2` waypoints, and the last one is the point you clicked. That's the smoothed `AStarGrid2D` path from Chapter 6. It's computed the first time the order runs and reused on later ticks, as long as the goal doesn't change, just as your `_walk` keeps its path until the target moves away from `unit.goal`.

Now click **Continue** a few times, checking the tag each time, and watch `unit.pos`. It changes by about 0.11 each tick. That's the Pioneer's speed of 7.0 map units per second, divided by 64 ticks per second. (If you kept the faster Pioneer from Chapter 1, it's about twice that.)

You might expect to find `pos` changing inside `_step_move_order`, but it doesn't. This is the one real difference from Outpost, where `_walk` moves `unit.pos` itself and `_separate` nudges units apart afterwards. In Starfall, `_follow_path` calls `_move_toward_point`, which only sets the unit's velocity, `vel`, and the direction it faces, `facing`. The position is written later in the same tick, when `_step_single_tick` calls `_apply_steering_and_push_resolution`. That function looks at every unit's velocity together, pushes overlapping units apart, keeps them on walkable ground, and only then moves them. Chapter 9 listed it as step 7 of the tick.

When the Pioneer gets within `arrival_radius` of the last waypoint, `arrived` becomes `true`. Step Over the `if` line on that tick and you'll see the `pop_front()` run. The orders list is empty again, and the Pioneer stands idle.

Remove the breakpoint (or the `breakpoint` line) before you go on.

**Outpost step:** `_step_unit` → `_walk`, which asks `nav.find_path` for a route, moves along it, and returns `true` at the end so the order is popped; then `_separate`.

## Stop 6: The screen catches up

The Pioneer's record changes 64 times a second, but so far nothing has drawn it. The view does that.

Open [`scripts/RTSWorld3D.gd`](../scripts/RTSWorld3D.gd) and find `sync_3d_entities`. It runs once per frame and walks through every unit in `SimEngine.units`. Search inside it for `u_node.position = origin` and put a breakpoint on that line:

```gdscript
# scripts/RTSWorld3D.gd, in sync_3d_entities(), per unit
var position: Vector2 = u.pos
# ...
var origin := Vector3(position.x, elev, position.y)
# ... skip units the camera can't see, find or create the unit's 3D node
u_node.position = origin
u_node.rotation.y = -float(u["facing"])
```

When it stops, the stack is short:

```text
0 - res://scripts/RTSWorld3D.gd - at function: sync_3d_entities
1 - res://scripts/RTSMain.gd - at function: _process
```

This is a third chain of calls, separate from the other two. Every frame, `RTSMain._process` asks the 3D world to catch up with the simulation.

Like Stop 5, this line runs for every visible unit, so click **Continue** until `u_tag` in Locals is your Pioneer's tag. Then look at the values. `u` is the same unit record you've been following. The view reads `u.pos` and `u.facing` and never writes to `u`. `origin` is a `Vector3`: the map's `x` stays `x`, the map's `y` becomes the 3D `z`, and the 3D height comes from the terrain under the unit. That's the same flat-map-to-3D mapping you used in Outpost, with hills added.

Frames and ticks don't line up exactly. At 60 frames per second and 64 ticks per second, most frames run one tick and now and then a frame runs two. The line you stopped on copies `u.pos` as it is. Your Outpost view did more: it drew each unit between `prev_pos` and `pos`, using `Sim.alpha()`, because at 20 ticks a second the steps would show. At 64 ticks a second each step is small enough that drawing the latest position looks smooth.

Remove this breakpoint, click **Continue**, and the game is back to normal.

**Outpost step:** `main.gd`'s `_process`, placing each unit view between `prev_pos` and `pos`.

## The whole route

Here is the trip you just made, next to the Outpost step it matches.

| Stop | Starfall | Layer | Outpost |
| --- | --- | --- | --- |
| 1 | `RTSMain._on_mouse_button` calls `screen_to_world` | Input | `_right_click` calls `camera_rig.screen_to_map` |
| 2 | `_issue_smart_right_click` decides what the click means | Input | `_order_at` |
| 3 | `_issue_player_command` hands the command over | Input → simulation | `Sim.issue_command` appends to `command_queue` |
| 4 | `SimEngine._issue_command_inner` writes the order | Simulation | `_apply_command` → `_order_move` → `_give_order` |
| 5 | `_step_move_order`, then `_apply_steering_and_push_resolution` | Simulation | `_step_unit` → `_walk`, then `_separate` |
| 6 | `RTSWorld3D.sync_3d_entities` | View | `main.gd`'s `_process` |

Stops 1 to 4 are one call stack, started by the mouse. Stop 5 is a second, started by `SimEngine._process` on every tick. Stop 6 is a third, started by `RTSMain._process` on every frame. They never call each other. They share the unit records in `SimEngine.units`, and that's all.

This is why the three-layer split from Chapter 9 holds up in a game this size. When something goes wrong, you can usually tell from the symptom which call stack to look in.

## When it goes wrong

**You right-click and nothing happens: no marker, no movement.** The click never reached Stop 3. Put a breakpoint on the first line of `_on_mouse_button` and right-click again. If it doesn't stop at all, `_unhandled_input` returned early, because a menu, a confirmation dialog or a mission cinematic was open. If it stops but never reaches `_context_click`, the click landed on the HUD. If it reaches `_issue_smart_right_click` but stops at the first check, `own` is empty: you have an enemy or a neutral unit selected, which you can look at but not command. And if you had just clicked an ability button, that right-click only cancelled the ability.

**The click reaches `SimEngine`, but no marker appears and nothing moves.** The order was rejected: `_issue_command_inner` returned `ok` as `false`. Each early `return` in that function has an `error` string that says why, such as `"No valid unit tags"` (the unit died between your selection and your click) or `"Match has finished"`. Put breakpoints on the returns that seem likely and right-click again; the one that stops is your answer. For attacks, the game tells you directly with "Selected weapons cannot hit that target."

**The unit goes somewhere other than where you clicked.** Check three things, in this order.
1. **The ground point.** At Stop 1, look at the result of `screen_to_world` (step into it, or check `wpos` at Stop 2). On hilly ground the ray hits the first terrain it meets, so a click near a cliff edge can land on the top instead of the bottom.
2. **The meaning of the click.** At Stop 2, see which case was chosen. A worker clicked near a crystal field goes mining, and a click on a unit becomes follow or attack.
3. **The path.** If the point can't be reached, for example inside a building or on a cliff the unit can't climb, the pathfinder ends the path at the nearest point it can reach. `SimEngine` then emits the `order_path_resolved` signal with a status such as `"adjusted"` or `"partial"`, and `RTSMain` uses it to show you where the unit will really stop. Look at the last entry of `unit.path` at Stop 5. Groups also stop at separate spots in a formation rather than all on the clicked point.

**The game seems frozen, but nothing is wrong.** A breakpoint is still set, often one at Stop 5 or 6 that fires on every tick or frame. Check the Debugger panel. If it says the game is stopped at a breakpoint, clear the red dot and click Continue. Search for a leftover `breakpoint` line too.

## Try it yourself

1. **Queue a move behind a harvest.** Select a Pioneer that's mining, put the Stop 4 breakpoint back, and Shift+right-click the ground. This time `enqueue_for_unit` is `true`, the harvest order stays, and the move is added behind it, so `orders` has two entries. Remove the breakpoint and watch the Pioneer. It doesn't leave right away. Why not, and when does it go?

   *Hint:* A harvest order never "arrives" the way a move does. Open `_process_worker_harvest_order` in [`SimEngine.gd`](../scripts/engine/SimEngine.gd) and look for what happens after the Pioneer delivers its crystal when `u.orders.size() > 1`.

2. **Send a Pioneer to mine.** Put the Stop 2 breakpoint back and right-click a crystal field. Step Over through `_issue_smart_right_click` and find which case catches the click. Then, at Stop 4's level, find the new order and look at its `target_tag`.

   *Hint:* The `target_tag` is the crystal deposit's tag. Remember from Chapter 9 that deposits and units share one tag counter, so the number looks just like a unit's tag. You can find the deposit itself in `SimEngine.resources`.

3. **Move four at once.** Select four Pioneers and right-click the ground with the Stop 4 breakpoint set. Each of the four stops at the breakpoint in turn. Each time, click **Step Over** until you're past the `if formation != null` block, then open `u.orders`. What's different from the single-Pioneer order?

   *Hint:* Read the part of `_issue_command_inner` just above the `for u in valid_units:` loop, where a `MoveFormation` is built when more than one unit moves.

## Recap and what's next

A right-click in Starfall takes the same trip as in Outpost. [`RTSMain.gd`](../scripts/RTSMain.gd) turns the mouse into a map point, decides what the click means, and hands a command to `SimEngine.issue_command`, which writes an order into each unit's `orders` list. Ticks then run that order through `_step_move_order` until the unit arrives, and `RTSWorld3D.sync_3d_entities` draws wherever the unit is each frame. Those are three separate call stacks that only share the unit records. Along the way you learned to stop a busy game on the right unit, to read the call stack and to look at each caller's variables. Stepping through by hand works well for seeing a route, but it's slow when you need to check one rule over and over. In the next chapter, [Isolate a gameplay bug](11-isolate-a-gameplay-bug.md), you'll build a tiny scenario and a headless test that pin down one rule, so you can check it in seconds every time you change the code.
