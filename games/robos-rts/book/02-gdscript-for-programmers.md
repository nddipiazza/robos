# Chapter 2 — GDScript for programmers from another language

In [Chapter 1](01-your-first-match.md) you found the Pioneer in [`config/units.json`](../config/units.json) and changed a number. This chapter teaches you enough GDScript, Godot's own scripting language, to read Starfall's code and to write your own.

You can learn Godot by working through Starfall Command. The game is easier to follow once you know how Godot runs scripts, organizes scenes, and passes signals between nodes. You'll practice the basics Starfall uses in a small project, then see how they work in the game's code.

## What you'll learn

- GDScript's variables, types, functions, `if`, `match`, loops, arrays and dictionaries.
- How a script attaches to a node, and the functions Godot calls for you: `_ready`, `_process` and `_unhandled_input`.
- How `@export` puts a variable in the Inspector.
- How to make a scene and create copies of it while the game runs.
- How signals let one node tell another that something happened.
- What an autoload is, and why every Starfall script can use `RTSData`.
- How to use `print` and breakpoints to see what your code is doing.

If you already know Python, GDScript will feel familiar: it uses indentation instead of braces, and `func` instead of `def`. If you come from C#, Java or TypeScript, you'll appreciate that you can give everything a type.

## Step 1: Make a scratch project

Start Godot. In the Project Manager:

1. Click **Create**.
2. Name the project `Scratch`, and choose an empty folder for it. Anywhere outside the repository is fine, for example `~/godot-projects/Scratch`.
3. For the renderer, pick **Compatibility**. That's the same renderer Starfall uses, and it runs on almost any machine.
4. Click **Create & Edit**.

You get an empty editor. The FileSystem dock shows just one file, `icon.svg`, and the Scene dock asks what kind of root node you want.

This project is a sandbox. Break things in it freely.

## Step 2: Your first script

A script in Godot always belongs to a node. To run some code, you need a scene with a node in it.

1. In the Scene dock, click **Other Node**, search for `Node` and choose the plain **Node**. It's the simplest kind: it has no position and draws nothing.
2. Double-click it and rename it to `Basics`.
3. Save the scene with **Ctrl+S** as `basics.tscn`.
4. With `Basics` selected, click the small scroll icon with a green plus at the top of the Scene dock (**Attach Script**). Keep the suggested name, `basics.gd`, and click **Create**.

The editor switches to the Script workspace and shows this:

```gdscript
extends Node

# Called when the node enters the scene tree for the first time.
func _ready() -> void:
	pass # Replace with function body.

# Called every frame. 'delta' is the elapsed time since the previous frame.
func _process(delta: float) -> void:
	pass
```

`extends Node` says what kind of node this script controls. Every script is really a class, and `extends` names its parent class. `_ready` and `_process` are functions that Godot calls for you; more on those in Step 8. `pass` means "do nothing".

Replace the whole thing with this:

```gdscript
extends Node

func _ready() -> void:
	print("Hello from GDScript")
```

Press **F6** (**Run Current Scene**). The game view is blank because the scene has no visible nodes. The **Output** panel at the bottom of the editor shows `Hello from GDScript`. Press **F8** to stop the scene.

[![Godot’s Script workspace after stopping the scene. The Scene dock shows Basics, the editor shows basics.gd, and the Output panel shows Hello from GDScript.](images/ch02-first-script.jpg)](images/ch02-first-script.jpg)

*After the first run, check that `Basics` is in the Scene dock, `basics.gd` is open, and `Hello from GDScript` appears in Output.*

From here on, every snippet goes inside `_ready` unless it says otherwise, and you press F6 to run it.

> **Indentation matters.** Like Python, GDScript uses indentation to know which lines belong to a function or an `if`. Godot's editor uses tabs. If you paste code that uses spaces and mix the two, you'll get an error about inconsistent indentation. The fix is to pick one; tabs are the Godot default.

## Step 3: Variables and types

Declare a variable with `var`. You can give it a type after a colon:

```gdscript
var unit_name: String = "Pioneer"
var max_hp: float = 45.0
var supply: int = 12
print(unit_name, " has ", max_hp, " health")
```

`print` takes any number of values and writes them one after another.

Typing `: float` every time gets old, so GDScript lets you write `:=` instead. That means "the type is whatever the value on the right is":

```gdscript
var max_hp := 45.0   # a float, because 45.0 has a decimal point
var supply := 12     # an int
```

Once a variable has a type, it keeps it. Try adding `supply = "twelve"` on the next line: the editor underlines it in red before you even run the game. That early warning is the main reason to use types. Starfall's code is typed almost everywhere, and so is everything you'll write in this book.

You can also write `var supply = 12` with no type at all. That variable can later hold anything. It's allowed, but you lose the early warnings, so we'll avoid it.

Constants use `const`, and by convention they're written in capitals. They go at the top of the script, outside any function:

```gdscript
extends Node

const MAX_SUPPLY := 15

func _ready() -> void:
	var supply := 12
	print("Supply: %d / %d" % [supply, MAX_SUPPLY])
```

Running the scene prints `Supply: 12 / 15`.

One small surprise: `print(7.0)` prints `7`, not `7.0`. The value is still a float; `print` just leaves off a trailing `.0`.

## Step 4: Functions

Functions are declared with `func`. Give each parameter a type, and put the return type after `->`:

```gdscript
func travel_time(distance: float, speed: float) -> float:
	return distance / speed
```

Put that below `_ready`, at the left margin, not inside it. Then call it from `_ready`:

```gdscript
	print("Crossing the map takes ", travel_time(256.0, 7.0), " seconds")
```

A function that returns nothing has the return type `void`, which is why `_ready` is written `-> void`.

## Step 5: Making decisions

`if`, `elif` and `else` work as you'd expect. The comparison operators are the usual `==`, `!=`, `<`, `>`, `<=` and `>=`, and you combine conditions with `and`, `or` and `not`:

```gdscript
var speed := 7.0
if speed > 10.0:
	print("fast")
elif speed > 7.0:
	print("quick")
else:
	print("steady")
```

When you're comparing one value against several options, `match` is tidier. It's GDScript's version of a `switch`:

```gdscript
func describe(id: String) -> String:
	match id:
		"pioneer":
			return "a worker"
		"rifleman":
			return "a soldier"
		_:
			return "something else"
```

The `_` case matches anything that didn't match above it. You'll see long `match` blocks in Starfall, choosing what to do for each kind of order or each unit type.

## Step 6: Arrays and loops

An array is a list. You can say what type its items are:

```gdscript
var costs: Array[int] = [50, 50, 100]
var total := 0
for cost in costs:
	total += cost
print("Total: ", total)
```

`for ... in` walks through each item. To count instead, loop over `range`:

```gdscript
for i in range(3):
	print(i)   # 0, then 1, then 2
```

A few array methods you'll use all the time: `append(x)` adds to the end, `size()` gives the length, `has(x)` checks whether something is in it, `erase(x)` removes it, and `is_empty()` is true when there's nothing in it.

## Step 7: Dictionaries

A dictionary maps keys to values. Starfall loads the Pioneer’s [JSON-LD record](01-your-first-match.md#read-the-json-ld-catalog) as a dictionary. [Chapter 9A](09a-kgraph-config.md) follows that record from the KGraph catalog through validation and into a match. Make a small dictionary to practice looking up its fields.

```gdscript
var pioneer := {
	"name": "Pioneer",
	"crystal_cost": 50,
	"speed": 7.0,
}
print(pioneer["speed"])
print(pioneer.speed)
```

Both lines print the speed. For string keys, `pioneer.speed` is a shortcut for `pioneer["speed"]`. Starfall uses the short form a lot, so you'll often see code like `u.speed` where `u` is a dictionary describing one unit.

Changing a value works the same way:

```gdscript
pioneer.speed = 14.0
```

If you ask for a key that isn't there, Godot stops with an error. When a key might be missing, use `get` with a fallback:

```gdscript
print(pioneer.get("armor", 0.0))   # prints 0, because there's no "armor" key
```

Dictionaries can hold other dictionaries. At startup [`RTSData.gd`](../scripts/engine/RTSData.gd) indexes the catalog in a dictionary. Each key is a unit ID and each value is a dictionary of stats. Here is a tiny example of the resulting lookup. Put it at the top of the script, after `extends`, so it belongs to the whole script rather than to one function:

```gdscript
var roster := {
	"pioneer": {"name": "Pioneer", "crystal_cost": 50, "speed": 7.0},
	"rifleman": {"name": "Rifleman", "crystal_cost": 50, "speed": 7.2},
}
```

A `for` loop over a dictionary gives you its keys:

```gdscript
for id in roster:
	var unit_stats: Dictionary = roster[id]
	print(unit_stats.name, " moves at ", unit_stats.speed)
```

One important detail: dictionaries and arrays are passed around **by reference**. If you write `var p: Dictionary = roster["pioneer"]` and then `p.speed = 14.0`, you've changed the Pioneer inside `roster` too, because `p` and `roster["pioneer"]` are the same dictionary. That's usually what you want. When it isn't, make a copy with `duplicate()`.

That's most of the language. The rest of this chapter is about how scripts fit into Godot.

## Step 8: Nodes, scenes and the functions Godot calls

A running Godot game organizes its nodes in a tree. A **scene** saves a group of nodes with a single root. When Godot loads a scene into the running game, it creates those nodes and calls functions in their scripts at the right moments.

**Godot game structure**

```mermaid
---
config:
  flowchart:
    nodeSpacing: 24
    rankSpacing: 34
    padding: 10
---
flowchart TB
    Project["Project folder · res://"]
    Settings["project.godot<br/>Project settings"]
    Files["Scenes (.tscn)<br/>Scripts (.gd)<br/>Assets (images, sounds)"]
    Main["Main · Node2D<br/>Script: main.gd"]
    Box["Box · ColorRect"]
    Project --> Settings & Files
    Files -->|"main.tscn root node"| Main
    Main -->|"child node"| Box
    classDef root fill:#e3efeb,stroke:#34756c,color:#183c38
    classDef sceneNode fill:#eaf0f7,stroke:#587796,color:#1b334b
    class Project root
    class Main,Box sceneNode
```

The diagram uses the `Main` scene you’ll build below. In a larger game, you can save a level, character, or HUD as its own reusable scene. `project.godot` stores settings such as the startup scene and input actions. See [Godot’s project organization](https://docs.godotengine.org/en/4.8/tutorials/best_practices/project_organization.html) and [key concepts](https://docs.godotengine.org/en/4.8/getting_started/introduction/key_concepts_overview.html).

Godot calls these functions by name when the corresponding event happens.

| Function | When Godot calls it |
| --- | --- |
| `_ready()` | Once, when the node and all its children have entered the tree. Use it for setup. |
| `_process(delta)` | Every frame, many times per second. `delta` is the number of seconds since the last frame. |
| `_unhandled_input(event)` | Whenever there's a key press, mouse click or other input that no button or menu has already used. |

Let's use all three. Make a second scene:

1. **Scene → New Scene**. For the root, pick **2D Scene**. That creates a `Node2D`, which is a node with a position on screen.
2. Rename it to `Main`.
3. Right-click `Main` → **Add Child Node**, search for `ColorRect`, and add it. Rename the `ColorRect` to `Box`. In the Inspector, find **Layout → Transform → Size** and set it to 40 by 40.
4. Save as `main.tscn`.

   [![Godot’s 2D workspace with Box selected beneath Main in the Scene dock. The Inspector shows Layout → Transform → Size with x and y both set to 40.0 px.](images/ch02-box-size.jpg)](images/ch02-box-size.jpg)

   *Select `Box` under `Main` and check that both **Size** fields show `40.0 px`.*

5. Select `Main` and attach a new script, `main.gd`.

Replace the script with this:

```gdscript
extends Node2D

@onready var box: ColorRect = $Box

func _ready() -> void:
	print("Main is ready. The box is at ", box.position)

func _process(delta: float) -> void:
	box.position.x += 200.0 * delta
	if box.position.x > 1000.0:
		box.position.x = 0.0
```

Press F6. The white box slides across the window and wraps around when it reaches the right side.

Two new things here.

**`$Box`** finds the child node named `Box`. It's short for `get_node("Box")`. The name has to match the Scene dock exactly, capitals included.

**`@onready`** delays setting the variable until just before `_ready` runs. Without it, the script would look for `$Box` as soon as it was created, before `Box` had been added to the tree, and get nothing.

Now look at `200.0 * delta`. Frames don't all take the same amount of time. On a fast machine `_process` might run 144 times a second; on a slow one, 30. Multiplying by `delta` turns "200 pixels per frame" into "200 pixels per second", so the box moves at the same speed everywhere. Keep this idea in mind. In Part II you'll meet a different approach for the game's rules, one that doesn't depend on frames at all.

## Step 9: Let the Inspector change a variable

Replace the hard-coded `200.0` with a variable, and put `@export` in front of it:

```gdscript
@export var speed: float = 200.0
```

Put that line just below `extends Node2D`, then change the movement line to use it:

```gdscript
	box.position.x += speed * delta
```

Save, then click the `Main` node in the Scene dock. The Inspector now shows a **Speed** field. Change it to 600 and run the scene again: the box is much faster, and you didn't touch the code.

`@export` is how a script says "this value is a setting". Designers can tune it in the Inspector, and each scene that uses the script can have its own value. Starfall keeps its unit stats in [`config/units.json`](../config/units.json) rather than exporting them, because hundreds of numbers are easier to manage in one file than spread across scenes. Both approaches are common.

## Step 10: Respond to a click

Add this function to `main.gd`:

```gdscript
func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		print("Clicked at ", event.position)
```

Run the scene and click around. Each left click prints the position in pixels.

`event` can be many kinds of input: a key, a mouse movement, a mouse button, a gamepad stick. `is` checks which kind it is. After `event is InputEventMouseButton`, Godot knows that `event` has `pressed`, `button_index` and `position`, so you can use them.

Why `_unhandled_input` and not `_input`? Godot offers input to user-interface controls such as buttons first. `_unhandled_input` only gets what they didn't use. In a game with buttons on screen, that's what you want: a click on a button shouldn't also send your units somewhere. Starfall's battle screen starts its click handling in `_unhandled_input` for exactly this reason.

## Step 11: Make a scene you can copy

So far you've built scenes in the editor. Games also need to create things while they run: a new unit when training finishes, a projectile when a gun fires. In Godot, you do that by making a small scene and creating copies of it. Each copy is called an **instance**.

Make a scene for a little marker:

1. **Scene → New Scene**, root **2D Scene**. Rename the root to `Blip`.
2. Add a `ColorRect` child named `Square`. Set its size to 16 by 16 and its position to −8, −8, so it's centred on the `Blip`. Pick a bright colour in its **Color** property.
3. Save as `blip.tscn`.
4. Attach a script, `blip.gd`, to `Blip`:

```gdscript
extends Node2D

@export var lifetime: float = 1.5

func _process(delta: float) -> void:
	lifetime -= delta
	if lifetime <= 0.0:
		queue_free()
```

`queue_free()` removes the node from the tree and frees it at the end of the frame. The blip lives for a second and a half, then disappears.

Back in `main.gd`, load the scene once at the top of the script:

```gdscript
const BLIP_SCENE := preload("res://blip.tscn")
```

Then change the click handler to make a blip wherever you click:

```gdscript
func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		spawn_blip(event.position)

func spawn_blip(where: Vector2) -> void:
	var blip := BLIP_SCENE.instantiate()
	blip.position = where
	add_child(blip)
```

Run `main.tscn` and click. Each click drops a coloured square that vanishes a moment later.

There are three steps to remember: `preload` loads the scene file, `instantiate()` makes a new copy of its node tree, and `add_child()` puts that copy into the running game. Forget the last one and nothing appears, because a node that isn't in the tree isn't drawn and doesn't get `_process` calls.

`Vector2` is a pair of numbers, `x` and `y`, used for positions and directions in 2D. Its 3D cousin, `Vector3`, adds a `z`. You'll use both a lot from the next chapter on.

## Step 12: Signals

The blip knows when it expires. `Main` doesn't. How does the blip tell it?

It could reach up the tree and call a function on `Main`, but then the blip would only work inside scenes that have that function. Godot's answer is a **signal**: the blip announces "I expired", and whoever cares can listen.

Declare and emit the signal in `blip.gd`:

```gdscript
extends Node2D

signal expired(where: Vector2)

@export var lifetime: float = 1.5

func _process(delta: float) -> void:
	lifetime -= delta
	if lifetime <= 0.0:
		expired.emit(position)
		queue_free()
```

Connect to it in `main.gd`, right after you create each blip:

```gdscript
func spawn_blip(where: Vector2) -> void:
	var blip := BLIP_SCENE.instantiate()
	blip.position = where
	blip.expired.connect(_on_blip_expired)
	add_child(blip)

func _on_blip_expired(where: Vector2) -> void:
	print("A blip expired at ", where)
```

Run it. A moment after each click, the Output panel reports the blip expiring.

The blip has no idea who is listening, or whether anyone is. That's the point. Starfall's simulation works the same way: when a unit is created or destroyed, the simulation emits a signal, and the parts of the game that draw units or play sounds listen for it. The simulation never needs to know they exist. Here are a few of the signals declared at the top of Starfall's [`SimEngine.gd`](../scripts/engine/SimEngine.gd):

```gdscript
signal simulation_ticked(tick: int)
signal unit_spawned(unit: Dictionary)
signal unit_destroyed(unit: Dictionary)
```

You don't need to know what they're for yet. Just notice that they look exactly like yours.

You can also connect signals in the editor, from the **Node** tab next to the Inspector. Godot's built-in nodes have many signals there: a `Button` has `pressed`, a `Timer` has `timeout`. Both ways do the same thing. This book connects signals in code, so you can always see the connection in the script.

## Step 13: Autoloads

Some things need to be reachable from everywhere: game settings, the list of unit stats, the current score. Godot's answer is an **autoload**. It's a script that Godot creates once when the game starts, puts in the tree, and makes available to every other script by name.

Make one:

1. In the FileSystem dock, right-click → **New → Script**. Name it `score.gd`, extending `Node`.
2. Give it one variable:

```gdscript
extends Node

var blips_expired: int = 0
```

3. Open **Project → Project Settings → Globals → Autoload**. Click **Select Script/Scene** and choose `score.gd`. Check that the row is named `Score` and **Enable** is checked under **Global Variable**. Chapter 5 shows the same [Autoload panel](05-a-fixed-rate-simulation.md#step-2-a-home-for-the-game) with `Sim` registered.

Now any script can use `Score`. Update `_on_blip_expired` in `main.gd`:

```gdscript
func _on_blip_expired(where: Vector2) -> void:
	Score.blips_expired += 1
	print("A blip expired at ", where, ". Total: ", Score.blips_expired)
```

The autoload stays alive even when you change scenes, so it's a natural home for things that outlast one screen.

This is how Starfall works too. Open Starfall's [`project.godot`](../project.godot) in a text editor and look for the `[autoload]` section:

```ini
[autoload]

RTSData="*res://scripts/engine/RTSData.gd"
SimEngine="*res://scripts/engine/SimEngine.gd"
RTSAudio="*res://scripts/RTSAudio.gd"
...
```

The entries above load [`RTSData.gd`](../scripts/engine/RTSData.gd), [`SimEngine.gd`](../scripts/engine/SimEngine.gd), and [`RTSAudio.gd`](../scripts/RTSAudio.gd). You used the data supplied by `RTSData` in Chapter 1. Because it's an autoload, any script in Starfall can look up a unit's stats with a line like `RTSData.get_unit_def("pioneer")`, without having to find or load anything first. Here's the start of that function:

```gdscript
func get_unit_def(unit_type: String) -> Dictionary:
	var id := unit_type.to_lower()
	...
```

You can read that now: a function that takes a `String` and returns a `Dictionary`, starting by making a lowercase copy of the name.

## Step 14: Seeing inside your code

Sooner or later your code won't do what you expect. You have two tools for finding out why.

**`print`** is the quick one. Add a line that prints the values you're unsure of, run, and read the Output panel. It's crude, and it's often all you need.

**Breakpoints** are the thorough one. A breakpoint pauses the game on a chosen line so you can look at every variable at that moment.

Try it. In `main.gd`, click in the narrow gutter to the left of the line number of `blip.position = where`. A red dot appears: that's a breakpoint. Run `main.tscn` and click in the window.

The game freezes, and the editor jumps to the line with the breakpoint. Open the **Debugger** tab at the bottom, then its **Stack Trace** sub-tab, if it isn't already showing. You'll see:

- **The stack trace** on the left: the chain of function calls that got here. `spawn_blip` is at the top, and below it, `_unhandled_input`, which called it.
- **The variables** on the right. Under **Locals** you'll find `where`, the click position, and `blip`, the new instance. Under **Members** you'll find the script's own variables, such as `speed` and `box`. Click the arrows to expand them.

The buttons along the top of the Debugger tab let you **Step Over** (run this line and stop on the next), **Step Into** (follow a function call inside), and **Continue** (run until the next breakpoint). Click Continue, and the game carries on as if nothing happened.

Click the red dot again to remove the breakpoint.

You'll use the debugger in Part II whenever Outpost misbehaves, and in Part III you'll use it to follow a single click all the way through Starfall.

## When it goes wrong

**"Invalid access to property or key 'position' on a base object of type 'Nil'".** A `$Name` didn't find its node, so the variable is `null` (Godot calls it `Nil` in error messages). Check the spelling and capitals against the Scene dock, and make sure the node really is a direct child. If the node is deeper, use a path: `$Panel/Box`.

**`_ready` or `_process` never runs.** Check the spelling. If you write `func _proccess(delta)`, GDScript doesn't complain; it just thinks you made a new function with an odd name, and Godot never calls it. The same goes for `_unhandled_input`.

**Nothing appears when you instance a scene.** You probably forgot `add_child()`. Also check the position: a blip at −5000 is in the tree, just not on screen.

**"Identifier 'Score' not declared in the current scope".** The autoload isn't registered, or it's registered under a different name. Check **Project Settings → Globals → Autoload**.

**"Invalid access to property or key 'speed' on a base object of type 'Dictionary'".** The key isn't in the dictionary. Check its spelling, or use `get("speed", fallback)` if it's allowed to be missing.

**A dictionary changed when you didn't expect it to.** Somewhere you kept a reference to it and changed that. Use `duplicate()` when you need an independent copy.

**Red error underlines everywhere after a paste.** The pasted code used spaces and your file uses tabs, or the other way round. In the Script editor, **Edit → Indentation → Convert Indent to Tabs** fixes the whole file.

## Try it yourself

1. Give the blip an exported `color` variable of type `Color`, and use it in `_ready` to set the colour of its `Square`. Then make right-clicks spawn red blips and left-clicks spawn blue ones.
2. Make the blip shrink as its lifetime runs out, so it fades away instead of vanishing.
3. Add a `Label` node to `main.tscn` and show `Score.blips_expired` in it, updated every time a blip expires.

*Hints:* For the first one, `$Square.color = color` sets the colour; right-click is `MOUSE_BUTTON_RIGHT`; and you can set the variable on the new instance before you call `add_child`. For the second, a node's `scale` is a `Vector2`, so `scale = Vector2.ONE * (lifetime / 1.5)` shrinks it. For the third, a `Label` shows whatever is in its `text` property, and `str()` turns a number into text.

## Recap and what's next

You now know enough GDScript to read most of Starfall and to write a game of your own:

- Typed variables with `var name: Type` or `:=`, constants with `const`, and functions with `func` and return types.
- `if`, `match`, `for`, arrays and dictionaries, including the `u.speed` shortcut and the fact that dictionaries are shared by reference.
- Scripts attach to nodes, nodes make up scenes, and Godot calls `_ready`, `_process(delta)` and `_unhandled_input(event)` for you.
- `@export` puts a variable in the Inspector, `$Name` finds a child node, and `@onready` waits for the tree.
- `preload`, `instantiate` and `add_child` create things at run time, and `queue_free` removes them.
- Signals let a node announce something without knowing who's listening.
- Autoloads are reachable from every script, which is how Starfall's `RTSData` and `SimEngine` are available everywhere.
- `print` and breakpoints show you what your code is really doing.

That's the end of Part I. You've played Starfall, changed it, and learned the language it's written in. In Part II you'll put that to work: starting from an empty project, you'll build **Outpost**, a small RTS of your own. [Chapter 3](03-a-battlefield-you-can-see.md) begins with the ground, a camera that looks down at it, and the question every RTS has to answer first: when the player clicks the screen, where on the map did they click?
