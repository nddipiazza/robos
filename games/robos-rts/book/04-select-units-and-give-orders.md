# Chapter 4 — Select units and give orders

In Chapter 3 you built a battlefield and a camera, and learned to turn any click into a map point. A battlefield with nothing on it isn't much of a game, though. In this chapter you'll put units on the field and give the player the controls every RTS player expects: click a unit to select it, drag a box to select several, right-click to send them somewhere, hold Shift to line up several moves, and press Ctrl and a number to remember a group.

## What you'll build

- A small unit scene: a coloured capsule with a green ring that shows when it's selected.
- Units stored as dictionaries with whole-number IDs, each with a list of orders.
- Click selection, box selection and Shift to add to a selection.
- Right-click to move, and Shift + right-click to queue a move after the current one.
- Control groups: Ctrl+1 to save a selection, 1 to get it back.

Continue in the Outpost project you used for Chapter 3. You'll build on its scene and scripts as you add units and controls. Before making changes, open `main.tscn` and press **F6**. Pan with the arrow keys and click the grass to place the marker. If you need a starting scene, import the [Chapter 3 checkpoint](outpost/chapter-03/project.godot) as its own Godot project. The [finished Chapter 4 project](outpost/chapter-04/project.godot) is there to compare against.

Save your changes, stop the running game, and open `main.tscn` before each **F6 check**. You'll test one new behavior at a time.

## Build it

### Step 1: See one unit on the field

Make a new 3D scene with a `Node3D` root named `Unit` and save it as `unit.tscn` in your project root. Give it two children.

1. Add a `MeshInstance3D` called `Body`. In the Inspector's **Mesh** dropdown, choose **New CapsuleMesh**. Open the mesh and set **Radius** to `0.5` and **Height** to `1.6`. On the `Body` node, set **Transform > Position** to `(0, 0.8, 0)` so the capsule stands on the ground.
2. Add a `MeshInstance3D` called `Ring`. In **Mesh**, choose **New TorusMesh**, a mesh shaped like a ring. Set **Inner Radius** to `0.65` and **Outer Radius** to `0.8`. Inside the mesh, choose **Material > New StandardMaterial3D**. Open the material, pick green in **Albedo > Color**, and set **Shading > Shading Mode** to **Unshaded**. Set the `Ring` node's position to `(0, 0.05, 0)`. Leave it visible for the preview.

Save `unit.tscn`. Open `main.tscn`, drag `unit.tscn` from **FileSystem** onto `Main` in the **Scene** dock, and set that instance's position to `(28, 0, 18)`.

**F6 check.** Find a light-colored capsule standing on the grass. The green ring should sit around its feet. If you ran `unit.tscn` and see no battlefield, open `main.tscn` and run that scene.

Stop the game and remove the preview instance from `main.tscn` in the **Scene** dock. Next, open the original `unit.tscn`, select `Ring`, and turn off **Visible**. Save both scenes. The game will create its own units in the next step and turn their rings on when you select them.

### Step 2: Spawn workers and soldiers from data

The scene you just made is the part that draws a unit. Attach `unit_view.gd` to the root of `unit.tscn`. Give it two jobs. `setup()` colors and sizes the unit, and `set_selected()` shows or hides the ring.

```gdscript
extends Node3D

@onready var body: MeshInstance3D = $Body  # The capsule mesh.
@onready var ring: MeshInstance3D = $Ring  # Hidden until selected.


func setup(color: Color, radius: float) -> void:
	var material := StandardMaterial3D.new()  # Each unit gets its own.
	material.albedo_color = color
	body.material_override = material
	scale = Vector3.ONE * (radius / 0.5)  # 0.5 is the modeled radius.


func set_selected(on: bool) -> void:
	ring.visible = on
```

Each capsule gets its own material, so changing a worker's color won't recolor every soldier. The scale uses the radius of the capsule you built in Step 1 as its starting size.

Save [`units.json`](outpost/chapter-04/units.json) at your Outpost project root beside `project.godot`. Open it once and find the `worker` and `soldier` entries in `@graph`. This catalog supplies their color, radius, and speed.

Open the `main.gd` you wrote in Chapter 3. Insert these declarations above the existing `@onready var camera_rig` line. Both dictionaries use the same unit ID. `units` holds the unit's game state, and `unit_views` holds the 3D node that draws it.

```gdscript
const UNIT_SCENE := preload("res://unit.tscn")  # Template for each view.
const UNIT_CATALOG = preload("res://units.json")  # Worker and soldier data.
const PLAYER_TEAM := 1  # Units the player can select.

static var KINDS := _load_kinds()  # Look up stats by kind ID.

var units := {}  # Unit ID → game state.
var next_id := 1  # Reserve 0 for "no unit."
var unit_views := {}  # Same unit ID → node that draws it.
```

At the end of `main.gd`, after the existing `_unhandled_input()`, add these three functions. Godot calls `_ready()` when the battlefield is ready, so the two rows appear as soon as you run the scene.

```gdscript
static func _load_kinds() -> Dictionary:
	var kinds := {}
	for record in UNIT_CATALOG.data["@graph"]:
		var kind: Dictionary = record.duplicate()  # Leave the JSON record intact.
		var rgb: Array = kind.color
		kind.color = Color(rgb[0], rgb[1], rgb[2])
		kinds[kind.id] = kind
	return kinds


func _ready() -> void:
	for i in 4:  # Four workers, spaced two units apart.
		spawn_unit("worker", PLAYER_TEAM, Vector2(26 + i * 2, 18))
	for i in 3:  # Three soldiers in a second row.
		spawn_unit("soldier", PLAYER_TEAM, Vector2(27 + i * 2, 22))


func spawn_unit(kind: String, team: int, pos: Vector2) -> int:
	var id := next_id
	next_id += 1  # Give the next unit a different ID.
	units[id] = {"id": id, "kind": kind, "team": team, "pos": pos, "orders": []}

	var view := UNIT_SCENE.instantiate()
	add_child(view)  # The view's @onready fields are now available.
	view.setup(KINDS[kind].color, KINDS[kind].radius)
	view.position = Map.to_world(pos)  # Place the view in 3D.
	unit_views[id] = view
	return id
```

`_load_kinds()` indexes the JSON records by their kind IDs and turns each list of three color values into a Godot `Color`. `spawn_unit()` gives each actual unit its own numbered ID, starting at 1. It adds the view to the scene before calling `setup()` so Godot can fill in the view's `@onready` references to `Body` and `Ring`.

**F6 check.** Count four gold workers and three slightly larger blue soldiers. Their rings should be hidden. Click bare grass to check that your Chapter 3 marker still follows the click. Scroll in to see the formation up close.

![Outpost shows four gold workers and three larger blue soldiers in two rows, with the yellow order marker between them.](images/outpost-ch04-spawn.webp)

### Step 3: Click a unit and see its ring light up

A left-click still becomes a map point through Chapter 3's `screen_to_map()`. This time we'll use it to find the nearest player unit within reach and light up its ring. Add this line below `var unit_views := {}`.

```gdscript
var selected: Array[int] = []  # IDs of the highlighted units.
```

Find the existing `_unhandled_input()` in `main.gd`. Keep the `func` line and swap its indented body for the block below so a left-button release selects a unit. You'll use the existing `marker` reference again in Step 4.

```gdscript
	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_LEFT and not event.pressed:
			_finish_left_click(event.position)  # Select on release.
```

Add these selection functions at the end of the file. `_finish_left_click()` calls `screen_to_map()` through the `camera_rig` reference from Chapter 3.

```gdscript
func _finish_left_click(screen_pos: Vector2) -> void:
	var picked: Array[int] = []  # Empty if the click misses.
	var id := _unit_at(camera_rig.screen_to_map(screen_pos))
	if id != 0:
		picked.append(id)
	set_selection(picked)


func _unit_at(map_point: Vector2) -> int:
	var best_id := 0  # 0 means no eligible unit was hit.
	var best_dist := INF  # Any hit starts closer than this.
	for id in units:
		var unit: Dictionary = units[id]
		var dist: float = unit.pos.distance_to(map_point)
		if unit.team == PLAYER_TEAM and dist < KINDS[unit.kind].radius + 0.4 and dist < best_dist:
			best_id = id
			best_dist = dist
	return best_id


func set_selection(ids: Array[int]) -> void:
	for id in selected:
		unit_views[id].set_selected(false)  # Clear the old rings.
	selected = ids
	for id in selected:
		unit_views[id].set_selected(true)  # Light up the new rings.
```

Click near a unit's base to hit its map position. The extra `0.4` gives the click a little room. If `_unit_at()` returns `0`, there was no hit, so the new selection stays empty. We act on release so a later step can use the time between press and release to draw a box.

**F6 check.** Click one worker's feet. Its green ring lights up. Click a soldier and watch the ring switch to it. Click bare grass and the ring disappears.

### Step 4: Right-click and watch one unit walk

Give each selected unit a move order with a destination. On every frame, the unit takes a step toward the first order in its list. The view follows the new map position.

Add these functions to `main.gd`. A unit with an empty list stands still. Once it reaches the target, `pop_front()` removes the finished order. `_right_click()` moves the same marker you used in Chapter 3 to show the destination.

```gdscript
func _process(delta: float) -> void:
	for id in units:
		var unit: Dictionary = units[id]
		_move_unit(unit, delta)
		unit_views[id].position = Map.to_world(unit.pos)  # Draw the updated state.


func _move_unit(unit: Dictionary, delta: float) -> void:
	if unit.orders.is_empty():
		return  # Idle.
	var order: Dictionary = unit.orders[0]  # Work on the first order.
	var speed: float = KINDS[unit.kind].speed
	unit.pos = unit.pos.move_toward(order.target, speed * delta)
	if unit.pos.distance_to(order.target) < 0.01:
		unit.orders.pop_front()  # Arrived. Take the next order on a later frame.


func order_move(ids: Array[int], target: Vector2) -> void:
	for id in ids:
		var unit: Dictionary = units[id]
		unit.orders = [{"type": "move", "target": target}]  # Replace old orders.


func _right_click(screen_pos: Vector2) -> void:
	if selected.is_empty():
		return  # The player has nobody to order.
	var target := camera_rig.screen_to_map(screen_pos)
	order_move(selected, target)
	marker.position = Map.to_world(target)  # Show the destination.
```

Inside `_unhandled_input()`, add this `elif` aligned with the left-button check, under `if event is InputEventMouseButton:`.

```gdscript
		elif event.button_index == MOUSE_BUTTON_RIGHT and event.pressed:
			_right_click(event.position)  # Move on press.
```

**F6 check.** Right-click bare ground before selecting a unit. Nothing moves. Select one worker, then right-click nearby. The yellow marker jumps to the destination and the worker walks to it. Right-click in a different direction before it arrives and watch the worker turn toward the new target.

### Step 5: Queue a second destination with Shift

A normal move replaces the unit's orders. Shift + right-click should leave the current order in place and add one at the end. Replace `order_move()` with this version.

```gdscript
func order_move(ids: Array[int], target: Vector2, queue: bool) -> void:
	for id in ids:
		var unit: Dictionary = units[id]
		var order := {"type": "move", "target": target}
		if queue:
			unit.orders.append(order)  # Shift adds a stop after the current one.
		else:
			unit.orders = [order]  # A plain click clears the queue.
```

Connect the input to the new parameter in three places before running again.

- In `_unhandled_input()`, change the call to `_right_click(event.position, event.shift_pressed)`.
- Give `_right_click()` a second parameter, `shift: bool`.
- In `_right_click()`, change the call to `order_move(selected, target, shift)`.

**F6 check.** Select one soldier and right-click across the field. While it is walking, hold Shift and right-click a second spot off to the side. The marker shows the newest destination right away. The soldier reaches the first spot, turns, and walks to the second. A plain right-click should still take effect immediately.

### Step 6: Draw the selection box

First get the rectangle on screen. Open `main.tscn` and add a `CanvasLayer` child of `Main` named `UI`. It draws 2D controls over the battlefield. Add a `ColorRect` child of `UI` named `SelectionBox`. Set its **Color** to light green with alpha around `0.2`, turn off **Visible**, and set **Mouse > Filter** to **Ignore** so mouse events reach the scripts beneath it. Save the scene.

Add these declarations near the top of `main.gd`. `_press_pos` remembers the corner where the drag started. The minimum drag distance keeps a little mouse wobble from drawing a box.

```gdscript
const DRAG_THRESHOLD := 8.0  # Minimum drag length in pixels.

@onready var selection_box: ColorRect = $UI/SelectionBox

var _press_pos := Vector2.ZERO  # Where the drag starts.
var _left_held := false  # Watch for motion while the button is down.
```

Update the existing `_unhandled_input()` in `main.gd` to match the complete function below. Keep your other functions. The outer mouse-button check accepts both presses and releases. Test `event.pressed` inside the left-button branch so a press can start the drag and a release can end it.

```gdscript
func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:  # Both press and release arrive here.
		if event.button_index == MOUSE_BUTTON_LEFT:
			if event.pressed:
				_press_pos = event.position  # Save the first corner.
				_left_held = true
			else:
				_left_held = false
				selection_box.visible = false  # The preview ends on release.
				_finish_left_click(event.position)
		elif event.button_index == MOUSE_BUTTON_RIGHT and event.pressed:
			_right_click(event.position, event.shift_pressed)
	elif event is InputEventMouseMotion and _left_held:
		_update_box(event.position)  # Use the cursor as the opposite corner.
```

Add `_update_box()` at the end of the file so motion can resize the rectangle.

```gdscript
func _update_box(mouse_pos: Vector2) -> void:
	if _press_pos.distance_to(mouse_pos) < DRAG_THRESHOLD:
		return  # A small wobble still counts as a click.
	selection_box.visible = true
	selection_box.position = _press_pos.min(mouse_pos)  # Top-left corner.
	selection_box.size = (_press_pos - mouse_pos).abs()  # Positive width and height.
```

`min()` finds the top-left corner even when you drag up or left. The absolute difference gives the box a positive width and height.

**F6 check.** Start just below the workers and drag up and across their row with the left button held. You should see a translucent box grow between the two corners. When you release, the box disappears. The release still uses single-click selection in this step.

![A translucent green selection box stretches around the Outpost workers as the mouse drags across the field.](images/outpost-ch04-box.webp)

### Step 7: Select the units inside the box

The rectangle uses screen coordinates. To compare a unit with it, convert the unit's map point to a 3D point, then use the camera's `unproject_position()` to find where that point appears on screen. Here we test the point at each unit's feet.

In the release branch of `_unhandled_input()`, keep `_left_held = false`. Remove `selection_box.visible = false` there and change the next line to `_finish_left_click(event.position, event.shift_pressed)`. The selection function needs to see the box before hiding it.

Add `_units_in_box()` and replace the earlier `_finish_left_click()` with this version.

```gdscript
func _units_in_box(box: Rect2) -> Array[int]:
	var result: Array[int] = []
	for id in units:
		var unit: Dictionary = units[id]
		var screen_pos := camera_rig.camera.unproject_position(Map.to_world(unit.pos))
		if unit.team == PLAYER_TEAM and box.has_point(screen_pos):  # Feet inside.
			result.append(id)
	return result


func _finish_left_click(screen_pos: Vector2, shift: bool) -> void:
	var picked: Array[int] = []
	if selection_box.visible:
		picked = _units_in_box(selection_box.get_rect())  # Read before hiding.
		selection_box.visible = false
	else:  # No drag box, so look for a single unit.
		var id := _unit_at(camera_rig.screen_to_map(screen_pos))
		if id != 0:
			picked.append(id)
	if shift:  # Keep old picks as well as the new ones.
		for id in selected:
			if not picked.has(id):  # Avoid duplicate IDs.
				picked.append(id)
	set_selection(picked)
```

**F6 check.** Box the workers and release. Only their rings should light up. Hold Shift and click one soldier to add it. Right-click and watch only those selected units move. Click bare grass to clear the selection.

### Step 8: Save and recall a control group

A control group stores a snapshot of the selected IDs under a number key. Add `var groups := {}` near `selected`. Then add this branch at the end of `_unhandled_input()`, aligned with the mouse-motion `elif`. `event.echo` is true for the repeats sent while you hold a key, so this only acts on the first press.

```gdscript
	elif event is InputEventKey and event.pressed and not event.echo:
		_handle_key(event)  # Handle one press, even if held.
```

Add the key handler.

```gdscript
func _handle_key(event: InputEventKey) -> void:
	if event.keycode < KEY_1 or event.keycode > KEY_9:
		return
	var number: int = event.keycode - KEY_0  # Convert the key code to 1–9.
	if event.ctrl_pressed:
		groups[number] = selected.duplicate()  # Save an independent copy.
	elif groups.has(number):
		set_selection(groups[number].duplicate())  # Recall into a fresh array.
```

Subtracting `KEY_0` turns the key code into a group number. `duplicate()` keeps the saved IDs in their own array. You can change the current selection without changing the group.

**F6 check.** Box the soldiers and press **Ctrl+1**. Box the workers and press **Ctrl+2**. Click empty ground to clear the rings. Press **1**, then **2**, and watch the rings switch between the groups.

### What you have, and what's wrong with it

Send all seven units to one spot. They walk in straight lines and stack at the destination. Send them behind a corner post and they walk through it. Chapter 6 will give the units paths around obstacles and room to pass each other. First, Chapter 5 will move the game rules out of the frame loop so the simulation advances at a fixed rate.

## Peek at Starfall

Starfall stores its units the same way: as dictionaries in one big dictionary, keyed by a whole number. Starfall calls that number a **tag**. Open [`games/robos-rts/scripts/RTSMain.gd`](../scripts/RTSMain.gd) and look near the top for the player's selection:

```gdscript
var selected_tags: Array[int] = []  # Starfall calls unit IDs tags.
```

That's your `selected`, under a different name. Now search for `func _recall_group`:

```gdscript
func _recall_group(g: int) -> void:
	_prune_control_groups()  # Drop stale entries from saved groups.
	var available := _living_tags(control_groups.get(g, []), true)
	if available.is_empty():
		_last_group_press.clear()
		return
	var now := Time.get_ticks_msec()
	var last: int = int(_last_group_press.get(g, -10000))
	_select_tags(available)  # Select the units that are still available.
	pending_ability = ""
	if now - last < 400 and world_3d:  # A second press within 400 ms.
		var first: Dictionary = SimEngine.units[available[0]]
		_focus_camera(first["pos"])
```

It does what your `_handle_key` does, plus two things a full game needs. It drops units that have died since the group was saved, because a tag can point at a unit that no longer exists. And if you press the same number twice within 400 milliseconds, the camera jumps to the group. Your Outpost will need the first of those as soon as units can die, in Chapter 8.

Starfall's box selection, `_complete_box_selection`, also decides between "click" and "box" by the size of the dragged rectangle, just like your `DRAG_THRESHOLD`.

## When it goes wrong

**Clicks do nothing after you added the selection box.** The `SelectionBox` (or another control) is catching the mouse. Set its **Mouse > Filter** to **Ignore**.

**The box stays visible after you release the mouse.** Check the outer `if event is InputEventMouseButton:` in `_unhandled_input()`. If it also checks `and event.pressed`, the release never reaches the inner `else` that ends the drag.

**"Invalid call. Nonexistent function 'setup' in base 'Node3D'".** The `Unit` scene's root has no script, or the script isn't `unit_view.gd`. Open `unit.tscn` and check the script icon on the root node.

**Saving a group and then clicking another unit changes the group too.** The `duplicate()` is missing in `_handle_key`, so the group and the selection are one shared array.

**The box selects units that aren't inside it, or misses some.** Check that you're testing `unproject_position` of the unit's *world* point (`Map.to_world(unit.pos)`), not the map point itself.

## Try it yourself

1. **Double-tap to jump.** Copy Starfall's idea: if the same number key is pressed twice within 400 milliseconds, move the camera rig to the first unit in the group. *Hint:* `Time.get_ticks_msec()` gives the current time in milliseconds. Store the time of the last press for each number, and set `camera_rig.position = Map.to_world(unit.pos)`.
2. **Select all of a kind.** Make a double-click on a unit select every unit of the same kind that's on screen. *Hint:* `event.double_click` is true on the second click of a double-click. Reuse `_units_in_box` with the whole screen, `get_viewport().get_visible_rect()`, and keep only the IDs with the right kind.

## Recap and what's next

Outpost now has units, and the units are data: dictionaries with fixed IDs and a list of orders, drawn by separate nodes that only copy their position. The player can select by click, box or control group, and send units with or without Shift-queuing. In Chapter 5 you'll move the units out of `main.gd` into a simulation that ticks at a fixed rate, and you'll see why every serious RTS does this.
