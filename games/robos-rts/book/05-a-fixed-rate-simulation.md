# Chapter 5 — A fixed-rate simulation

At the end of Chapter 4 your units walked by `speed * delta` every frame, and I said there was a hidden problem with that. This chapter shows you the problem first, with a little experiment you can run, and then fixes it the way real RTS games do: by moving the whole game into a **simulation** that moves forward in fixed steps, no matter how fast the screen redraws.

It's the most important chapter in Part II. Everything you add later, from pathfinding to combat, lives inside the simulation you build here.

## What you'll build

- A short experiment that shows two computers disagreeing about where a unit is.
- A `Sim` autoload that holds every unit and moves the game forward 20 times a second.
- A command queue: the only way for the player (and later the computer opponent) to change the game.
- Smooth drawing between steps, so 20 steps a second still looks like 60 frames a second.
- A test that plays the same match twice, at two different frame rates, and checks that both runs end in exactly the same state.

Start from your Chapter 4 project. The finished version is in [`games/robos-rts/book/outpost/chapter-05/`](outpost/chapter-05/).

## The idea: the game shouldn't care how fast you draw it

Godot calls `_process` once per frame, and frames don't arrive on a steady beat. On a fast computer they might come every 7 milliseconds; on a laptop running on battery, every 30. Even on one machine they wobble, a few milliseconds here and there, depending on what else is going on.

Moving by `speed * delta` is meant to smooth that out. A unit covers the same *distance per second* whatever the frame rate. That's true, more or less, while nothing changes. But games are full of moments where something changes: the player right-clicks, a unit arrives, an enemy comes into range. Each of those happens on a frame, and the frames fall at different times on different machines. A unit that turns on a frame at 0.508 seconds ends up somewhere slightly different from one that turns at 0.517 seconds.

Slightly different sounds harmless. It isn't, for an RTS:

- **Multiplayer.** RTS games don't send the position of every unit across the network; there are too many. Each computer runs the whole game itself, and only the players' *commands* are sent. That only works if every computer, given the same commands, gets exactly the same result. A difference of 0.01 in one unit's position becomes a missed shot, then a unit alive on one screen and dead on the other.
- **Replays.** A replay file is the same idea: the list of commands, replayed. If the game doesn't come out the same, the replay shows a different match.
- **Bugs and tests.** If a bug only happens "sometimes", you can't fix it. If the same commands always give the same game, you can replay the bug as often as you like, and a test can check a whole match in a second.

The fix has three parts.

**1. A fixed tick.** The game moves forward in equal steps called **ticks**: in Outpost, 20 of them every second, each exactly 1/20 of a second long. Units move by `speed * TICK_DT`, where `TICK_DT` is that fixed 0.05. Frames still arrive whenever they like. Each frame, the simulation looks at how much real time has passed and runs as many whole ticks as fit, keeping the leftover for next frame. That leftover is called the **accumulator**.

**2. Commands, applied at the start of a tick.** Input arrives on frames. The simulation runs on ticks. So input doesn't touch units directly any more. A right-click creates a **command**, a small dictionary that says "team 1 wants units 1, 2 and 5 to move to (40, 30)", and puts it in a queue. At the start of the next tick, the simulation takes every command off the queue and applies it. Now the question "when did the unit turn?" has a clean answer, "at tick 10", and that answer is the same everywhere.

**3. Nothing left to chance.** Anything inside the simulation that could come out differently on two runs is banned. Random numbers come from the simulation's own random number generator, started from a known **seed**. The simulation never reads the clock, the mouse or the screen. And when it updates every unit, it does so in a fixed order: sorted by ID.

The 3D scene becomes a viewer. Each frame it reads where the units are and draws them there. It never changes the game. Selection stays in `main.gd`, because what you've selected is part of *your* screen, not part of the game.

## Build it

### Step 1: See the problem

Before you change anything, run the experiment. In the FileSystem dock, make a folder called `tests`, and in it a new script called `per_frame_demo.gd`. This script isn't part of the game; it's a little program you run on its own. Instead of extending a node, it extends `SceneTree`, the object that runs a whole Godot program, and does its work in `_initialize`.

```gdscript
extends SceneTree
## Two computers show the same two seconds of play. Their frames arrive at
## slightly different times. Does the unit end up in the same place?

const STEADY := [1.0 / 60.0]
const BUMPY := [0.012, 0.021, 0.017, 0.033]


func _initialize() -> void:
	print("Moving a little every frame:")
	print("  steady 60 fps: ", _walk_per_frame(STEADY))
	print("  bumpy frames:  ", _walk_per_frame(BUMPY))
	print("Moving in fixed ticks:")
	print("  steady 60 fps: ", _walk_fixed_ticks(STEADY))
	print("  bumpy frames:  ", _walk_fixed_ticks(BUMPY))
	quit()
```

`STEADY` is a computer that draws a frame exactly every 1/60 of a second. `BUMPY` is one whose frames take 12, 21, 17 and 33 milliseconds, over and over. Both walk the same unit, given the same order, in two different ways.

First, the way your Chapter 4 units moved:

```gdscript
# A unit walks east at 6 units per second. Half a second in, the player
# orders it north. After two seconds, where is it?
func _walk_per_frame(frame_times: Array) -> Vector2:
	var pos := Vector2.ZERO
	var target := Vector2(100, 0)
	var time := 0.0
	var turned := false
	var i := 0
	while time < 2.0:
		var delta: float = frame_times[i % frame_times.size()]
		i += 1
		if time >= 0.5 and not turned:
			target = Vector2(pos.x, -100)
			turned = true
		pos = pos.move_toward(target, 6.0 * delta)
		time += delta
	return pos
```

Each pass through the loop is one frame. The order to turn north arrives on the first frame at or after half a second, just as a real click would.

Then the fixed-tick way:

```gdscript
func _walk_fixed_ticks(frame_times: Array) -> Vector2:
	const TICK_DT := 1.0 / 20.0
	var pos := Vector2.ZERO
	var target := Vector2(100, 0)
	var accumulator := 0.0
	var tick := 0
	var i := 0
	while tick < 40:
		accumulator += frame_times[i % frame_times.size()]
		i += 1
		while accumulator >= TICK_DT and tick < 40:
			if tick == 10:
				target = Vector2(pos.x, -100)
			pos = pos.move_toward(target, 6.0 * TICK_DT)
			accumulator -= TICK_DT
			tick += 1
	return pos
```

Frames still arrive at their own pace, adding real time to the accumulator. The inner loop spends that time in whole ticks of 0.05 seconds. The order happens at tick 10, which is half a second in on every computer. Forty ticks is two seconds.

Open a terminal in your Outpost project folder, the one containing `project.godot`. Use the `godot` command from [the setup chapter](00-before-you-start.md#make-godot-available-in-your-terminal).

```sh
godot --headless --script res://tests/per_frame_demo.gd
```

`--headless` runs Godot without a window, and `--script` runs your script instead of the game. You should see:

```text
Moving a little every frame:
  steady 60 fps: (3.099999, -8.999998)
  bumpy frames:  (3.06, -8.964001)
Moving in fixed ticks:
  steady 60 fps: (3, -9.000003)
  bumpy frames:  (3, -9.000003)
```

Per frame, the two computers disagree. The unit turned north at a slightly different spot on each, and it's been walking a slightly different line ever since. In fixed ticks, they agree exactly. That's the whole chapter in four lines.

### Step 2: A home for the game

Create a new script in the project root called `sim.gd`. This is where the game will live from now on. Start with the top of the file:

```gdscript
extends Node
## The game itself: every unit and every rule. It moves forward in fixed ticks,
## and the only way to change it from outside is issue_command().

signal unit_spawned(unit: Dictionary)

const TICK_RATE := 20
const TICK_DT := 1.0 / TICK_RATE
const MAX_STEPS_PER_FRAME := 5

const UNIT_CATALOG = preload("res://units.json")
static var KINDS := _load_kinds()

static func _load_kinds() -> Dictionary:
	var kinds := {}
	for record in UNIT_CATALOG.data["@graph"]:
		kinds[record.id] = record
	return kinds

var running := false
var tick := 0
var units := {}               # unit id -> unit dictionary
var next_id := 1
var command_queue: Array[Dictionary] = []
var rng := RandomNumberGenerator.new()

var _accumulator := 0.0
```

Replace the project’s `units.json` with the [Chapter 5 catalog](outpost/chapter-05/units.json). `Sim` now loads only the fields it needs. The viewer supplies the colors.

The new parts:

- `tick` counts the ticks since the match began. It's the simulation's clock.
- `command_queue` holds commands waiting for the next tick.
- `rng` is the simulation's own random number generator. You'll seed it when the match starts.
- `unit_spawned` is a signal, like the blip's `expired` signal in Chapter 2. The simulation announces new units, and the viewer listens and makes something to draw them with. The simulation never needs to know what's on screen.

Why 20 ticks a second? It's enough for units to react quickly, few enough that you can follow along in the debugger, and cheap to run. StarCraft II runs at about 22 game steps per real second at its normal speed. Starfall uses 64, as you'll see in the peek at the end.

Now make it an autoload, exactly as you did with `Score` in Chapter 2. Open **Project → Project Settings → Globals → Autoload**, click **Select Script/Scene**, and choose `sim.gd`. Check that the row is named `Sim` and **Enable** is checked under **Global Variable**. Every script can now reach the game as `Sim`.

[![The Autoload pane under Globals, with Sim pointing to res://sim.gd and Enable checked under Global Variable.](images/outpost-autoload.webp)](images/outpost-autoload.webp)

### Step 3: Starting a match

```gdscript
func start(match_seed: int) -> void:
	running = true
	tick = 0
	units.clear()
	next_id = 1
	command_queue.clear()
	rng.seed = match_seed
	_accumulator = 0.0
	_setup_map()


func _setup_map() -> void:
	for i in 4:
		spawn_unit("worker", 1, Vector2(26 + i * 2, 18))
	for i in 3:
		spawn_unit("soldier", 1, Vector2(27 + i * 2, 22))
```

`start` resets everything and puts the starting units on the map. The seed goes into `rng`: the same seed always gives the same series of random numbers, so two matches started with the same seed and given the same commands come out the same. The autoload waits with `running` off until someone calls `start`.

Spawning is the first half of Chapter 4's `spawn_unit`, plus two changes:

```gdscript
func spawn_unit(kind: String, team: int, pos: Vector2) -> int:
	var id := next_id
	next_id += 1
	var unit := {"id": id, "kind": kind, "team": team, "pos": pos, "prev_pos": pos, "orders": []}
	units[id] = unit
	unit_spawned.emit(unit)
	return id
```

Each unit now also remembers `prev_pos`, where it was before the last tick. You'll need that in Step 8 to draw smoothly. And instead of making a view itself, `spawn_unit` emits `unit_spawned`.

### Step 4: The accumulator

This is the heart of it, and it's short:

```gdscript
func _process(delta: float) -> void:
	if not running:
		return
	_accumulator += delta
	var steps := 0
	while _accumulator >= TICK_DT and steps < MAX_STEPS_PER_FRAME:
		step()
		_accumulator -= TICK_DT
		steps += 1
	# After a long stall, forget the time we couldn't catch up on.
	_accumulator = minf(_accumulator, TICK_DT)


## How far we are between the last tick and the next one, from 0.0 to 1.0.
func alpha() -> float:
	return _accumulator / TICK_DT
```

It's the same pattern as the experiment. Real time goes into the accumulator, and whole ticks come out. At 60 frames a second, most frames run no tick at all and every third frame runs one. At 10 frames a second, every frame runs two.

`MAX_STEPS_PER_FRAME` is a safety limit. If the game stalls for a few seconds (you stopped at a breakpoint, or the window was being dragged), the accumulator fills up. Without the limit, the next frame would try to run dozens of ticks at once, take ages, fill the accumulator even more, and the game would never catch up. With it, the game runs at most five ticks per frame and then throws the rest of the backlog away. The match just runs a little slow for a moment, and nobody can tell.

`alpha` says how far real time has got between the last tick and the next one. You'll use it for drawing.

### Step 5: One tick

```gdscript
func step() -> void:
	for command in command_queue:
		_apply_command(command)
	command_queue.clear()

	var ids := units.keys()
	ids.sort()
	for id in ids:
		var unit: Dictionary = units[id]
		unit.prev_pos = unit.pos
		_step_unit(unit)
	tick += 1
```

Every tick happens in the same order: apply the waiting commands, update every unit, then count the tick.

The units are updated in order of ID. Godot's dictionaries remember the order keys were added, so this particular loop would come out the same even without sorting. Sorting makes the order a rule rather than a lucky accident. It matters as soon as one unit's update can affect another's (a unit that dies, a soldier that shoots first), and units are added and removed in different orders, such as when you load a saved game.

Updating a unit is Chapter 4's `_move_unit`, with one change:

```gdscript
func _step_unit(unit: Dictionary) -> void:
	if unit.orders.is_empty():
		return
	var order: Dictionary = unit.orders[0]
	var speed: float = KINDS[unit.kind].speed
	unit.pos = unit.pos.move_toward(order.target, speed * TICK_DT)
	if unit.pos.distance_to(order.target) < 0.01:
		unit.orders.pop_front()
```

`delta` has become `TICK_DT`. A worker at speed 6 now moves exactly 0.3 units per tick, on every computer.

### Step 6: Commands

The front door of the simulation is one tiny function:

```gdscript
func issue_command(command: Dictionary) -> void:
	command_queue.append(command)
```

That's it. Issuing a command does nothing to the game straight away. It waits for the next tick.

When the tick comes, `_apply_command` looks at the command's type. For now there's only one:

```gdscript
func _apply_command(command: Dictionary) -> void:
	match command.type:
		"move":
			_order_move(command, command.target)
```

And `_order_move` is Chapter 4's `order_move`, with two additions:

```gdscript
func _order_move(command: Dictionary, target: Vector2) -> void:
	# Spread a group over a small disc so they don't all aim at one point.
	var spread := 0.0 if command.ids.size() == 1 else 0.7 * sqrt(command.ids.size())
	for id in command.ids:
		if not units.has(id) or units[id].team != command.team:
			continue
		var unit: Dictionary = units[id]
		var offset := Vector2.from_angle(rng.randf() * TAU) * spread * sqrt(rng.randf())
		var order := {"type": "move", "target": target + offset}
		if command.queue:
			unit.orders.append(order)
		else:
			unit.orders = [order]
```

The first addition is a check. A command is a *request*, and the simulation decides whether to obey it. A unit might have died between the click and the tick (it can't yet, but it will in Chapter 8), and a command must never move another team's units. That second rule looks paranoid now. Once a computer opponent is giving commands too, and especially once commands come over a network, it's what keeps the game fair.

The second addition fixes the stacking you saw at the end of Chapter 4, at least at the destination. Each unit in a group gets its own spot, picked at random inside a disc around the target. The disc grows with the size of the group, so a big group gets more room. `Vector2.from_angle` turns a random angle into a direction, and taking the square root of the second random number spreads the spots evenly over the disc instead of bunching them in the middle. A single unit gets a spread of 0 and goes exactly where you clicked.

This is your first random number inside the simulation, and it comes from `rng`, never from Godot's global `randf()`. Godot seeds the global generator differently every time the game starts, so two runs would scatter the group differently. `rng` was seeded in `start`, so given the same seed and the same commands, the scatter comes out the same every time.

### Step 7: A fingerprint of the game

To test that two runs end up the same, you need to compare their states. Comparing every unit field by field would work, but there's a neater way: boil the whole state down to one number.

```gdscript
## One number that sums up the whole game state. Two runs that agree on every
## unit's id, kind, team, position and orders get the same number.
func state_hash() -> int:
	var ids := units.keys()
	ids.sort()
	var parts := [tick]
	for id in ids:
		var unit: Dictionary = units[id]
		parts.append([id, unit.kind, unit.team, unit.pos, unit.orders])
	return hash(parts)
```

`hash` turns any value into a number. Equal values always give the same number, and different values almost always give different numbers, so if two runs' hashes match, their states match. A single unit 0.000001 units further along changes the hash completely.

### Step 8: Turn main.gd into a viewer

The game has moved out of `main.gd`, so `main.gd` gets shorter. Remove `UNIT_CATALOG`, `KINDS`, `_load_kinds`, `units`, `next_id`, `spawn_unit`, `_move_unit` and `order_move`. Add colours and a seed at the top:

```gdscript
const COLORS := {
	"worker": Color(0.95, 0.8, 0.3),
	"soldier": Color(0.35, 0.6, 1.0),
}
const PLAYER_TEAM := 1
const MATCH_SEED := 12345
```

When the scene starts, listen for new units and start the match:

```gdscript
func _ready() -> void:
	Sim.unit_spawned.connect(_on_unit_spawned)
	Sim.start(MATCH_SEED)


func _on_unit_spawned(unit: Dictionary) -> void:
	var view := UNIT_SCENE.instantiate()
	add_child(view)
	view.setup(COLORS[unit.kind], Sim.KINDS[unit.kind].radius)
	view.position = Map.to_world(unit.pos)
	unit_views[unit.id] = view
```

Connect first, then start, or you'll miss the starting units: `start` spawns them, and a signal only reaches listeners that are already connected.

Now the drawing. The simulation moves units 20 times a second, but the screen draws 60 or more. If you put each unit exactly where the simulation says, it would sit still for two or three frames and then jump: you'd see the movement stutter. Instead, draw each unit part of the way between where it was before the last tick and where it is now:

```gdscript
func _process(_delta: float) -> void:
	var alpha := Sim.alpha()
	for id in Sim.units:
		var unit: Dictionary = Sim.units[id]
		var drawn_pos: Vector2 = unit.prev_pos.lerp(unit.pos, alpha)
		unit_views[id].position = Map.to_world(drawn_pos)
```

`lerp` blends between two points: 0 gives `prev_pos`, 1 gives `pos`, 0.5 gives halfway. As real time moves from one tick towards the next, `alpha` goes from 0 to 1 and the unit glides smoothly. This is called **interpolation**. The picture runs about one tick behind the game, 50 milliseconds, which nobody notices.

This `_process` never writes to `Sim`. It only reads. That's the rule for the whole view from now on.

The right-click now issues a command instead of moving units:

```gdscript
func _right_click(screen_pos: Vector2, shift: bool) -> void:
	if selected.is_empty():
		return
	var target := camera_rig.screen_to_map(screen_pos)
	Sim.issue_command({
		"type": "move",
		"team": PLAYER_TEAM,
		"ids": selected.duplicate(),
		"target": target,
		"queue": shift,
	})
	marker.position = Map.to_world(target)
```

The command carries a copy of the selection. Remember that arrays are shared: without `duplicate()`, if you clicked a different unit before the next tick, the command's list of units would change under it.

Last, `_unit_at` and `_units_in_box` need to look in `Sim.units` and `Sim.KINDS` instead of the old `units` and `KINDS`. Find each `units` in those two functions and change it to `Sim.units`, and change `KINDS` to `Sim.KINDS`. Everything else in `main.gd` (the box, the click, control groups) is unchanged. Selection is a list of IDs, and IDs mean the same thing in the simulation as they did before.

Run the game. It plays the same as before, with one difference: send a group somewhere and they spread out at the destination instead of piling into one. Movement still looks smooth. If you'd like to see the ticks, comment out the `lerp` line and use `unit.pos` instead. The units suddenly move in little hops.

### Step 9: The determinism test

Now the payoff. Make `tests/determinism_test.gd`:

```gdscript
extends SceneTree
## Plays the same short match twice, at two different frame rates,
## and checks that both runs end in exactly the same state.

const SimScript := preload("res://sim.gd")
const END_TICK := 200

# The player's commands, and the tick each one is given on.
const COMMANDS := {
	10: {"type": "move", "team": 1, "ids": [1, 2, 3, 4], "target": Vector2(50, 30), "queue": false},
	30: {"type": "move", "team": 1, "ids": [5, 6, 7], "target": Vector2(10, 8), "queue": false},
	45: {"type": "move", "team": 1, "ids": [5, 6, 7], "target": Vector2(40, 35), "queue": true},
	90: {"type": "move", "team": 1, "ids": [1, 2], "target": Vector2(20, 20), "queue": false},
}
```

The test doesn't use the `Sim` autoload. It loads `sim.gd` itself and makes its own simulations with `new()`, as many as it wants. That's possible because nothing in `sim.gd` depends on being an autoload, on the scene, or on the screen. It's plain game logic, and you can make two of them and run them side by side.

`COMMANDS` is a little script of what the "player" does, keyed by the tick on which each command is given: send the workers off, send the soldiers somewhere, Shift-queue a second move, then change the workers' minds.

```gdscript
func _initialize() -> void:
	var slow := _play(1.0 / 30.0)
	var fast := _play(1.0 / 144.0)
	print("30 fps:  tick %d, state %d" % [slow.tick, slow.state_hash()])
	print("144 fps: tick %d, state %d" % [fast.tick, fast.state_hash()])
	var same: bool = slow.state_hash() == fast.state_hash()
	print("PASS: both runs match" if same else "FAIL: the runs drifted apart")
	slow.free()
	fast.free()
	quit(0 if same else 1)


func _play(frame_time: float) -> Node:
	var sim: Node = SimScript.new()
	sim.start(7)
	var last_tick := -1
	while sim.tick < END_TICK:
		# Give each command once, just before its tick runs.
		if sim.tick != last_tick:
			last_tick = sim.tick
			if COMMANDS.has(sim.tick):
				sim.issue_command(COMMANDS[sim.tick])
		sim._process(frame_time)
	return sim
```

`_play` plays the whole match by calling the simulation's `_process` with a pretend frame time, over and over, the way Godot would. One run pretends to be a computer at 30 frames a second, the other at 144. At 30, a tick happens on two frames out of three; at 144, on one frame in seven. Because it's run by hand, the test takes a fraction of a second, not ten real seconds.

`quit(0 if same else 1)` sets the program's **exit code**: 0 for success, anything else for failure. Tools that run tests automatically look at the exit code, so this test can run in a build pipeline later without anyone reading its output.

Run it:

```sh
godot --headless --script res://tests/determinism_test.gd
```

You should see the same tick and the same state number twice, then:

```text
PASS: both runs match
```

The exact state number doesn't matter, and may differ on your computer. What matters is that the two lines agree.

Now break it on purpose, so you know the test can fail. In `_order_move`, change `rng.randf()` in the angle to Godot's global `randf()`, and run the test again. The two runs scatter the units differently, and the test prints `FAIL`. Put `rng.` back.

## Peek at Starfall

Starfall's simulation is the `SimEngine` autoload, in [`games/robos-rts/scripts/engine/SimEngine.gd`](../scripts/engine/SimEngine.gd). Search for `const TICK_RATE`:

```gdscript
const TICK_RATE: int = 64
```

Starfall ticks 64 times a second, so its units react within about 16 milliseconds. Now search for `func _process`. After some checks for pauses and replays, you'll find the same accumulator you just wrote:

```gdscript
	_accum_time = minf(_accum_time + delta * sim_speed, max_accum)
	var max_steps: int = 256 if ultra_speed else (96 if fast_speed else 64)
	var budget_usec: int = 28000 if ultra_speed else (22000 if fast_speed else 14000)
	var min_frame_steps: int = mini(3, int(floor(_accum_time / TICK_DT))) if (fast_speed and not ultra_speed) else 1
	var steps = 0
	while _accum_time >= TICK_DT and steps < max_steps:
		_accum_time -= TICK_DT
		step_ticks(1)
		steps += 1
		if steps >= min_frame_steps and Time.get_ticks_usec() - started >= budget_usec:
			break
```

It's the same loop with more to worry about. `sim_speed` lets the player fast-forward, by putting real time into the accumulator faster. And instead of just a step limit, Starfall gives the simulation a time budget of a few milliseconds per frame. A big battle can make ticks slow, and if the simulation used the whole frame, the screen and the mouse would freeze. Reading the clock here doesn't break determinism, because it only decides *how many* ticks run this frame, never what happens inside one.

Each tick happens in `_step_single_tick`. A little way into it you'll find a familiar pair of lines:

```gdscript
	var all_tags = units.keys()
	all_tags.sort()
```

Starfall calls its unit IDs **tags**, and updates units in sorted tag order, as you do.

One thing Starfall does differently: it has no command queue. Its `issue_command` writes orders onto units at once. That's safe because Godot never calls input functions in the middle of a `_process`, so input always lands between ticks. Instead of a queue, Starfall records each command along with the tick it arrived on, which is what its replays are made of. Your queue makes the "between ticks" rule visible in the code, which is easier to reason about while you're learning.

## When it goes wrong

**"Identifier 'Sim' not declared in the current scope".** The autoload isn't registered, or has a different name. Check **Project Settings → Globals → Autoload**: the name must be exactly `Sim`.

**No units appear.** `main.gd` connected to `unit_spawned` after calling `Sim.start`, so it missed the starting units. Connect first.

**Units move in jerky hops.** The view is using `unit.pos` instead of the `lerp` between `prev_pos` and `pos`, or `step` isn't saving `prev_pos` before moving each unit.

**The determinism test fails.** Something in the simulation isn't the same from run to run. Look for: Godot's global `randf()` or `randi()` instead of `rng`; anything that reads the time, the mouse, the camera or the screen; a loop over units that isn't in sorted order; or a command that was changed after it was issued because it shared an array with the selection.

## Try it yourself

1. **Game speed.** Add a `var speed_scale := 1.0` to `sim.gd`, and use `_accumulator += delta * speed_scale` in `_process`. Bind the `+` and `-` keys in `main.gd` to double and halve it. The game runs faster or slower, but each tick is still exactly 1/20 of a second of game time, so the determinism test still passes.
2. **Record a replay.** Give `sim.gd` a `var command_log: Array = []` and, in `step`, append `[tick, command]` for every command before applying it. Then write a test that plays a match, starts a second simulation with the same seed, and feeds it the logged commands on their logged ticks. Check that the two state hashes match. You've just built the core of a replay system.

## Recap and what's next

Outpost now has a real simulation. `Sim` holds every unit, moves forward 20 ticks a second whatever the frame rate, takes changes only as commands, and uses its own seeded random numbers. `main.gd` handles input and selection and draws what the simulation says, smoothly, without ever changing it. A headless test proves that the same commands give the same game. In Chapter 6 you'll use this simulation to fix the other thing you noticed in Chapter 4: units walk straight through obstacles and through each other.
