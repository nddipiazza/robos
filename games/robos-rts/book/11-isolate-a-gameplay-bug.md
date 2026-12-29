# Chapter 11 — Isolate a gameplay bug

Some bugs are easy to see and hard to catch. A player tells you, "I tried to put a Provision Silo next to my crystal line and the game said *Cannot build there*. Nothing was in the way." You start a match, build a Pioneer, move the cursor around the crystals, and sometimes you get the message and sometimes you don't. Each try takes a minute, and you're never sure you clicked the same spot twice.

In Chapter 10 you followed a right-click through Starfall with the debugger. That works well when you want to see a route once. This chapter gives you a faster tool for the bug that keeps coming back: a tiny map that holds only the things the bug needs, and a headless test that checks the rule in a few seconds, as often as you like.

## What you'll learn

- How to write a *fixture scenario*: the smallest Starfall map that shows one rule.
- How to drive `SimEngine` from a headless test, with no mouse and no window, and how to run the clock yourself.
- How to pin a rule down to an exact number, then prove the test can fail.
- How to open the same fixture in the running game so you can use breakpoints on it.
- How to use the same recipe for a worker that stops mining and a unit that stops short of where you sent it.

## The idea: shrink the world until the bug has nowhere to hide

A normal skirmish is a poor place to study one rule. There are fog, enemies, other workers walking past, and a computer player making its own decisions. Any of them can change the result, so the same click can give a different answer each time.

So you take almost everything away. You make a map with one player, one Pioneer and one crystal field, and nothing else. The bug report talks about a Silo next to crystals, so that is all the map needs.

Then you stop using the mouse. You already did this in Outpost. In Chapter 5 your tests created a `Sim`, gave it commands with `issue_command`, called `step()` in a loop, and checked the result. In Chapter 8, `combat_test.gd` started the sim with a fixed seed and cleared the computer players so nothing else could interfere. A Starfall test works the same way. It loads a small scenario, sends orders straight to `SimEngine.issue_command`, and advances time itself.

There is one difference. In Outpost, the test created its own `Sim` object. In Starfall, `SimEngine` is an autoload (Chapter 9): Godot creates it when the game starts, and there is only one. So a Starfall test asks the scene tree for it, the same way the rest of the game does.

The finished [scenario](labs/chapter-11/silo-near-crystal.jsonld) and [test](labs/chapter-11/test_silo_near_crystal.gd) are ready to run. Use them to check your result after writing the smaller steps below.

```sh
godot --headless --path . --script res://book/labs/chapter-11/test_silo_near_crystal.gd
```

## Step 1: Write the fixture scenario

Starfall maps are scenario files: the `scenarios/*.jsonld` files you met in Chapter 9. A fixture is just a very small scenario. Keep it next to the test that uses it, rather than with the real maps.

In [`games/robos-rts`](..), create the folder `tests/fixtures`, and in it a file called [`silo-near-crystal.jsonld`](labs/chapter-11/silo-near-crystal.jsonld):

```json
{
  "@type": "robos:RTSTestScenario",
  "rdfs:label": "Silo next to a crystal field",
  "seed": 7,
  "paused": true,
  "map": {"width": 64, "height": 48},
  "players": {"1": {"faction": "humans", "crystal": 300, "aether": 0}},
  "resources": [
    {"id": "crystal", "type": "crystal_field", "x": 32, "y": 24, "amount": 1500}
  ],
  "units": [
    {"id": "builder", "type": "pioneer", "owner": 1, "x": 24, "y": 24}
  ]
}
```

Here is what each part does:

- `seed` fixes the random numbers, just as `sim.start(7)` did in Outpost. With the same seed, the same fixture plays out the same way every time.
- `paused` makes the game wait when you open this map in a window, so nothing moves before you're ready. Press **F12** in the game to unpause. A headless test ignores this flag, because it runs the clock itself.
- `map` is 64 by 48 units of flat open ground. There are no cliffs or rocks unless you add them.
- `players` lists only player 1, the Meridian Guard (`humans`), with 300 crystal and no aether. There is no enemy and no computer player.
- `resources` holds a single crystal field at (32, 24).
- `units` holds a single Pioneer, 8 units to the left of the crystal.

The `id` values are names you choose. Starfall still gives each unit and deposit a numeric tag starting at 1001 (Chapter 9), but it also keeps your `id` on the record, so the test can find "the Pioneer called `builder`" without guessing its tag.

Before writing any test, open the fixture in the game to make sure it looks the way you expect. From [`games/robos-rts`](..), run:

```sh
godot -- --scenario=res://tests/fixtures/silo-near-crystal.jsonld
```

Everything after the lone `--` is passed to the game rather than to Godot. Starfall reads `--scenario=`, skips the title screen and loads that map. You should see one Pioneer on empty ground and a single crystal field to its right. Press F12, select the Pioneer, open its basic build page on the command card, choose **Provision Silo**, and move the cursor toward the crystal. Close to it, the placement turns red. That is the bug report, and it now happens on a map you control.

## Step 2: A test that loads the fixture

Now write the test. It looks like the Outpost tests from Chapter 5, with two changes: it waits a frame before it starts, and it gets `SimEngine` from the tree.

Create `tests/test_silo_near_crystal.gd`:

```gdscript
extends SceneTree
## A Provision Silo needs some clear ground around a crystal field.
## This test pins down how much, and checks that a legal Silo gets built.

const FIXTURE := "res://tests/fixtures/silo-near-crystal.jsonld"

var sim: Node
var failures: Array[String] = []


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	await process_frame
	sim = root.get_node("SimEngine")
	sim.rts_mode = "backend"
	var loaded: Dictionary = sim.load_scenario_file(FIXTURE)
	_check(loaded.ok, "the fixture loads")
	print("Loaded: ", loaded)

	print("PASS" if failures.is_empty() else "FAIL: %s" % ", ".join(failures))
	quit(0 if failures.is_empty() else 1)


func _check(ok: bool, what: String) -> void:
	if not ok:
		failures.append(what)
```

A few lines need explaining:

- `call_deferred("_run")` and `await process_frame` give Starfall's autoloads one frame to finish setting themselves up before the test uses them.
- `sim.rts_mode = "backend"` tells `SimEngine` not to advance on its own every frame. From now on, time moves only when the test says so. (Starfall already does this whenever it runs without a window, but saying it makes the test easier to read.)
- `load_scenario_file` returns a dictionary, like `issue_command` does. `ok` is `true` if the map loaded. If not, `error` says why.
- `_check` collects the name of each check that fails, so a failing run tells you exactly which ones broke. It replaces the single `ok` flag you used in Outpost.

Run it from [`games/robos-rts`](..):

```sh
godot --headless --script res://tests/test_silo_near_crystal.gd
```

You should see `Loaded: { "ok": true, "scenario": "Silo next to a crystal field", "unit_count": 1 }` and then `PASS`. Starfall's other autoloads also print a line or two as they start; you can ignore those for now.

## Step 3: Find the units, then ask the question

The test needs the Pioneer and the crystal. Add two small helpers at the bottom of the file:

```gdscript
func _unit(id: String) -> Dictionary:
	for u in sim.units.values():
		if u.get("id", "") == id:
			return u
	return {}


func _deposit(id: String) -> Dictionary:
	for d in sim.resources.values():
		if d.get("id", "") == id:
			return d
	return {}
```

Now ask the question from the bug report. Is a Silo refused when it's close to the crystal, and accepted when it's a bit further away? Replace the `print("Loaded: ...")` line in `_run` with:

```gdscript
	var pioneer := _unit("builder")
	var crystal := _deposit("crystal")
	var player: Dictionary = sim.players[1]

	var near: Vector2 = crystal.pos - Vector2(3.0, 0)
	var result: Dictionary = sim.issue_command([pioneer.tag], "build_silo", near)
	print("3.0 away: ", result)

	var far: Vector2 = crystal.pos - Vector2(5.0, 0)
	result = sim.issue_command([pioneer.tag], "build_silo", far)
	print("5.0 away: ", result, "  crystal left: ", player.crystal)
```

`build_silo` is the same command the command card sends when you choose Provision Silo, and the position is where you'd click. Run the test again. You should see:

```
3.0 away: { "ok": false, "accepted": 0, "tick": 0 }
5.0 away: { "ok": true, "accepted": 1, "tick": 0 }  crystal left: 200
```

That already tells you two things. First, the game refuses the close Silo on purpose: the simulation itself says no, so this isn't a mouse or camera problem. Second, the refusal is silent. There is no `error` string and no message, just `accepted: 0`. Some of `_issue_command_inner`'s checks return an error (you saw those in Chapter 10), but a build that fails placement is simply skipped. So the text the player saw, "Cannot build there.", didn't come from `SimEngine` at all. Keep that in mind.

## Step 4: Read the rule, then pin it down

Now that you know the simulation refuses, read the rule. In [`SimEngine.gd`](../scripts/engine/SimEngine.gd), the `build_` part of `_issue_command_inner` asks `_can_build` whether this worker may build this structure at all, and then asks `can_place_structure` whether the ground is free. Open `can_place_structure` and read it from the top. It checks, in order:

1. The map edges.
2. Rocks and cliffs.
3. Other structures, which must be at least one unit further away than the two radii.
4. Resource deposits, at the end of the function:

```gdscript
	for res in resources.values():
		if not deposit_present(res):
			continue
		if pos.distance_to(res.pos) < radius + float(res.radius) + 0.5:
			if not extractor or res.resource_type != "aether_vent":
				return false
```

So the centre of a building must be at least its own radius, plus the deposit's radius, plus half a unit away from the deposit. A Silo's `radius` in [`config/units.json`](../config/units.json) is 1.8, and a crystal field's is 1.05. That gives 1.8 + 1.05 + 0.5 = 3.35.

A good test doesn't check "close" and "far". It checks just inside and just outside the line, so that any change to the rule shows up. Replace the two tries from Step 3 with:

```gdscript
	var too_close: Vector2 = crystal.pos - Vector2(3.3, 0)
	var result: Dictionary = sim.issue_command([pioneer.tag], "build_silo", too_close)
	_check(not result.ok, "a Silo 3.3 from the crystal is refused")
	_check(pioneer.orders.is_empty(), "the refused Silo leaves no order behind")
	_check(player.crystal == 300, "the refused Silo costs nothing")

	var just_clear: Vector2 = crystal.pos - Vector2(3.4, 0)
	result = sim.issue_command([pioneer.tag], "build_silo", just_clear)
	_check(result.ok, "a Silo 3.4 from the crystal is accepted")
	_check(player.crystal == 200, "the accepted Silo is paid for at once")
```

Notice the two checks after the refusal. A refused order shouldn't leave anything behind: no order on the Pioneer and no crystal taken. Those are easy to forget, and they're exactly the kind of thing that breaks quietly when someone changes the code later. The last check records something you might not expect: Starfall takes the 100 crystal when the order is accepted, not when the Pioneer starts building.

Run it. You should see `PASS`.

The downloadable test goes one step further. It cancels the accepted order before stepping the simulation, checks that the bank returns to 300 crystal and that no foundation exists, then orders the same Silo again for one 100-crystal payment. That distinguishes a fully refunded pending build from cancellation after work starts. See the [construction walkthrough](09-inside-provision-silo-construction.md) for the later refund rule.

## Step 5: Follow it through to the end

An accepted order isn't the whole story. The Pioneer still has to walk over and build the Silo, and the Silo has to give you supply. Add this after the last check:

```gdscript
	for second in 40:
		sim.step_ticks(64)
	var silo := _first_of_type("silo")
	_check(not silo.is_empty() and silo.build_progress >= 1.0, "the Silo finishes within 40 seconds")
	_check(player.supply_cap == 8, "the finished Silo adds 8 supply")
```

And one more helper:

```gdscript
func _first_of_type(unit_type: String) -> Dictionary:
	for u in sim.units.values():
		if u.unit_type == unit_type:
			return u
	return {}
```

`step_ticks(64)` runs 64 ticks. Starfall runs at 64 ticks per second (Chapter 9), so each call is one second of game time, and the loop gives the Pioneer 40 seconds to walk over and build. This is Outpost's `while ... sim.step()` loop, with a bigger step. The test doesn't wait 40 real seconds: with no window and nothing to draw, it finishes in a moment.

Run it. You should see `PASS`. Your test now says, in plain words, what the rule is and what a legal Silo does.

## Step 6: Break it on purpose

As in Chapter 5, a test you have never seen fail hasn't proved anything. Change `Vector2(3.4, 0)` to `Vector2(3.3, 0)` and run it again:

```
FAIL: a Silo 3.4 from the crystal is accepted, the accepted Silo is paid for at once, the Silo finishes within 40 seconds, the finished Silo adds 8 supply
```

The process also exits with code 1, so a script that runs many tests can tell this one failed. Notice how the names lead you to the cause: the first failure is the real one, and the other three follow from it. Change the number back.

## Step 7: Find where the message comes from

The test proves the simulation behaves sensibly: there is a clear rule, and it is applied the same way every time. So why did the player get a vague message, and why did it seem random?

Remember that the refusal in `SimEngine` is silent. The red placement and its message come from the input layer, which checks the spot *before* sending the order. In [`RTSMain.gd`](../scripts/RTSMain.gd), `placement_for` runs every time the cursor moves while you are placing a building. It has its own checks, including this one for deposits:

```gdscript
	for res in SimEngine.resources.values():
		if not SimEngine.deposit_present(res):
			continue
		if pos.distance_to(res["pos"]) < r + float(res["radius"]):
			return {"ok": false, "pos": pos, "reason": "Too close to a resource."}
	return _check_planned_placement(structure_id, pos, r)
```

There is no `+ 0.5`. So this check refuses a Silo closer than 2.85, with the clear message "Too close to a resource." Between 2.85 and 3.35, it lets the spot through to `_check_planned_placement`, which calls `SimEngine.can_place_structure`. That says no, and the only message left is the generic "Cannot build there."

So there are two copies of the same rule, with different numbers. Close to the crystal you get a helpful message. In a thin ring just outside, you get a vague one. That ring is only half a unit wide, which is why the bug seemed to come and go as the player moved the cursor.

You can watch this happen with the debugger. To run the game from the editor with your fixture instead of the title screen:

1. Open **Project > Project Settings**, switch on **Advanced Settings**, and go to **Editor > Run**.
2. Set **Main Run Args** to `-- --scenario=res://tests/fixtures/silo-near-crystal.jsonld`.
3. In [`SimEngine.gd`](../scripts/engine/SimEngine.gd), put a breakpoint on the `return false` inside the deposit loop of `can_place_structure`.
4. Press F5, press F12 in the game, and start placing a Silo near the crystal.

When the cursor is in the thin ring, the game stops at your breakpoint. Look at the stack frames on the Debugger's **Stack Trace** tab, as you did in Chapter 10. You'll see `_check_planned_placement` and `placement_for` above it: the input layer asking the simulation's question after asking its own. Main Run Args is saved in [`project.godot`](../project.godot), so clear it when you're done.

Now you know the bug: not a wrong rule, but two copies of one rule that disagree. Fixing it is the first exercise at the end of this chapter, and the test you just wrote will make sure the simulation's rule doesn't move while you do it.

## The same recipe for other bugs

Every isolated bug follows the same four steps: make the smallest map that shows it, drive it from a test, print what you need to see, and turn what you learn into checks. Here are two more common reports, each needing only a small change to the fixture.

**"My worker stopped mining."** Give the Pioneer a harvest order on the crystal field in the fixture you already have:

```gdscript
	var result: Dictionary = sim.issue_command([pioneer.tag], "harvest", crystal.pos, crystal.tag)
	sim.step_ticks(64 * 10)
	print("pos ", pioneer.pos, " cargo ", pioneer.cargo_amount, " orders ", pioneer.orders)
```

The fourth argument to `issue_command` is the target's tag, which tells the Pioneer which deposit to mine. After ten seconds the Pioneer is standing beside the crystal holding 5 crystal, with its harvest order still in place, and the player's crystal hasn't changed. The fixture has no Colony Hub, so there is nowhere to deliver. `_process_worker_harvest_order` in [`SimEngine.gd`](../scripts/engine/SimEngine.gd) looks for a drop-off before anything else, and without one it simply waits. Add `sim.spawn_unit("colony_hub", 1, Vector2(16, 24))` and step again: the Pioneer walks to the Hub and starts delivering. In a real match, this is what you see when a Hub is destroyed or a worker is sent to a distant expansion with no Hub nearby. Printing `orders` and `cargo_amount` tells you which half of the trip it's stuck on.

**"My unit stops short of where I sent it."** Put a rock in the way. Copy the fixture as `walk-into-rock.jsonld` and add an obstacle to the `map` section:

```json
  "map": {"width": 64, "height": 48,
    "obstacles": [{"x": 40, "y": 16, "w": 8, "h": 16}]},
```

Then, before sending a move order to the middle of the rock, listen to the signal you met in Chapter 10:

```gdscript
	sim.order_path_resolved.connect(func(_u, _order, requested, endpoint, status):
		print("asked for ", requested, ", path ends at ", endpoint, " (", status, ")"))
	sim.issue_command([pioneer.tag], "move", Vector2(44, 24))
	sim.step_ticks(1)
```

The test prints `asked for (44, 24), path ends at (39.125, 24) (adjusted)`. The pathfinder couldn't reach the clicked point, so it ended the path at the nearest open ground, and the order finished there. If the status is `waiting` instead, the unit is waiting for a route that something has blocked, such as a new building. The unit's `orders[0]` and `path` tell you which of these cases you're in.

## When it goes wrong

**The test prints `FAIL: the fixture loads`.** Print `loaded.error`. It's usually `Scenario file not found:` followed by the path, which means a typo in the `res://` path or the file is in the wrong folder. If the file is there but the map is empty, check the JSON: a missing comma or bracket makes the whole file unreadable.

**The test never finishes.** It's missing `quit()`, or a `while` loop has no tick limit. Always give loops an upper bound, as Outpost's tests did with `sim.tick < 600`, and make sure every path through `_run` ends with `quit`.

**A unit isn't where you put it.** If you give a `units` entry a `count`, the units are spread out in a small grid around the point, not stacked on it. For exact positions, write one entry per unit, each with its own `x` and `y`. Also check that you found the right unit: `_unit` returns an empty dictionary if the `id` doesn't match, and the first thing you read from it will cause an error.

**The test passes, but the game still shows the bug.** That's information, not failure. A headless test drives `SimEngine` directly, so it never goes through [`RTSMain.gd`](../scripts/RTSMain.gd), the HUD or the 3D view. If the simulation is right and the game is wrong, the bug lives in one of those layers. That is exactly what happened with the Silo message.

## Try it yourself

1. **Make the message agree with the rule.** Change `placement_for` in [`RTSMain.gd`](../scripts/RTSMain.gd) so that its deposit check uses the same distance as `can_place_structure`. Then a Silo anywhere inside 3.35 gets "Too close to a resource." Run your test afterwards to show the simulation's rule hasn't changed, and try it in the fixture with the cursor.

   *Hint:* The simplest fix is to add the same `+ 0.5`. A sturdier one is to have `SimEngine` give a reason when it refuses, so the rule is written in only one place. `town_hall_resource_block_reason` already does this for Colony Hubs; look at how `_check_planned_placement` uses it.

2. **Pin down another rule.** The Muster Hall can only be built once you have a Provision Silo. Write a fixture and a test that check that `build_muster_hall` is refused without a Silo and accepted once a finished Silo is on the map.

   *Hint:* Give the player enough crystal for the Muster Hall. You can add the Silo as a second entry in the fixture's `units` list with `"type": "silo"`, or put it there from the test with `sim.spawn_unit("silo", 1, Vector2(24, 34))`. The requirement is listed under the Muster Hall's `requires` field in [`config/units.json`](../config/units.json), and `_can_build` is where it's checked.

## Recap and what's next

You took a bug that came and went in a full match and pinned it down on a map with one Pioneer and one crystal field. A fixture scenario sets up exactly what a rule needs, and a headless test drives `SimEngine` directly, runs the clock with `step_ticks`, and says in plain words what should happen. Breaking the test on purpose proved it could fail, and opening the fixture in the editor let you use breakpoints on the same tiny map. From here on, whenever this book changes how Starfall plays, you can check it with a test like this one. You'll start in the next chapter, [Add a unit](12-add-a-unit.md), where you add a new soldier to Starfall, train it in the game and prove it works with a small test.
