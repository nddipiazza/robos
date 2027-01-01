---
layout: default
title: "A Battlefield You Can See: Chapter 3 with Its Prompts"
seo_title: "A battlefield you can see: a book chapter and every prompt behind it"
description: "Learn to build an RTS battlefield in Godot 4, then press “Prove human origins” to read all 104 messages Nicholas DiPiazza sent Codex to make the book."
og_type: article
og_image: /assets/human-origin/starfall-chapter-3-og.jpg
og_image_alt: "Three Starfall Command howitzers fire on a swarm of purple bugs. A yellow note from the author to the AI reads: confusing. fix it."
og_image_width: 1200
og_image_height: 630
permalink: /human-origin-ai-assisted-content/starfall-command-chapter-3/
body_class: human-origin
extra_css: /assets/human-origin.css
---
<header class="wrap origin-head origin-chapter-head">
  <h1>A battlefield you can see</h1>
  <p class="origin-lead">Chapter 3 of <a class="origin-link" href="{{ '/books/starfall-command/#03-a-battlefield-you-can-see' | relative_url }}">Building a StarCraft II–Style RTS in Godot 4</a>. Nicholas DiPiazza directed the chapter and gave feedback during development. Codex helped draft it. The book shows the chapter’s current human review status.</p>
  <p class="origin-actions"><button class="btn" type="button" data-proof-open>Prove human origins</button></p>
</header>

{% include human-origin-proof.html %}

<article class="wrap origin-chapter" markdown="1">

At the end of Chapter 2 you could make nodes, attach scripts, react to a mouse click and print a `Vector2`. That is enough to start a real game. From here until Chapter 8 you'll build **Outpost**, a small real-time strategy game, one piece per chapter. By the end it will have workers mining crystal, a base and a barracks, soldiers that fight, and an enemy that fights back.

Every RTS starts in the same place: a piece of ground, a camera looking down at it at an angle, and a question that sounds simple. When the player clicks somewhere on the screen, *where on the map* did they click? Units, orders, buildings and fights all depend on the answer, so it's the first thing to build.

## What you'll build

- A new Godot project called Outpost, with a flat green battlefield.
- A camera that looks down at an angle, pans with the arrow keys and zooms with the mouse wheel.
- A small `Map` script that converts between map points and 3D world points.
- A yellow marker that jumps to wherever you click on the ground.

The finished project for this chapter is in [`games/robos-rts/book/outpost/chapter-03/`](https://github.com/nddipiazza/robos/tree/main/games/robos-rts/book/outpost/chapter-03/). If you get stuck, open it in Godot and compare it with yours.

## The idea: two kinds of position

Look at an RTS from above and the battlefield is really a flat map. A unit is *at* a spot on that map, the way a game piece sits on a board. Whether there are hills, or the camera is tilted, or the unit is drawn as a soldier, doesn't change which square it stands on.

So Outpost uses two kinds of position:

- A **map point** is a `Vector2`. It's where something is on the board, for example `Vector2(32, 20)`. Our map is 64 units wide and 40 units tall, so map points run from `(0, 0)` in one corner to `(64, 40)` in the opposite one.
- A **world point** is a `Vector3`. It's where Godot draws something in 3D space. Godot's "up" is the y axis, so the ground is the flat plane where y is 0.

The conversion between the two is just a renaming. Map `x` stays world `x`. Map `y` becomes world `z`, and world `y` is the height above the ground:

```text
map point (x, y)   <->   world point (x, 0, y)
```

Why bother with two kinds? Because most of the game doesn't care about 3D. Deciding whether a soldier is in range, finding a path around a rock, or checking that a building fits are all easier on a flat map. You'll keep game positions as `Vector2` and only turn them into `Vector3` when something has to be drawn. Starfall Command does the same thing, and you'll see why it matters even more in Chapter 5.

The second idea is how a click becomes a map point. The mouse gives you a screen position in pixels. The camera can turn that pixel into a **ray**: a starting point (the camera's lens) and a direction pointing into the scene, through that pixel. Follow the ray until it hits the ground, and the hit point is where the player clicked.

```text
        camera
          \
           \   ray through the clicked pixel
            \
  -----------X-----------  ground (height 0)
             ^ the map point you clicked
```

Godot’s `intersects_ray()` finds where the camera ray crosses Outpost’s ground plane at world `y = 0`.
{: #passage-ground-ray .passage}

## Build it

### Step 1: Make the project

Open Godot 4.8 and click **New Project**, as you did in Chapter 2:

1. Name it `Outpost` and choose an empty folder, such as `~/godot-projects/Outpost`.
2. Choose the **Compatibility** renderer.
3. Click **Create & Edit**.

You'll keep working in this one project until the end of Chapter 8. Each later chapter starts where the previous one stopped.

### Step 2: Lay down the ground

In the Scene dock, choose **3D Scene**. Godot makes a `Node3D` root. Rename it `Main`, then save the scene as `main.tscn` with **Ctrl+S**.

Now add the ground:

1. Select `Main`, click **+** (Add Child Node), and add a `MeshInstance3D`. Rename it `Ground`.
2. In the Inspector, click the empty **Mesh** field and pick **New PlaneMesh**.
3. Click the new PlaneMesh to open it. Set **Size** to `64` by `40`.
4. Still inside the PlaneMesh, click **Material** and pick **New StandardMaterial3D**. Open it and set **Albedo > Color** to a grassy green.
5. Back on the `Ground` node, set **Transform > Position** to `(32, 0, 20)`.

The `Ground` node’s position is the **center** of the field. We want one corner at the world origin `(0, 0, 0)`. From that corner, the center is `32` units along `X` (half of 64) and `20` units along `Z` (half of 40). Leave `Y` at `0` to keep the ground at that elevation. The field now spans `0` to `64` along `X` and `0` to `40` along `Z`, matching the 2D map.
{: #passage-ground .passage}

A flat green plane is hard to read when it moves, so add a few landmarks. Add a `MeshInstance3D` called `PostNW` with a **New BoxMesh** of size `(1, 2, 1)` and a grey material, and set its position to `(2, 1, 2)`. Duplicate it with **Ctrl+D** three times and move the copies to `(62, 1, 2)`, `(2, 1, 38)` and `(62, 1, 38)`. You now have a post near each corner. The y of 1 lifts each box so it stands on the ground instead of sinking halfway into it.

### Step 3: Light the scene

Without light, 3D meshes are dark. Add two more children of `Main`:

- A `DirectionalLight3D` called `Sun`. Set its **Rotation** to about `(-50, -30, 0)` degrees so it shines down at a slant, and tick **Shadow > Enabled**.
- A `WorldEnvironment`. Give it a **New Environment**. In that Environment, set **Background > Mode** to **Custom Color** with a dark blue-grey, and set **Ambient Light > Source** to **Color** with a soft light blue and an energy of about `0.5`. Ambient light keeps the shaded sides of objects from turning black.

### Step 4: A camera on a rig

An RTS camera has two jobs. It slides across the map, and it moves closer or further away. Both are easier if you split the camera into two nodes:

- A **rig**, a plain `Node3D` that sits on the ground at the point you're looking at. Panning moves the rig.
- The **camera**, a child of the rig, raised up and pulled back, tilted to look down at the rig. Zooming changes how high it sits.

Because the camera is a child, it follows the rig wherever the rig goes. You never have to recompute the camera's angle when you pan.

1. Add a `Node3D` child of `Main` and call it `CameraRig`. Set its position to `(32, 0, 20)`, the middle of the map.
2. Add a `Camera3D` as a child of `CameraRig`. Leave its name as `Camera3D`.
3. On the camera, set **Position** to `(0, 26, 18.2)` and **Rotation** to `(-55, 0, 0)` degrees. Tick **Current**.

**Current** tells Godot to draw the battlefield from this camera when you run the scene. If you add more cameras later, only one supplies the game view at a time. [Godot’s Camera3D reference](https://docs.godotengine.org/en/4.8/classes/class_camera3d.html#class-camera3d-property-current)
{: #passage-current .passage}

The camera is 26 units up and 18.2 units back, so the line from the camera down to the rig slopes at about 55 degrees, the same angle the camera is tilted. That's why it looks straight at the rig. The number 18.2 is 26 × 0.7. Keep that ratio in mind, because the zoom code will use it.

Press **F6** to run the scene. You should see the green field from above at an angle, with two posts at the far corners. The nearer posts may fall outside the frame, depending on the shape of the game window. Nothing moves yet.

[![Outpost’s F6 preview shows a green field narrowing toward its far edge, with a gray post in each far corner.](/books/starfall-command/0.1.0/images/outpost-step4-camera-preview.webp)](/books/starfall-command/0.1.0/images/outpost-step4-camera-preview.webp)
{: #passage-preview .passage}

*The F6 preview at the end of Step 4.*

### Step 5: Name the arrow keys

Godot lets you give a key a name, called an **input action**, and then ask "is the `camera_left` action pressed?" instead of "is the Left arrow pressed?". That way your code doesn't care which key the player picked, and you can change the keys later in one place.

Open **Project > Project Settings > Input Map**. In the **Add New Action** box, type `camera_left` and click **Add**. Do the same for `camera_right`, `camera_up` and `camera_down`. Type each name exactly as shown, including the underscore, so `Input.get_vector()` can find it in Step 7.
{: #passage-input-map .passage}

Each action needs a key. Click the **+** next to `camera_left`, press the **Left** arrow and click **OK**. Give the other three the Right, Up and Down arrows.

[![Godot’s Input Map tab showing four camera actions, their arrow key bindings, and the plus button at the far right of each action.](/books/starfall-command/0.1.0/images/outpost-input-map.webp)](/books/starfall-command/0.1.0/images/outpost-input-map.webp)

*Use **Add New Action** for the action’s name. The **+** on its row adds the key. When you finish, each action should have one arrow key underneath it.*

You'll use letter keys for building and training in later chapters, so the camera only gets the arrows.

### Step 6: The Map script

Both the camera and the click code will convert between map points and world points. Write that once, in a script that anything in the project can use.

In the FileSystem dock, right-click `res://` and choose **New > Script...**. Set **Inherits** to `RefCounted`, name it `map.gd`, and replace its contents with this:

```gdscript
class_name Map
## Converts between map points (Vector2) and world points (Vector3).
##
## The map is a flat rectangle. A map point (x, y) sits on the ground at
## world (x, 0, y), so map "y" becomes world "z".

const SIZE := Vector2(64, 40)


static func to_world(map_point: Vector2, height := 0.0) -> Vector3:
	return Vector3(map_point.x, height, map_point.y)


static func to_map(world_point: Vector3) -> Vector2:
	return Vector2(world_point.x, world_point.z)
```

Godot uses `RefCounted` when a script leaves out `extends`, so you can omit `extends RefCounted` and start `map.gd` with `class_name Map`.
{: #passage-refcounted .passage}

Two new words are doing the work here.

**`class_name Map`** registers the script under a global name. Any other script can now write `Map.SIZE` or `Map.to_world(...)` without loading the file first. You don't need to add it anywhere, unlike the autoload you met in Chapter 2. Saving the file is enough.

**`static func`** declares a function that belongs to the script itself rather than to an object made from it. You call it straight on the name, as in `Map.to_world(p)`. You never write `Map.new()`. That's right for a converter, which has no data of its own.

The lines starting with `##` are documentation comments. Godot shows them when you hover over the name.

### Step 7: Pan and zoom

Select `CameraRig`, click the script icon in the Scene dock, and create `camera_rig.gd`. Start with the top of the file:

```gdscript
class_name CameraRig
extends Node3D
## A point on the ground that the camera looks at. Move the rig to pan,
## change the camera's height to zoom.

@export var pan_speed := 30.0
@export var zoom_step := 3.0
@export var min_height := 10.0
@export var max_height := 50.0
@export var height := 26.0

const GROUND := Plane(Vector3.UP, 0.0)

@onready var camera: Camera3D = $Camera3D
```

This block sets the rig’s pan and zoom defaults, defines the ground plane used to locate clicks, and gets the child `Camera3D` the rig controls.
{: #passage-rig-setup .passage}

The `@export` lines are the knobs from Chapter 2. They show up in the Inspector when the rig is selected, so you can tune the feel without touching the code. `GROUND` is a `Plane`: an endless flat surface, here the one facing up at height 0. You'll use it for the click in a moment.

In the last line, `@onready` waits until the rig and its children are in the running scene to assign `camera`, just before the rig’s `_ready()` function runs. `$Camera3D` is short for `get_node("Camera3D")` and looks up the child you named `Camera3D` in Step 4. The `: Camera3D` before the equals sign declares the type of node the variable holds. [Godot’s guide to `@onready`](https://docs.godotengine.org/en/4.8/tutorials/scripting/gdscript/gdscript_basics.html#onready-annotation)
{: #passage-onready .passage}

Add `_process()` and `_pan()` below the settings in `camera_rig.gd`. Godot calls `_process()` once per frame while the scene runs and passes in `delta`, the seconds since the previous call. The callback checks the arrow keys so the camera keeps sliding while you hold a key. It calls `_pan()` to move the rig and keep it within the field. [Godot’s guide to frame updates](https://docs.godotengine.org/en/4.8/tutorials/scripting/idle_and_physics_processing.html)
{: #passage-process .passage}

```gdscript
func _process(delta: float) -> void:
	var dir := Input.get_vector("camera_left", "camera_right", "camera_up", "camera_down")
	_pan(dir * pan_speed * delta)


func _pan(offset: Vector2) -> void:
	position += Vector3(offset.x, 0.0, offset.y)
	position.x = clampf(position.x, 0.0, Map.SIZE.x)
	position.z = clampf(position.z, 0.0, Map.SIZE.y)
```

`Input.get_vector()` reads the four input actions from Step 5 and returns a `Vector2`. Holding Right gives `(1, 0)`, and holding Up gives `(0, -1)`. A diagonal still has length 1, so it moves at the same speed. Multiplying the direction by `pan_speed * delta` gives the distance to move this frame. A slower frame covers a little more distance, keeping the speed steady.

`_pan()` takes that map offset and moves the rig along world `x` and `z`. Its two `clampf()` calls stop the rig at the edge of the field.

To zoom, slide the camera closer to or farther from the rig along the tilted line you set up in Step 4. Zooming listens for the mouse wheel.
{: #passage-zoom .passage}

```gdscript
func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_WHEEL_UP:
			height -= zoom_step
			_apply_height()
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			height += zoom_step
			_apply_height()


func _apply_height() -> void:
	height = clampf(height, min_height, max_height)
	# Keep the same viewing angle: back off 0.7 units for every unit of height.
	camera.position = Vector3(0.0, height, height * 0.7)
```

Each wheel notch changes `height`, and `_apply_height` moves the camera. It keeps the 0.7 ratio from Step 4, so the camera slides along the same 55-degree line and keeps pointing at the rig. Add one more function so the `height` value is applied when the game starts:

```gdscript
func _ready() -> void:
	_apply_height()
```

Press **F6**. The arrow keys now slide the view and the wheel zooms in and out. Pan until a post is near the edge of the window, then keep going. The view stops when the rig reaches the edge of the map.

### Step 8: From a pixel to a map point

Now the question from the start of the chapter. Add this function to the bottom of `camera_rig.gd`:

```gdscript
## Which map point is under this screen position?
func screen_to_map(screen_pos: Vector2) -> Vector2:
	var from := camera.project_ray_origin(screen_pos)
	var dir := camera.project_ray_normal(screen_pos)
	var hit = GROUND.intersects_ray(from, dir)
	if hit == null:
		return Map.to_map(position)  # Looking at the sky: use the rig's point.
	return Map.to_map(hit)
```

Keep the name `screen_to_map` and the return type `-> Vector2`. Step 9 calls the function by that name and uses its return type to infer the type of `map_point`.

Read it line by line:

1. `project_ray_origin` gives the world point where the ray starts, at the camera.
2. `project_ray_normal` gives the direction of the ray through that pixel.
3. `GROUND.intersects_ray(from, dir)` follows the ray and returns the `Vector3` where it meets the plane.
4. `Map.to_map(hit)` drops the height and returns the map point.

`intersects_ray` returns `null` when the ray never meets the plane, for example if it points at the sky. That's why `hit` is declared with a plain `var` and no type: it can hold either a `Vector3` or `null`. Our camera always looks down, so this can't happen today. The fallback just keeps the function safe if you change the camera later.

### Step 9: Show the click

The click marker is a yellow disc that moves around the field. Its `MeshInstance3D` node gives it a position, the `CylinderMesh` gives it a shape, and the material gives it a color.
{: #passage-marker .passage}

1. In the **Scene** dock, select `Main` and add a `MeshInstance3D` child. Name it `Marker` and leave it directly under `Main`, alongside `CameraRig`. The script on `Main` uses `$Marker` to look up that child by name.
2. Select `Marker`. In the **Inspector**, open the dropdown on the right of the **Mesh** field and choose **New CylinderMesh**. Click the new resource in the **Mesh** field to expand its settings.
3. In the expanded mesh settings, set **Top Radius** and **Bottom Radius** to `0.5` and **Height** to `0.1`. That makes the cylinder a thin disc.
4. Still inside the expanded cylinder settings, open the dropdown beside **Material** and choose **New StandardMaterial3D**. Click the new material to expand it, open **Albedo**, and click the swatch beside **Color**. Pick a bright yellow, such as `#FFD933`.
5. In that same material, open **Shading** and set **Shading Mode** to **Unshaded** so the yellow stays even in shadow. Collapse the mesh settings to return to the `Marker` node’s properties. Open **Geometry** and set **Cast Shadow** to **Off**. The disc marks a click, so it can sit over the field without darkening the grass around it.

Set **Transform > Position** on the `Marker` node to `(32, 0, 20)` and save the scene. You should see the yellow disc in the middle of the field before you wire up the click.

Attach a script to `Main` and call it `main.gd`:

```gdscript
extends Node3D
## Chapter 3: show where on the map the player clicked.

@onready var camera_rig: CameraRig = $CameraRig
@onready var marker: MeshInstance3D = $Marker


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_LEFT:
			var map_point := camera_rig.screen_to_map(event.position)
			marker.position = Map.to_world(map_point)
			print("You clicked map point ", map_point)
```

The variable is typed `CameraRig`, the name you gave the script with `class_name`. That lets Godot autocomplete `screen_to_map` and check that you call it correctly.

Open **Project > Project Settings > General > Application > Run** and set **Main Scene** to `main.tscn`, so **F5** runs it too. Then run the game.

Click on the grass. The yellow disc jumps to the spot under your cursor, and the Output panel prints the map point:

```text
You clicked map point (32.13, 19.87)
```

Click near a corner post and you'll get a point close to `(2, 2)` or `(62, 38)`. Pan and zoom, then click again. The disc still lands under the cursor, because the ray always starts from wherever the camera is now.

## Peek at Starfall

Open [`games/robos-rts/scripts/RTSWorld3D.gd`](https://github.com/nddipiazza/robos/blob/main/games/robos-rts/scripts/RTSWorld3D.gd) in the Starfall project and search for `func screen_to_world`. It starts the same way yours does:

```gdscript
func screen_to_world(spos: Vector2) -> Vector2:
	var orig := camera_3d.project_ray_origin(spos)
	var dir := camera_3d.project_ray_normal(spos)
```

After that it takes a longer road. Starfall's maps have hills, ramps and water, so a flat plane at height 0 isn't the ground. The function walks along the ray in small steps until it dips below the terrain, then narrows in on the exact crossing point. It still returns a `Vector2`, a map point, just like yours.

Starfall's camera also has no rig. Search the same file for `func set_focus`: it works out the camera position from a focus point on the ground and a fixed pitch (`CAM_PITCH_DEG`, 56 degrees), which is the sum your rig does for you. Both approaches end in the same place, a camera looking down at one point of the map.

## When it goes wrong

**The screen is grey or black when you run.** The camera isn't the active one, or it's pointing away from the ground. Check that `Camera3D` has **Current** ticked and that its rotation is `-55` on x, not `+55`.

**The disc appears somewhere other than under the cursor.** Usually the ground isn't where the code thinks it is. The ground mesh must be at height 0 (position `(32, 0, 20)`), because `GROUND` is the plane at height 0. If you lifted the ground, the ray meets the imaginary plane below it.

**"Identifier 'Map' not declared in the current scope".** Godot doesn't know the `class_name` yet. Check the first line of `map.gd` reads exactly `class_name Map` and save the file. If it still complains, use **Project > Reload Current Project**.

**The arrow keys do nothing.** The action names in the Input Map must match the strings in `get_vector` exactly, including the underscore. Check each action actually has a key under it.

## Quick lab — Drag the battlefield with the middle mouse button

First, watch what Godot sends when you press and hold the mouse wheel. Pressing or releasing it gives you an `InputEventMouseButton`. Moving the mouse gives you an `InputEventMouseMotion`. A drag is a series of motion events that arrive while the middle button is held. Each one tells you which buttons are held and how far the cursor moved.
{: #passage-delta .passage}

### See the mouse delta in Output

In Godot’s **Script** workspace, open `camera_rig.gd` and find `_unhandled_input()`. Put these three lines inside that function, above the existing wheel code. Keep the wheel code below them.

```gdscript
	if event is InputEventMouseMotion:
		if (event.button_mask & MOUSE_BUTTON_MASK_MIDDLE) != 0:
			print("Cursor ", event.position, " moved ", event.relative)
```

`button_mask` contains a flag for each button held during the motion. The `&` keeps just the middle-button flag. If the result is nonzero, the middle button was held. Run the scene and move the mouse with no buttons held, then press and hold the wheel and move right. Look in Godot’s **Output** panel. Only the drag should print cursor positions and deltas. Pressing the wheel without moving gives you no distance to pan.

The **mouse delta** is the change in cursor position that Godot reports in `event.relative`. For example, if the cursor goes from `(120, 90)` to `(128, 94)`, the delta is `(8, 4)`, eight pixels right and four down. If all you have is the current position and the delta, subtract the delta to get back to the previous position. Try moving left and up and predict the signs before you check **Output**. [Godot’s mouse motion reference](https://docs.godotengine.org/en/4.8/classes/class_inputeventmousemotion.html)

### Connect the motion to the map

The camera rig moves in map units. To turn your mouse movement into a shift on the ground, use `screen_to_map()` from [Step 8](#step-8-from-a-pixel-to-a-map-point) on the cursor positions before and after the movement. Measure both with the camera still in the same place. The two map points show how far the cursor moved across the ground at the current zoom. When you drag right, think about where the camera must move for the grass to follow the mouse.

## Try it yourself

### Lab — Make the battlefield follow the cursor

Start with the Output probe above. Your goal is to grab a point on the ground with the middle button and keep it under the cursor as you drag.
{: #passage-lab .passage}

1. **Get both cursor positions.** In the motion branch, work out where the cursor was before the movement. Print it alongside the current position and check that the difference matches the delta you saw in the probe.
2. **Find both points on the ground.** Pass each cursor position to `screen_to_map()`. Print the two results and try the same motion at two zoom levels. How does the distance on the ground change?
3. **Move the rig.** Work out which map point to subtract from which, then pass the offset to `_pan()` from [Step 7](#step-7-pan-and-zoom). Remove your temporary prints once the drag feels right.

Use this pseudocode to check where each step belongs in your input handler.
{: #passage-pseudocode .passage}

```text
When the mouse moves while the middle button is held:
    Find the cursor positions before and after the motion.
    Convert both positions to points on the map.
    Work out how far to move the rig so the grabbed point
    ends up under the new cursor position.
    Pan the rig by that amount.

When the wheel scrolls, zoom as before.
```

**Check your work.** Left-click near the middle to place the yellow disc, then hold the middle button and drag the disc diagonally. The disc should stay under the cursor until the rig hits the map edge. If it slides away, check the order of your subtraction. Release the button and move the mouse. The view should stay put. Zoom in and repeat. Confirm the arrow keys still pan and that another left-click moves the disc.

### Extend the lab

- **Edge panning.** In `_process()`, read the mouse with `get_viewport().get_mouse_position()` and the window size with `get_viewport().get_visible_rect().size`. Try adding a pan direction when the cursor is within 10 pixels of a window edge. Check what happens to your grab when the pointer reaches that zone, then decide when edge panning should pause.
- **Ignore clicks off the map.** Make a click outside the field leave the marker where it is and print a message. Use `Rect2(Vector2.ZERO, Map.SIZE).has_point(map_point)` to check the point.

## Recap and what's next

You have a battlefield, a camera you can steer, and a way to turn any click into a map point. You also have the rule that will hold for the rest of the book: positions in the game are flat `Vector2` map points, and they only become 3D when it's time to draw them. In Chapter 4 you'll put units on this field, select them with a click or a dragged box, and send them where you right-click.

</article>

<footer class="wrap origin-chapter-foot">
  <p><button class="btn" type="button" data-proof-open>Prove human origins</button></p>
  <p><a class="origin-link" href="{{ '/books/starfall-command/0.1.0/' | relative_url }}">Read the whole book free</a> or go back to <a class="origin-link" href="{{ '/human-origin-ai-assisted-content/' | relative_url }}">why the prompts are here</a>.</p>
</footer>
