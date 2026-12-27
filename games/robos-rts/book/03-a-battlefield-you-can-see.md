# Chapter 3 — A battlefield you can see

At the end of Chapter 2 you could make nodes, attach scripts, react to a mouse click and print a `Vector2`. That is enough to start a real game. From here until Chapter 8 you'll build **Outpost**, a small real-time strategy game, one piece per chapter. By the end it will have workers mining crystal, a base and a barracks, soldiers that fight, and an enemy that fights back.

Every RTS starts in the same place: a piece of ground, a camera looking down at it at an angle, and a question that sounds simple. When the player clicks somewhere on the screen, *where on the map* did they click? Units, orders, buildings and fights all depend on the answer, so it's the first thing to build.

## What you'll build

- A new Godot project called Outpost, with a flat green battlefield.
- A camera that looks down at an angle, pans with the arrow keys and zooms with the mouse wheel.
- A small `Map` script that converts between map points and 3D world points.
- A yellow marker that jumps to wherever you click on the ground.

The finished project for this chapter is in `games/robos-rts/book/outpost/chapter-03/`. If you get stuck, open it in Godot and compare it with yours.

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

The camera is 26 units up and 18.2 units back, so the line from the camera down to the rig slopes at about 55 degrees, the same angle the camera is tilted. That's why it looks straight at the rig. The number 18.2 is 26 × 0.7. Keep that ratio in mind, because the zoom code will use it.

Press **F6** to run the scene. You should see the green field from above at an angle, with two posts at the far corners. The nearer posts may fall outside the frame, depending on the shape of the game window. Nothing moves yet.

[![Outpost’s F6 preview shows a green field narrowing toward its far edge, with a gray post in each far corner.](images/outpost-step4-camera-preview.webp)](images/outpost-step4-camera-preview.webp)

*The F6 preview at the end of Step 4.*

### Step 5: Name the arrow keys

Godot lets you give a key a name, called an **input action**, and then ask "is the `camera_left` action pressed?" instead of "is the Left arrow pressed?". That way your code doesn't care which key the player picked, and you can change the keys later in one place.

Open **Project > Project Settings > Input Map**. In the **Add New Action** box, type `camera_left` and click **Add**. Do the same for `camera_right`, `camera_up` and `camera_down`. Type each name exactly as shown, including the underscore, so `Input.get_vector()` can find it in Step 7.

Each action needs a key. Click the **+** next to `camera_left`, press the **Left** arrow and click **OK**. Give the other three the Right, Up and Down arrows.

[![Godot’s Input Map tab showing four camera actions, their arrow key bindings, and the plus button at the far right of each action.](images/outpost-input-map.webp)](images/outpost-input-map.webp)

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

The `@export` lines are the knobs from Chapter 2. They show up in the Inspector when the rig is selected, so you can tune the feel without touching the code. `GROUND` is a `Plane`: an endless flat surface, here the one facing up at height 0. You'll use it for the click in a moment.

In the last line, `@onready` waits until the rig and its children are in the running scene to assign `camera`, just before the rig’s `_ready()` function runs. `$Camera3D` is short for `get_node("Camera3D")` and looks up the child you named `Camera3D` in Step 4. The `: Camera3D` before the equals sign declares the type of node the variable holds. [Godot’s guide to `@onready`](https://docs.godotengine.org/en/4.8/tutorials/scripting/gdscript/gdscript_basics.html#onready-annotation)

Add `_process()` below the settings in `camera_rig.gd`. It’s a built-in callback inherited from `Node` through `Node3D`. When you define it, Godot calls it once per frame while the scene runs and passes in `delta`, the seconds since the previous call. We use it here to check the arrow keys each frame so the camera keeps sliding while you hold a key. [Godot’s guide to frame updates](https://docs.godotengine.org/en/4.8/tutorials/scripting/idle_and_physics_processing.html)

```gdscript
func _process(delta: float) -> void:
	var dir := Input.get_vector("camera_left", "camera_right", "camera_up", "camera_down")
	position += Vector3(dir.x, 0.0, dir.y) * pan_speed * delta
	position.x = clampf(position.x, 0.0, Map.SIZE.x)
	position.z = clampf(position.z, 0.0, Map.SIZE.y)
```

`Input.get_vector()` reads the four input actions from Step 5 and returns a `Vector2`. Holding Right gives `(1, 0)`, and holding Up gives `(0, -1)`. A diagonal still has length 1, so it moves at the same speed. The code puts that direction on the ground by mapping its `y` component to world `z`. Then `pan_speed * delta` converts the speed in units per second into the distance to move this frame. A slower frame covers a little more distance, keeping the speed steady. The two `clampf()` calls keep the rig within the field.

To zoom, slide the camera closer to or farther from the rig along the tilted line you set up in Step 4. Zooming listens for the mouse wheel.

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

Open `games/robos-rts/scripts/RTSWorld3D.gd` in the Starfall project and search for `func screen_to_world`. It starts the same way yours does:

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

## Try it yourself

1. **Edge panning.** Many RTS games pan when the mouse touches the edge of the window. In `_process`, read the mouse with `get_viewport().get_mouse_position()` and the window size with `get_viewport().get_visible_rect().size`. If the mouse is within 10 pixels of the left edge, add `-1` to `dir.x`, and so on for the other edges.
2. **Ignore clicks off the map.** Make the click print a message and leave the marker where it is when the map point is outside the field. *Hint:* `Rect2(Vector2.ZERO, Map.SIZE).has_point(map_point)` is true only for points on the map.

### Quick lab — Drag the battlefield with the middle mouse button

Hold down the mouse wheel and drag. The ground should follow your cursor, as if you grabbed the grass. You already have the tool you need in Step 8. Use `screen_to_map()` to find the patch of ground under the cursor before it moves, then shift the camera so that patch ends up under the cursor again.

**Share the map limits.** Stop the scene and open `camera_rig.gd`. Replace `_process()` with the version below and add `_pan()` just under it. The arrow keys still compute a distance every frame. The new helper applies that distance and keeps the rig inside the field. Mouse drag will use the same helper.

```gdscript
func _process(delta: float) -> void:
	var dir := Input.get_vector("camera_left", "camera_right", "camera_up", "camera_down")
	_pan(dir * pan_speed * delta)


func _pan(offset: Vector2) -> void:
	position += Vector3(offset.x, 0.0, offset.y)
	position.x = clampf(position.x, 0.0, Map.SIZE.x)
	position.z = clampf(position.z, 0.0, Map.SIZE.y)
```

**Handle the drag.** In the same file, replace the existing `_unhandled_input()` with this version. The first branch looks at mouse motion. The second keeps the wheel zoom from Step 7.

```gdscript
func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion and (event.button_mask & MOUSE_BUTTON_MASK_MIDDLE) != 0:
		var before := screen_to_map(event.position - event.relative)
		var after := screen_to_map(event.position)
		_pan(before - after)
	elif event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_WHEEL_UP:
			height -= zoom_step
			_apply_height()
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			height += zoom_step
			_apply_height()
```

`button_mask` records which buttons are held. The `&` checks the middle-button flag, so releasing the wheel stops the drag on the next motion event. `event.relative` is how far the mouse just moved. Subtract it from the current position to get the previous position. Both rays use the camera's current view, so `before - after` gives the shift that brings the grabbed patch of ground back under the cursor. Computing it in map units makes the drag work at different zoom levels. [Godot’s mouse motion reference](https://docs.godotengine.org/en/4.8/classes/class_inputeventmousemotion.html)

**Check your work.** Run the scene and left-click near the middle to place the yellow disc. Put the cursor over the disc, press and hold the middle button, then drag diagonally. The disc should stay under the cursor until the rig reaches the edge of the map. Release the button and move the mouse to check that the view stays put. Zoom in and repeat, then check that the arrow keys still pan and a left-click still moves the disc.

## Recap and what's next

You have a battlefield, a camera you can steer, and a way to turn any click into a map point. You also have the rule that will hold for the rest of the book: positions in the game are flat `Vector2` map points, and they only become 3D when it's time to draw them. In Chapter 4 you'll put units on this field, select them with a click or a dragged box, and send them where you right-click.
