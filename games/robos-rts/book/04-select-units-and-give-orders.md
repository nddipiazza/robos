# Chapter 4 — Select units and give orders

In Chapter 3 you built a battlefield and a camera, and learned to turn any click into a map point. A battlefield with nothing on it isn't much of a game, though. In this chapter you'll put units on the field and give the player the controls every RTS player expects: click a unit to select it, drag a box to select several, right-click to send them somewhere, hold Shift to line up several moves, and press Ctrl and a number to remember a group.

## What you'll build

- A small unit scene: a coloured capsule with a green ring that shows when it's selected.
- Units stored as dictionaries with whole-number IDs, each with a list of orders.
- Click selection, box selection and Shift to add to a selection.
- Right-click to move, and Shift + right-click to queue a move after the current one.
- Control groups: Ctrl+1 to save a selection, 1 to get it back.

Start from your Chapter 3 project. The finished version is in `games/robos-rts/book/outpost/chapter-04/`.

## The idea: the game's units are data

The tempting way to make a unit in Godot is to build a scene with a script that moves itself. That works for a platformer hero. It works less well when you have dozens of units that the player selects in batches, gives orders to, and that later have to fight, gather and die by the same rules.

Outpost keeps each unit as a plain **dictionary** of facts:

```gdscript
{"id": 3, "kind": "worker", "team": 1, "pos": Vector2(30, 18), "orders": []}
```

- **`id`** is a whole number that never changes and is never reused. Anything that wants to point at a unit (a selection, a control group, later an attack target) stores this number, not the dictionary itself.
- **`kind`** says what sort of unit it is. Speed and size are looked up from the kind, so every worker moves the same way.
- **`team`** says who owns it. The player is team 1. In Chapter 8 an enemy arrives as team 2.
- **`pos`** is a map point, the `Vector2` from Chapter 3.
- **`orders`** is a list of things to do, in order. A move order is itself a small dictionary: `{"type": "move", "target": Vector2(40, 30)}`. The unit always works on the first order in the list. When that's done it removes it and starts on the next.

All units live in one dictionary, `units`, keyed by their ID. The 3D nodes you see on screen are separate. They only *draw* the units. You'll see in Chapter 5 why that split is the most important decision in the whole game.

That orders list is what makes Shift-queuing easy. A plain right-click replaces the list with one new order. Shift + right-click adds the new order to the end, so the unit finishes what it's doing first.

**Selection** is just a list of IDs: `selected`. It belongs to the player's screen, not to the game. If you had two players, each would have their own selection while sharing the same units. A **control group** is a saved copy of that list under a number key.

In this chapter each unit simply walks in a straight line towards its target, a little every frame. That's deliberately simple. It has problems that you'll fix in the next two chapters, and it's worth feeling them before fixing them.

## Build it

### Step 1: A scene that draws one unit

Make a new 3D scene with a `Node3D` root called `Unit`, and save it as `unit.tscn`. Give it two children:

1. A `MeshInstance3D` called `Body`. Give it a **New CapsuleMesh** with a radius of `0.5` and a height of `1.6`, and set the node's position to `(0, 0.8, 0)` so the capsule stands on the ground instead of being half buried.
2. A `MeshInstance3D` called `Ring`. Give it a **New TorusMesh** with an inner radius of `0.65` and an outer radius of `0.8`. Give the torus a **New StandardMaterial3D** with a bright green albedo, and set **Shading > Shading Mode** to **Unshaded** so it stays bright in shadow. Set the node's position to `(0, 0.05, 0)` and untick **Visible** in the Inspector.

Attach a script to `Unit` and save it as `unit_view.gd`:

```gdscript
extends Node3D
## Draws one unit: a coloured body and a ring that shows when it's selected.

@onready var body: MeshInstance3D = $Body
@onready var ring: MeshInstance3D = $Ring


func setup(color: Color, radius: float) -> void:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	body.material_override = material
	# The scene is built for a unit of radius 0.5, so scale it to fit.
	scale = Vector3.ONE * (radius / 0.5)


func set_selected(on: bool) -> void:
	ring.visible = on
```

`setup` colours the body and scales the whole unit to the right size. It makes a new material for each unit. If you changed the colour of a shared material instead, every unit would change colour at once. `set_selected` shows or hides the ring. That's everything a unit's view needs to do for now.

### Step 2: Unit kinds and the units dictionary

Open `main.gd`. Replace the whole file with the version below, built up over the next steps. Start with the top:

```gdscript
extends Node3D
## Chapter 4: units you can select and send around the map.

const UNIT_SCENE := preload("res://unit.tscn")

const UNIT_CATALOG = preload("res://units.json")
static var KINDS := _load_kinds()

static func _load_kinds() -> Dictionary:
	var kinds := {}
	for record in UNIT_CATALOG.data["@graph"]:
		var kind: Dictionary = record.duplicate()
		var rgb: Array = kind.color
		kind.color = Color(rgb[0], rgb[1], rgb[2])
		kinds[kind.id] = kind
	return kinds
const PLAYER_TEAM := 1
const DRAG_THRESHOLD := 8.0  # pixels the mouse must move before a click becomes a box

@onready var camera_rig: CameraRig = $CameraRig
@onready var marker: MeshInstance3D = $Marker
@onready var selection_box: ColorRect = $UI/SelectionBox

var units := {}            # unit id -> unit dictionary
var next_id := 1
var unit_views := {}       # unit id -> the node that draws it
var selected: Array[int] = []
var groups := {}           # number key -> Array[int] of unit ids

var _press_pos := Vector2.ZERO
var _left_held := false
```

Copy [the Chapter 4 `units.json`](outpost/chapter-04/units.json) to the project root. Each record in `@graph` gives a kind its speed, radius and color. The reader indexes those records by ID and converts the three color components to a Godot `Color`. Use the same IDs in `spawn_unit()`.

Then the variables. `units` and `unit_views` are both keyed by unit ID. The first holds the facts, the second holds the node that draws them. `next_id` is the next ID to hand out. The two variables starting with an underscore track the left mouse button, which you'll need for box selection. The underscore is only a hint to the reader: "this is internal to this script".

The `$UI/SelectionBox` node doesn't exist yet. You'll add it in Step 6.

### Step 3: Spawning units

```gdscript
func _ready() -> void:
	for i in 4:
		spawn_unit("worker", PLAYER_TEAM, Vector2(26 + i * 2, 18))
	for i in 3:
		spawn_unit("soldier", PLAYER_TEAM, Vector2(27 + i * 2, 22))


func spawn_unit(kind: String, team: int, pos: Vector2) -> int:
	var id := next_id
	next_id += 1
	units[id] = {"id": id, "kind": kind, "team": team, "pos": pos, "orders": []}

	var view := UNIT_SCENE.instantiate()
	add_child(view)
	view.setup(KINDS[kind].color, KINDS[kind].radius)
	view.position = Map.to_world(pos)
	unit_views[id] = view
	return id
```

`spawn_unit` does the two halves of making a unit. First the facts: take the next ID, then store the new dictionary under it. Then the picture: instance the unit scene, add it to the tree, colour it, and place it at the map point turned into a world point.

The order matters in one place. `setup` uses `body`, an `@onready` variable, and `@onready` variables are only filled in when the node enters the tree. That's why `add_child` comes before `setup`.

`for i in 4` counts `i` from 0 to 3, so the workers appear in a row 2 units apart, with the soldiers below them. Delete the `Marker` code from Chapter 3's `_unhandled_input` if you still have it, but keep the `Marker` node: you'll reuse it to show where you sent your units.

### Step 4: Walk towards the first order

```gdscript
func _process(delta: float) -> void:
	for id in units:
		var unit: Dictionary = units[id]
		_move_unit(unit, delta)
		unit_views[id].position = Map.to_world(unit.pos)


func _move_unit(unit: Dictionary, delta: float) -> void:
	if unit.orders.is_empty():
		return
	var order: Dictionary = unit.orders[0]
	var speed: float = KINDS[unit.kind].speed
	unit.pos = unit.pos.move_toward(order.target, speed * delta)
	if unit.pos.distance_to(order.target) < 0.01:
		unit.orders.pop_front()  # Arrived: start the next order, if any.
```

Every frame, each unit with an order takes one small step towards the target of its first order. `move_toward` moves a `Vector2` towards another point by at most the given distance and never overshoots, so a unit 0.05 units from its target lands exactly on it. Speed times `delta` is how far the unit can walk in this frame.

When the unit has arrived, `pop_front` removes the first order. Next frame the unit starts on whatever is now first in the list, or stands still if the list is empty.

After moving, the loop copies the unit's position to its view. Notice the direction of that copy: from the dictionary *to* the node, never the other way round.

### Step 5: Right-click to move

Now the orders themselves:

```gdscript
func order_move(ids: Array[int], target: Vector2, queue: bool) -> void:
	for id in ids:
		var unit: Dictionary = units[id]
		var order := {"type": "move", "target": target}
		if queue:
			unit.orders.append(order)
		else:
			unit.orders = [order]
```

`order_move` takes a list of IDs, so it works the same for one unit or forty. With `queue` set, the order goes to the back of each unit's list. Otherwise the list is replaced and the unit drops whatever it was doing.

The input handler is the switchboard for every mouse and key event. Here is all of it, including the parts you'll fill in over the next steps:

```gdscript
func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_LEFT:
			if event.pressed:
				_press_pos = event.position
				_left_held = true
			else:
				_left_held = false
				_finish_left_click(event.position, event.shift_pressed)
		elif event.button_index == MOUSE_BUTTON_RIGHT and event.pressed:
			_right_click(event.position, event.shift_pressed)
	elif event is InputEventMouseMotion and _left_held:
		_update_box(event.position)
	elif event is InputEventKey and event.pressed and not event.echo:
		_handle_key(event)


func _right_click(screen_pos: Vector2, shift: bool) -> void:
	if selected.is_empty():
		return
	var target := camera_rig.screen_to_map(screen_pos)
	order_move(selected, target, shift)
	marker.position = Map.to_world(target)
```

Left-clicks act when the button is **released**, not when it's pressed, because you don't yet know on the press whether the player will click or drag. The press only remembers where it happened. Right-clicks act straight away: find the map point with Chapter 3's `screen_to_map`, order every selected unit there, and move the yellow marker to show the target. `event.shift_pressed` tells you whether Shift was held during the click, so Shift turns into `queue`.

For keys, `not event.echo` skips the repeats Godot sends while a key is held down. You only want one press.

### Step 6: Click to select

Selecting with one click means finding the player's unit nearest to the clicked map point, as long as the click is close enough to touch it:

```gdscript
func _unit_at(map_point: Vector2) -> int:
	var best_id := 0
	var best_dist := INF
	for id in units:
		var unit: Dictionary = units[id]
		var dist: float = unit.pos.distance_to(map_point)
		if unit.team == PLAYER_TEAM and dist < KINDS[unit.kind].radius + 0.4 and dist < best_dist:
			best_id = id
			best_dist = dist
	return best_id
```

It returns `0` when nothing is close. Since IDs start at 1, 0 can safely mean "no unit". The extra `0.4` makes units a little easier to hit than their exact size.

The selection itself changes in one place:

```gdscript
func set_selection(ids: Array[int]) -> void:
	for id in selected:
		unit_views[id].set_selected(false)
	selected = ids
	for id in selected:
		unit_views[id].set_selected(true)
```

Turn off the rings of the old selection, remember the new list, turn on the new rings. Every way of selecting (a click, a box, a control group) goes through this function, so the rings can never disagree with `selected`.

### Step 7: Drag a box

A box needs something to draw. Open `main.tscn` and add a `CanvasLayer` child of `Main` called `UI`. A `CanvasLayer` draws 2D things on top of the 3D view. Give `UI` a `ColorRect` child called `SelectionBox`:

- Set its **Color** to a light green with a low alpha (about `0.2`) so you can see through it.
- Untick **Visible**.
- Set **Mouse > Filter** to **Ignore**.

That last setting is easy to forget and important. Controls normally catch mouse clicks, and a click caught by a control never reaches `_unhandled_input`. With **Ignore**, the box lets every click pass through to your script.

While the left button is held and the mouse moves, stretch the box between the press point and the mouse:

```gdscript
func _update_box(mouse_pos: Vector2) -> void:
	if _press_pos.distance_to(mouse_pos) < DRAG_THRESHOLD:
		return
	selection_box.visible = true
	selection_box.position = _press_pos.min(mouse_pos)
	selection_box.size = (_press_pos - mouse_pos).abs()
```

The `DRAG_THRESHOLD` check means a tiny wobble during a click doesn't turn it into a box. `min` takes the smaller x and the smaller y of the two points, which is the box's top-left corner however the player dragged. `abs` makes the size positive.

To find the units inside the box, do the opposite of Chapter 3. There you turned a screen point into a map point. Here you turn each unit's map point into a screen point and ask whether it's inside the rectangle:

```gdscript
func _units_in_box(box: Rect2) -> Array[int]:
	var result: Array[int] = []
	for id in units:
		var unit: Dictionary = units[id]
		var screen_pos := camera_rig.camera.unproject_position(Map.to_world(unit.pos))
		if unit.team == PLAYER_TEAM and box.has_point(screen_pos):
			result.append(id)
	return result
```

`unproject_position` is the camera's "where on screen would this 3D point appear?" Doing the test in screen space means the box selects exactly what the player sees inside it, even though the camera is tilted and the box covers a lopsided patch of ground.

When the button comes up, decide between a box and a click:

```gdscript
func _finish_left_click(screen_pos: Vector2, shift: bool) -> void:
	var picked: Array[int] = []
	if selection_box.visible:
		picked = _units_in_box(selection_box.get_rect())
		selection_box.visible = false
	else:
		var id := _unit_at(camera_rig.screen_to_map(screen_pos))
		if id != 0:
			picked.append(id)
	if shift:
		for id in selected:
			if not picked.has(id):
				picked.append(id)
	set_selection(picked)
```

If the box is showing, the player dragged, so take the units in the box and hide it. Otherwise it was a click, so take the unit under the cursor, if there is one. With Shift held, the old selection is added back in, skipping units already picked. Clicking empty ground without Shift picks nothing, which clears the selection. That's what players expect.

Run the game. Click a worker and its ring lights up. Drag a box around all seven units, right-click somewhere, and they all walk there. Select one soldier, right-click a spot, then hold Shift and right-click two more spots. The soldier visits all three in turn.

### Step 8: Control groups

Last, the number keys:

```gdscript
func _handle_key(event: InputEventKey) -> void:
	if event.keycode < KEY_1 or event.keycode > KEY_9:
		return
	var number: int = event.keycode - KEY_0
	if event.ctrl_pressed:
		groups[number] = selected.duplicate()
	elif groups.has(number):
		set_selection(groups[number].duplicate())
```

The key codes for 1 to 9 come one after another, so subtracting `KEY_0` turns a key into its number. Ctrl + number saves a copy of the selection. The number alone selects that saved group.

Both lines use `duplicate()`. Remember from Chapter 2 that arrays are shared by reference. Without the copy, the group and the selection would be the *same* array, and the next click that changed the selection would silently change the saved group too.

Run it. Select the soldiers and press Ctrl+1. Select the workers and press Ctrl+2. Now 1 and 2 flip between them.

### What you have, and what's wrong with it

Send all seven units to one spot and watch. They walk in straight lines, through each other, and end up stacked on a single point like one unit. Put the marker on the far side of a corner post and they walk straight through the post too.

Those are real problems and they're coming: Chapter 6 teaches units to walk around obstacles and to keep their distance from each other. There's a less visible problem as well. Each unit moves by `speed * delta`, so how far it gets depends on how fast the frames came. Chapter 5 is about why that matters, and how real RTS games avoid it.

## Peek at Starfall

Starfall stores its units the same way: as dictionaries in one big dictionary, keyed by a whole number. Starfall calls that number a **tag**. Open `games/robos-rts/scripts/RTSMain.gd` and look near the top for the player's selection:

```gdscript
var selected_tags: Array[int] = []
```

That's your `selected`, under a different name. Now search for `func _recall_group`:

```gdscript
func _recall_group(g: int) -> void:
	_prune_control_groups()
	var available := _living_tags(control_groups.get(g, []), true)
	if available.is_empty():
		_last_group_press.clear()
		return
	var now := Time.get_ticks_msec()
	var last: int = int(_last_group_press.get(g, -10000))
	_select_tags(available)
	pending_ability = ""
	if now - last < 400 and world_3d:
		var first: Dictionary = SimEngine.units[available[0]]
		_focus_camera(first["pos"])
```

It does what your `_handle_key` does, plus two things a full game needs. It drops units that have died since the group was saved, because a tag can point at a unit that no longer exists. And if you press the same number twice within 400 milliseconds, the camera jumps to the group. Your Outpost will need the first of those as soon as units can die, in Chapter 8.

Starfall's box selection, `_complete_box_selection`, also decides between "click" and "box" by the size of the dragged rectangle, just like your `DRAG_THRESHOLD`.

## When it goes wrong

**Clicks do nothing after you added the selection box.** The `SelectionBox` (or another control) is catching the mouse. Set its **Mouse > Filter** to **Ignore**.

**"Invalid call. Nonexistent function 'setup' in base 'Node3D'".** The `Unit` scene's root has no script, or the script isn't `unit_view.gd`. Open `unit.tscn` and check the script icon on the root node.

**Saving a group and then clicking another unit changes the group too.** The `duplicate()` is missing in `_handle_key`, so the group and the selection are one shared array.

**The box selects units that aren't inside it, or misses some.** Check that you're testing `unproject_position` of the unit's *world* point (`Map.to_world(unit.pos)`), not the map point itself.

## Try it yourself

1. **Double-tap to jump.** Copy Starfall's idea: if the same number key is pressed twice within 400 milliseconds, move the camera rig to the first unit in the group. *Hint:* `Time.get_ticks_msec()` gives the current time in milliseconds. Store the time of the last press for each number, and set `camera_rig.position = Map.to_world(unit.pos)`.
2. **Select all of a kind.** Make a double-click on a unit select every unit of the same kind that's on screen. *Hint:* `event.double_click` is true on the second click of a double-click. Reuse `_units_in_box` with the whole screen, `get_viewport().get_visible_rect()`, and keep only the IDs with the right kind.

## Recap and what's next

Outpost now has units, and the units are data: dictionaries with fixed IDs and a list of orders, drawn by separate nodes that only copy their position. The player can select by click, box or control group, and send units with or without Shift-queuing. In Chapter 5 you'll move the units out of `main.gd` into a simulation that ticks at a fixed rate, and you'll see why every serious RTS does this.
