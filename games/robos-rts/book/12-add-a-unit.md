# Chapter 12 — Add a unit

In [Chapter 11](11-isolate-a-gameplay-bug.md) you built a tiny map and a headless test to pin down one rule. That habit pays off most when you start changing the game. In this chapter you add a new soldier to the Meridian Guard: the **Marksman**, a rifleman with a long gun who shoots slowly but from further away than anything else in the Muster Hall. You'll train one in the game and prove it works with a test.

In Chapter 7 you set up Outpost's units the same way: each kind was an entry in `Defs.KINDS`, and a building's `trains` list said what it could make. Starfall works the same way, but the pieces are spread over a few more places, and some of them fail without saying anything when you forget them. This chapter walks through each one in the order you'll need it.

## What you'll learn

- Which pieces make up a Starfall unit, and which ones it can do without.
- How to write a unit record in [`config/units.json`](../config/units.json) by copying a close relative.
- How a building learns to train a unit, and how its button gets onto the command card.
- How to prove the new unit is trained, costs what it should, and outranges what it should, with a fixture and a headless test.
- How to give it a body so it stops looking like a grey box.

## The idea: a unit is a few entries that point at each other

Think back to Outpost's soldier. It was one entry in `Defs.KINDS` with its speed, its cost, its build time and its hotkey. The barracks entry listed `"soldier"` in its `trains`. That was all the game needed.

A Starfall unit has the same parts, but they live in different places:

1. **The unit entry.** Stats, cost, weapon and command card for the soldier itself, in the `@graph` array in [`config/units.json`](../config/units.json). You saw the start of the Rifleman's entry in Chapter 9.
2. **A train ability.** In Outpost the hotkey belonged to the unit's kind. In Starfall every button on the command card is an *ability* with its own entry, and training a unit is just one more ability. So the Marksman needs a `train_marksman` entry that names the hotkey and the unit.
3. **The building.** The Muster Hall must list the Marksman in `trains` (the rule: "this building may make this unit") and list `train_marksman` in `abilities` (the button: "show this on my card").
4. **A model.** The 3D body you see in the world. If there isn't one, Starfall draws a plain grey box, so the unit is ugly but still playable.

There are other things a finished unit has that the Marksman can live without for now. It has no voice lines, so it stays silent when you select it. It has no attack animation, so it fires without recoil; you'll fix that in Chapter 14. And the computer player doesn't know it exists, which is Chapter 16's business. None of these stop the unit from being trained, moving or fighting.

Here is the Marksman you're going to build, side by side with the Rifleman it comes from:

| | Rifleman | Marksman |
|---|---|---|
| Cost | 50 crystal | 75 crystal, 25 aether |
| Build time | 25 s | 30 s |
| Hit points | 45 | 40 |
| Speed | 7.2 | 6.4 |
| Damage per shot | 6 | 14 |
| Time between shots | 0.61 s | 1.5 s |
| Range | 12.5 | 16 |

Work out the damage per second and they come out close: about 9.8 for the Rifleman and 9.3 for the Marksman. The Marksman doesn't hit harder over time. What you pay extra for is reach: it can stand outside a Rifleman's range and shoot it, and it's frailer and slower if anything gets close.

## Step 1: Start a branch

You're about to change the game's data, so do it on a branch, as you did in Chapter 1 with the faster Pioneers. From the repository root:

```sh
git switch -c add-marksman
```

If you change your mind later, `git switch main` takes you back to the untouched game.

If you are checking a completed exercise, run the [training and combat test](labs/chapter-12/test_marksman.gd) on the [ready-to-train scenario](labs/chapter-12/muster-hall-ready.jsonld). The [finished Marksman patch](labs/chapter-12/marksman.patch) contains the result of Steps 2–4 and 9. Apply it from the repository root on a practice branch if you want to start at Chapter 13.

```sh
git apply --check games/robos-rts/book/labs/chapter-12/marksman.patch
git apply games/robos-rts/book/labs/chapter-12/marksman.patch
```

## Step 2: Write the unit entry

Open [`config/units.json`](../config/units.json) and search for `"id": "rifleman"`. The Rifleman is a useful starting point for another infantry unit.

Add the following Marksman record immediately after the Rifleman in the `@graph` array. Use commas between records.

```json
{
  "@id": "urn:robos:starfall:units:marksman",
  "@type": "robos:RTSUnitDefinition",
  "id": "marksman",
  "name": "Marksman",
  "blurb": "Long-range infantry. Slow to fire, hard to reach.",
  "faction": "humans",
  "is_structure": false,
  "is_worker": false,
  "attributes": [
    "Light",
    "Biological"
  ],
  "crystal_cost": 75,
  "aether_cost": 25,
  "supply_cost": 1,
  "build_time": 30.0,
  "max_hp": 40.0,
  "max_shields": 0.0,
  "armor": 0.0,
  "radius": 0.85,
  "speed": 6.4,
  "sight_range": 22.0,
  "push_priority": 2,
  "weapon": {
    "name": "LR-2 Longrifle",
    "targets_air": true,
    "sfx": "rifle_fire",
    "attack_type": "ranged",
    "damage": 14.0,
    "bonus": {},
    "attacks": 1,
    "range": 16.0,
    "period": 1.5,
    "damage_point": 0.05,
    "backswing": 0.3,
    "splash_radius": 0.0
  },
  "abilities": [
    "move",
    "stop",
    "hold_position",
    "attack"
  ]
}
```

The Marksman uses the same schema class as the Rifleman. Several fields determine how it plays.

- `"id": "marksman"` is the name other entries use. Keep the record’s `@id` unique in the graph.
- `"attributes"` are the tags other weapons check for bonus damage. Like the Rifleman, the Marksman is `Light` and `Biological`.
- `"sight_range"` stays at 22, comfortably more than the range of 16, so the Marksman can see what it shoots at.
- `"period"` is the whole time from one shot to the next, the windup plus the cooldown from Chapter 8. `"damage_point"` is the windup part: the shot lands 0.05 seconds after the Marksman starts firing.
- `"sfx": "rifle_fire"` borrows the Rifleman's gunshot. You'll see in Chapter 14 how sounds are looked up by this name.
- `"abilities"` is the Marksman's own command card. The Rifleman also has `"surge"` in its list. Leave that out for now; the next chapter is about abilities like Surge.

The Rifleman's entry also has a `"dialogues"` block with its voice lines. The Marksman simply doesn't have one, and Starfall is fine with that.

## Step 3: Add the train ability

Open [`config/abilities.json`](../config/abilities.json) and search for `"id": "train_rifleman"`. The command card uses this record to label the button and bind its hotkey.

```json
{
  "@id": "urn:robos:starfall:abilities:train_rifleman",
  "@type": "robos:RTSAbilityDefinition",
  "id": "train_rifleman",
  "name": "Train Rifleman",
  "hotkey": "A",
  "target": "none",
  "unit": "rifleman"
}
```

`"target": "none"` means the button acts at once, without asking you to click on the map. `"unit"` says which unit this button trains, and the command card also uses it to pick the button's picture.

Add one for the Marksman right after it:

```json
{
  "@id": "urn:robos:starfall:abilities:train_marksman",
  "@type": "robos:RTSAbilityDefinition",
  "id": "train_marksman",
  "name": "Train Marksman",
  "hotkey": "R",
  "target": "none",
  "unit": "marksman"
}
```

Why **R**? The hotkey has to be free *on this building*. The Muster Hall already uses A (Rifleman), D (Breacher), E (Triage Specialist), F (Torchguard), Y (rally), C and X (the two add-on modules), T (a research upgrade) and L (lift off). R isn't taken. As in Outpost, the same letter can mean different things on different buildings, so it doesn't matter that R does something else on a Provision Silo.

How does pressing R turn into a Marksman? The button sends the command `"train_marksman"` to `SimEngine`. In [`SimEngine.gd`](../scripts/engine/SimEngine.gd), `_issue_command_inner` handles every command that starts with `train_` in the same place:

```gdscript
# scripts/engine/SimEngine.gd
elif ctype.begins_with("train_"):
	var train_type = ctype.replace("train_", "")
	# ...
	if not producer.is_empty() and _enqueue_unit_production(producer, train_type, larva_tag):
		accepted += 1
```

It strips the `train_` prefix and passes what's left, `"marksman"`, to `_enqueue_unit_production`. You met that function in Chapter 7's look at Starfall: it checks the order, charges the cost and puts a job on the building's queue. That is why the ability's name matters. It must be `train_` followed by the unit's `id`, exactly.

## Step 4: Teach the Muster Hall

In [`config/units.json`](../config/units.json), find `"id": "muster_hall"`. These two lists control what the building can train and what the command card offers.

```json
		"trains": ["rifleman", "breacher", "triage_specialist", "torchguard"],
		"abilities": ["train_rifleman", "train_breacher", "rally", "train_triage_specialist", "train_torchguard", "attach_fabrication_module", "attach_research_module", "research_surge_efficiency", "lift"]
```

Change them to:

```json
		"trains": ["rifleman", "breacher", "triage_specialist", "torchguard", "marksman"],
		"abilities": ["train_rifleman", "train_breacher", "rally", "train_triage_specialist", "train_torchguard", "train_marksman", "attach_fabrication_module", "attach_research_module", "research_surge_efficiency", "lift"]
```

You need both, because they answer different questions.

`trains` is the rule. Near the top of `_enqueue_unit_production` are these checks:

```gdscript
	var u_def = unit_definition_for(unit_type, structure.owner)
	if u_def.is_empty():
		return false
	if not unit_definition_for(structure.unit_type, structure.owner).get("trains", []).has(unit_type):
		return false
```

The first refuses a unit that doesn't exist. The second refuses a unit this building isn't allowed to make. Notice that both simply return `false`. There's no message, just as with the Silo in Chapter 11. If you forget `trains`, the button will be there and pressing it will do nothing at all.

`abilities` is the button. Chapter 9 showed you that `RTSMain.get_card_buttons()` builds the command card from this list. Some buttons have fixed places: rally always sits at the end of the second row, and a Muster Hall's add-on modules and lift always go on the bottom row. The rest fill the free spaces in the order they're listed. Putting `train_marksman` right after `train_torchguard` places the new button at the right end of the top row, next to the other units.

The Muster Hall's `blurb` still says "Trains Riflemen, Breachers and Triage Specialists." You can add Marksmen to it if you like; it's only the tooltip text.

## Step 5: A fixture with a Muster Hall

You could start a skirmish now, build a Silo and a Muster Hall, and wait. That's a few minutes per try. Instead, make a fixture where the Muster Hall is already standing.

Create `tests/fixtures/muster-hall-ready.jsonld`:

```json
{
  "@type": "robos:RTSTestScenario",
  "rdfs:label": "Muster Hall ready to train",
  "seed": 7,
  "paused": true,
  "map": {"width": 64, "height": 48},
  "players": {"1": {"faction": "humans", "crystal": 300, "aether": 100},
              "2": {"faction": "humans", "crystal": 0, "aether": 0}},
  "units": [
    {"id": "hub", "type": "colony_hub", "owner": 1, "x": 12, "y": 24},
    {"id": "hall", "type": "muster_hall", "owner": 1, "x": 30, "y": 24}
  ]
}
```

Compared with Chapter 11's fixture, three things are new:

- The **Colony Hub** is there for supply. Every unit uses supply, and a hub provides 15 of it. Without one, the Marksman's job would sit in the queue waiting for room.
- The **Muster Hall** is placed already built. Structures listed in a fixture start finished, so it can train straight away.
- There's a **player 2** with nothing. The test will give them an enemy to shoot at later. A player listed in a fixture doesn't get a computer opponent unless the scenario asks for one, so whatever you give player 2 stands still and only fights back when something comes into range.

The player starts with 300 crystal and 100 aether, which makes the cost easy to check: after one Marksman there should be 225 and 75 left.

## Step 6: Test that it trains

Create `tests/test_marksman.gd`. It has the same frame as Chapter 11's test, with the `_check` and `_unit` helpers, plus one new helper that finds the first unit of a given type:

```gdscript
extends SceneTree
## The Marksman trains at a Muster Hall and outranges a Rifleman.

const FIXTURE := "res://tests/fixtures/muster-hall-ready.jsonld"
const SECOND := 64

var sim: Node
var failures: Array[String] = []


func _initialize() -> void:
	call_deferred("_run")


func _finish() -> void:
	print("PASS" if failures.is_empty() else "FAIL: %s" % ", ".join(failures))
	quit(0 if failures.is_empty() else 1)


func _first(unit_type: String) -> Dictionary:
	for u in sim.units.values():
		if u.unit_type == unit_type:
			return u
	return {}
```

Copy `_check` and `_unit` from [`test_silo_near_crystal.gd`](labs/chapter-11/test_silo_near_crystal.gd) to the bottom of the file. `SECOND` is the number of simulation ticks in one second of game time, so `step_ticks(29 * SECOND)` runs the clock for 29 seconds.

Now the first half of `_run`. It orders a Marksman, checks the bill, and then checks the timing from both sides: no Marksman just before 30 seconds, one just after.

```gdscript
func _run() -> void:
	await process_frame
	sim = root.get_node("SimEngine")
	sim.rts_mode = "backend"
	_check(sim.load_scenario_file(FIXTURE).ok, "the fixture loads")
	var hall := _unit("hall")
	var me: Dictionary = sim.players[1]

	var result: Dictionary = sim.issue_command([hall.tag], "train_marksman")
	_check(result.accepted == 1, "the Muster Hall accepts the order")
	_check(me.crystal == 225 and me.aether == 75, "the order costs 75 crystal and 25 aether")

	sim.step_ticks(29 * SECOND)
	_check(_first("marksman").is_empty(), "no Marksman before 30 seconds")
	sim.step_ticks(2 * SECOND)
	var marksman := _first("marksman")
	_check(not marksman.is_empty(), "a Marksman by 31 seconds")
	if marksman.is_empty():
		_finish()
		return
	_check(marksman.max_hp == 40.0, "the Marksman has its own stats")
	_finish()
```

The cost is checked straight after the order, not when the unit appears. That's because Starfall charges you when the building *accepts* the order, as you saw in Chapter 7. If you cancel the job, you get the money back.

The early `return` matters. If no Marksman appeared, every later line would read from an empty dictionary and stop with an error, which hides the real message. It's better to report "a Marksman by 31 seconds" and stop.

Run it from [`games/robos-rts`](..):

```sh
godot --headless --script res://tests/test_marksman.gd
```

You should see `PASS`. Before moving on, prove the test can fail, as you did in Chapter 11. Take `"marksman"` out of the Muster Hall's `trains` list and run it again. You should get:

```
FAIL: the Muster Hall accepts the order, the order costs 75 crystal and 25 aether, a Marksman by 31 seconds
```

Three checks fail, but they all come from one cause. When several checks fail at once, read the first one: here it says the hall refused the order, and that points straight at the rule you removed. The other two follow from it, since a refused order costs nothing and makes nothing. Put `"marksman"` back and the test passes again.

## Step 7: Test that it outranges a Rifleman

The Marksman's whole point is its range, so test that too. Starfall measures weapon range the way your `_gap` did in Chapter 8: from the edge of one unit to the edge of the other, not from centre to centre. Both soldiers have a radius of 0.85, so if you put an enemy Rifleman 15 units away, the gap between them is 15 − 0.85 − 0.85 = 13.3. That's inside the Marksman's 16 and outside the Rifleman's 12.5. The Marksman should be able to shoot without walking closer, and the Rifleman shouldn't be able to answer.

Replace the final `_finish()` in `_run` with:

```gdscript
	var enemy: Dictionary = sim.spawn_unit("rifleman", 2, marksman.pos + Vector2(15, 0))
	sim.issue_command([enemy.tag], "hold_position")
	var start: Vector2 = marksman.pos
	sim.issue_command([marksman.tag], "attack", Vector2.ZERO, enemy.tag)
	sim.step_ticks(4 * SECOND)
	_check(enemy.hp < 45.0, "the Marksman hits a Rifleman 15 away")
	_check(marksman.hp == 40.0, "the Rifleman can't shoot back")
	_check(marksman.pos.distance_to(start) < 0.5, "the Marksman fires without walking closer")
	_finish()
```

A few details:

- `spawn_unit` puts a unit straight onto the map, as you may have done in Chapter 11's exercise. The enemy belongs to player 2.
- The enemy gets `hold_position`, the same order as the **H** button. A unit that's being shot at walks toward the shooter to fight back. Holding position keeps it in place, so the test measures range and nothing else. Try deleting that line: the Rifleman closes the gap, shoots back, and "the Rifleman can't shoot back" fails.
- The `attack` command takes a position and a target tag. When you attack a unit, the position isn't used, so `Vector2.ZERO` is fine.
- The last check proves the Marksman didn't have to move. If its range were too short, it would walk forward until the enemy was in reach, and that check would catch it.

Run the test again. You should still see `PASS`. If you'd like to watch it happen, add a `print` of `enemy.hp` before `_finish()`. After four seconds, three shots have landed and the Rifleman is down to 3 HP.

## Step 8: See it in the game

The tests say the rules work. Now look at it. Open the fixture in the game, as you did in Chapter 11:

```sh
godot -- --scenario=res://tests/fixtures/muster-hall-ready.jsonld
```

Press **F12** to unpause and click the Muster Hall. At the right end of the top row of the command card is a new button, **Train Marksman**. Hover over it to see its cost. Press **R**: the crystal and aether counters drop, and the job appears in the hall's queue. Thirty seconds later the Marksman walks out.

It's a grey box. The button's picture is a grey box too. Everything works, and the game simply has no body to draw. That's the last missing piece.

## Step 9: Give it a body

Unit bodies come from [`scripts/RTSModels.gd`](../scripts/RTSModels.gd). Its `build` function first checks whether the unit has a ready-made model file, made in a 3D modelling tool and saved as a `.glb`; the Rifleman has one. If not, it builds the body in code from simple shapes, in a long `match` on the unit type:

```gdscript
# scripts/RTSModels.gd, inside build()
	match unit_type:
		"pioneer": _pioneer(root, team)
		"prospector": _prospector(root, team, glow)
		"rifleman": _rifleman(root, team, is_vale)
		"ridge_scout": _rifleman(root, team, false)
		# ... many more ...
		_: box(root, Vector3(r * 1.5, 1.4, r * 1.5), mat("fallback", STEEL), Vector3(0, 0.7, 0))
```

The last line, `_:`, is the grey box: it's what any unit not listed gets. Look at the line above it too. The Ridge Scout has no body of its own; it reuses the Rifleman's builder. You can do the same, and then add a little on top so the Marksman is easy to tell apart.

`_rifleman` builds a soldier from a capsule, a sphere and some boxes. Add a new builder after it that calls it and then adds a longer barrel and a scope:

```gdscript
static func _marksman(root: Node3D, team: Material) -> void:
	_rifleman(root, team, false)
	var dark := mat("h_dark", STEEL_DARK, Color.BLACK, 1.0, 0.4, 0.6)
	box(root, Vector3(0.55, 0.07, 0.07), dark, Vector3(1.45, 1.02, 0.18))
	box(root, Vector3(0.34, 0.1, 0.1), dark, Vector3(0.6, 1.14, 0.18))
```

`box` takes a size, a material and a position. Positions are in the unit's own space, where +X is the way it faces. The first box carries the barrel on past the rifle's muzzle, which ends at about X = 1.2. The second sits on top of the rifle as a scope. `mat("h_dark", ...)` reuses the same dark gunmetal the rifle is made of.

Then add one line to the `match`, next to the Ridge Scout:

```gdscript
		"marksman": _marksman(root, team)
```

Run the fixture again and train a Marksman. Now it's a soldier in your team's colour with a long gun.

![Three models side by side: a plain grey box, the Rifleman, and the Marksman with its long barrel and scope](images/marksman-models.png)

*Before and after: the grey box any unit gets without a model, the Rifleman, and your Marksman built from the Rifleman's code body.*

The Marksman is built from the Rifleman's *code* body, not from its `.glb` model file, so it looks simpler than the Rifleman beside it. That's normal for a new unit. A designer can make it a proper model later, and nothing else in the game needs to change when they do.

The [Blender chapter](14a-import-3d-models.md) shows how to adapt an existing CC0 model, export a GLB, and verify the result in Starfall before you build your own art.

You didn't have to do anything for the button picture or the portrait in the selection panel. When the game starts, [`RTSIcons.gd`](../scripts/RTSIcons.gd) takes a picture of every unit in `RTSData.units` using these same models, so both update on their own.

## What the Marksman still doesn't have

Select a Rifleman and it speaks. Select the Marksman and it says nothing, because it has no `"dialogues"` block. Watch them fire side by side and the Rifleman's gun kicks back while the Marksman's doesn't, because that movement is described in a separate file you'll meet in Chapter 14. The computer player never trains Marksmen, because nobody has told it to; that's Chapter 16.

These are the right things to leave for later. Each one makes the unit nicer to play with, and none of them changes what it does in the simulation. That's the same split you made in Outpost: the simulation decides what happens, and the rest of the game decides how it looks and sounds.

## When it goes wrong

**Pressing the button does nothing.** No error, no message, no money taken. `_enqueue_unit_production` refused the order without a word. Check that the ability's name is exactly `train_` plus the unit's `id`, and that the unit is in the building's `trains` list. Your test's first check, "the Muster Hall accepts the order", catches both.

**The game stops with an error the moment you select the Muster Hall.** The building's `abilities` list names `train_marksman`, but there's no entry for it in the `abilities` dictionary, so the command card has nothing to draw. Check the spelling in both places.

**Two buttons answer to the same key.** You picked a hotkey the building already uses. Look through the building's `abilities` list, find each one's `hotkey`, and choose a free letter.

**You changed a stat, but the unit in the game didn't change.** Starfall copies a unit's stats when it's created, as you saw in Chapter 9. Units already on the map keep their old numbers; start a new match or train a fresh one.

## Try it yourself

1. **A specialist.** Make the Marksman good against heavy infantry: give its weapon `"bonus": {"Armored": 8.0}`, so each shot does 8 extra damage to targets tagged `Armored`. Then add a check to your test that shows it.

   *Hint:* The Breacher is `Armored`. Spawn one for player 2 at the same distance, attack it, and compare how much HP it loses per shot with and without the bonus. Remember that the target's `armor` is taken off each hit, so don't expect exactly 22.

2. **A balance check.** You claimed the Marksman and the Rifleman deal about the same damage over time. Prove it: put one of each, side by side, against two enemy Riflemen holding position at close range, and check that after ten seconds the two targets have lost a similar amount of HP.

   *Hint:* Spawn all four with `spawn_unit` instead of training them, so the test doesn't have to wait. Keep the gap under 12.5 so both can shoot, and give the targets more HP than ten seconds of shooting can take, or one of them will die and stop counting.

## Recap and what's next

A Starfall unit is a handful of entries that point at each other: the unit itself in `RTSData.units`, a `train_` ability for its button, a building that lists it in `trains` and `abilities`, and a body in [`RTSModels.gd`](../scripts/RTSModels.gd). You built the Marksman by copying the Rifleman, proved with a fixture and a headless test that it trains, costs what it should and outranges a Rifleman, and then gave it a body of its own. Voices, animation and the computer player can all come later without changing how it fights. One thing the Rifleman has that your Marksman doesn't is a special button, Surge; in the next chapter, [Give a unit an ability](13-give-a-unit-an-ability.md), you'll find out how abilities like that work and give the Marksman one of its own.
