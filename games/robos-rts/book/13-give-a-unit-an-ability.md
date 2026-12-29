# Chapter 13 — Give a unit an ability

At the end of [Chapter 12](12-add-a-unit.md) your Marksman could be trained, could walk and could outshoot a Rifleman. Its command card had the same buttons as every other soldier: move, stop, hold position, attack. The Rifleman has one more, **Surge**, and you deliberately left it out. In this chapter you find out what sits behind a button like that, and then you give the Marksman a button of its own: **Steady Aim**, which lets it reach a little further for a few seconds.

An ability sounds like a new kind of thing, but you've already met every part of it. In Chapter 10 you followed a right-click down into `_issue_command_inner` and watched a `move` command turn into an order. In Chapter 11 you saw how a silent refusal confuses a player. And in Chapter 12 you learned that every button on the command card is an entry in the `abilities` dictionary. An ability is those three ideas put together.

## What you'll learn

- The four parts of an ability: the button, the rule, the state it leaves on the unit, and the code that reads that state.
- How the Rifleman's Surge is built, and why one of its data fields does nothing at all.
- How to add Steady Aim to the Marksman, with a cooldown the command card shows on its own.
- How to test something that lasts a while: before, during, after, and ready again.

## The idea: an ability is a command that leaves a mark

Think about Outpost's commands. Move, attack and train each gave a unit or a building something to *do*, and the simulation worked on it tick by tick until it was done. An ability is a command too, and it travels exactly the same road: the button sends it to `SimEngine.issue_command`, and `_issue_command_inner` decides what to make of it.

The difference is what happens next. A move order is a job: walk there, then stop. Most abilities aren't jobs. They change something about the unit for a while and then leave it alone. Surge makes a Rifleman faster for eleven seconds. Nothing walks anywhere because of it; the Rifleman just carries a mark that says "I'm surging", and the parts of the game that work out speed and rate of fire look for that mark.

So an ability has four parts:

1. **The button.** An entry in `RTSData.abilities` with a name, a hotkey and a description, and the ability's `id` in the unit's `abilities` list so the button shows up on its card. You did exactly this for `train_marksman` in Chapter 12.
2. **The rule.** A branch in `_issue_command_inner` that decides whether this unit may use the ability right now and, if so, what changes.
3. **The state.** The mark the rule leaves on the unit: usually a timer, sometimes a new form.
4. **The reader.** The code elsewhere in the simulation that looks at that state and behaves differently because of it.

Forget the first part and there's no button. Forget the second and the button does nothing. Forget the fourth and the button *seems* to work, which is the worst case of all. You'll see each of these go wrong in this chapter.

## Surge, part by part

Before you build anything, read how the Rifleman's Surge is put together. It's small, and it shows all four parts.

### The button

Open [`config/abilities.json`](../config/abilities.json) and search for `"id": "surge"`. That record defines what the card displays and supplies the ability’s tuning.

```json
{
  "@id": "urn:robos:starfall:abilities:surge",
  "@type": "robos:RTSAbilityDefinition",
  "id": "surge",
  "name": "Surge Injector",
  "hotkey": "T",
  "target": "none",
  "desc": "Spend 10 HP for +50% movement and attack speed for 11 seconds.",
  "hp_cost": 10.0,
  "duration": 11.0,
  "speed_mult": 1.5,
  "attack_speed_mult": 1.5,
  "sfx": "surge_activate"
}
```

You know most of these from `train_marksman`. `"target": "none"` means the button acts the moment you press it, without asking you to click on the map. Phase Step, which you'll meet below, has `"target": "point"` instead, so the game waits for you to click where to go. `"sfx"` names a sound, as the Marksman's weapon did.

The rest are numbers for the rule to use. Keep an eye on `speed_mult` and `attack_speed_mult`; they come back later.

### The rule

Now open [`scripts/engine/SimEngine.gd`](../scripts/engine/SimEngine.gd) and search inside `_issue_command_inner` for `if ctype == "surge":`. It's a few lines below the `move` branch you put a breakpoint on in Chapter 10. Leaving out two lines that only apply to the stricter competitive rules, it reads:

```gdscript
# scripts/engine/SimEngine.gd, in _issue_command_inner(), per unit
		if ctype == "surge":
			if surge_block_reason(u).is_empty():
				u["hp"] -= surge_hp_cost(u)
				u["surge_timer"] = float(RTSData.get_ability_def("surge").duration)
				emit_signal("ability_triggered", u, "surge", u["pos"])
				accepted += 1
			continue
```

This runs once for each selected unit `u`. Read it as a sentence: if nothing blocks this unit from surging, take 10 HP off it, start an 11-second timer, tell anyone listening that an ability fired, and count the unit as having accepted the order. Then `continue` on to the next unit.

That `continue` matters more than it looks. Below the ability branches, `_issue_command_inner` has code that turns a command into an ordinary order on the unit's list. An ability doesn't want that; it's finished as soon as it's set its timer. `continue` skips the rest of the loop for this unit, so the ability never reaches that code. You'll see what happens if you forget it.

### Who may use it

`surge_block_reason` answers the question "why can't this unit surge?", and returns an empty string when there's no reason:

```gdscript
func surge_block_reason(unit: Dictionary) -> String:
	if unit.unit_type not in ["rifleman", "breacher"]:
		return "Select a Rifleman or Breacher."
	return "Not enough health." if unit.hp <= surge_hp_cost(unit) else ""
```

(Again, the competitive-rules lines are left out.) Look at the first check. Chapter 12 gave you the feeling that a unit's `abilities` list is what decides which buttons it has. That's true for the *buttons*. The simulation itself never reads that list. It checks the unit type by hand, here, in a list written into the function.

Why both? Because the command card isn't the only thing that sends commands. Your tests call `issue_command` directly, and so will the computer player in Chapter 16. If a test sends `"surge"` to a Marksman, the only thing standing in the way is this check.

The same function also feeds the command card. Search [`RTSMain.gd`](../scripts/RTSMain.gd) for `"surge":` in `_block_reason`, the function from Chapter 12 that decides whether a button is greyed out. It calls `SimEngine.surge_block_reason` and shows the answer when you press the button. That's the lesson from Chapter 11 put into practice: one function, written once, gives the rule *and* the message, so the player never gets a silent refusal.

### The state, and who reads it

The rule's real work is one line: `u["surge_timer"] = 11.0`. Every unit is created with `surge_timer` set to `0.0`, and once per tick `_update_unit_timers` counts it down:

```gdscript
# scripts/engine/SimEngine.gd, in _update_unit_timers(u, dt)
	if u["surge_timer"] > 0.0:
		u["surge_timer"] = max(0.0, u["surge_timer"] - dt)
```

`dt` is the length of one tick in seconds, so after eleven seconds of game time the timer is back at zero.

Nothing in that timer makes the Rifleman faster. That's the job of the readers. When the simulation works out how fast a unit may walk, in `effective_move_speed`, it does this near the end:

```gdscript
	if unit.surge_timer > 0.0:
		speed *= 1.5
```

And rate of fire? Think back to Outpost. A soldier fired, then had to wait out its `cooldown` before it could fire again. Starfall has the same `weapon_cooldown` on every unit, counted down in that same `_update_unit_timers`:

```gdscript
	if u["weapon_cooldown"] > 0.0:
		u["weapon_cooldown"] = max(0.0, u["weapon_cooldown"] - dt * _attack_speed_multiplier(u))
```

`_attack_speed_multiplier` starts with `1.5 if unit.surge_timer > 0.0 else 1.0`. So a surging Rifleman doesn't fire bigger bullets; its cooldown simply runs out one and a half times as fast, and it gets to shoot again sooner.

### The sound

The last line of the rule emitted `ability_triggered`. The simulation doesn't play sounds; you set up the same split in Outpost, where the simulation emitted `shot_fired` and the world drew the tracer. Here [`RTSAudio.gd`](../scripts/RTSAudio.gd) listens for `ability_triggered`, looks up the ability's `sfx` in its data entry, and plays `surge_activate` at the unit's position. Any new ability that emits this signal and has an `sfx` gets its sound for nothing.

### A field nothing reads

Now go back to the data entry. It says `"speed_mult": 1.5` and `"attack_speed_mult": 1.5`. The code above says `1.5` too, but it writes the number in directly. It never looks at the data.

Try it. Change `"speed_mult"` to `3.0`, run the game and surge a Rifleman. It's exactly as fast as before. Search [`SimEngine.gd`](../scripts/engine/SimEngine.gd) for `speed_mult` and you won't find it. The field is a note to whoever reads the data, nothing more. Change it back.

This happens in every game that has grown for a while. Someone writes the number in the data, someone else writes it in the code, and only one of them is real. The habit to take away: **before you trust a field in the data, search for its name in the code.** If nothing reads it, changing it does nothing.

## Other shapes of ability

Surge is a timed boost. Abilities come in a few other shapes, and each of the three factions you met in Chapter 1 has examples. You don't need to read their code now; it's enough to know the shapes, so you can pick the right one when you design your own.

- **A timed boost, like Surge.** The Aurelian Concord's Sunblade has *Sunblade Rush*: its branch sets `charge_timer` to 3.5 seconds, and `effective_move_speed` makes it 80% faster while the timer runs.
- **A jump.** The Concord's Skirmisher has *Phase Step*, with `"target": "point"`. Its branch moves the unit straight to the clicked spot, up to 18 away, clears its orders, and starts a 7-second `phase_cooldown` before it can do it again.
- **A change of form.** Your own Provision Silo from Chapter 11 has a *Lower Silo* button. A lowered silo is really a different unit entry, `silo_retracted`, which units can walk over. The ability swaps the silo from one entry to the other after a short delay. The Meridian Guard's Howitzer sets itself up for long-range fire the same way, and the Gnarl Brood's burrowing units hide underground with a similar switch. When the Silo can't lower, because a unit is standing on it, say, its branch emits a `notice` with the reason, so the player sees why.
- **No button at all.** The Breacher's shots slow whatever they hit for two seconds. That isn't an ability on the command card; it's a few lines in the code that applies a weapon hit. A rule doesn't need a button to be part of a unit's character.

You may have noticed two ways of keeping time. Surge stores *seconds left* in `surge_timer` and counts it down every tick. Newer abilities in Starfall store *the tick when something ends* instead, in a key ending in `_until`, and *the tick when it's ready again* in a key ending in `_ready`. Nothing has to count down; you just compare with the current `tick`. There's a bonus, too. `RTSMain._block_reason` checks every button for a key called `<ability id>_ready`, and if it's still in the future it greys the button out with the message "*Name* is recharging." The command card draws a dark sweep over it at the same time. You'll use that for Steady Aim.

## Designing Steady Aim

The Marksman's whole job is reach. Its range is 16 and a Rifleman's is 12.5, so it can already stand off and shoot. Steady Aim makes that job sharper for a moment: for six seconds the Marksman's range grows by 4, to 20. It costs no health, but you can only use it every twenty seconds.

In the four parts:

1. **The button:** a `steady_aim` entry in `RTSData.abilities`, hotkey **T**, and `"steady_aim"` added to the Marksman's `abilities` list.
2. **The rule:** a `steady_aim` branch in `_issue_command_inner`, with its own block reason.
3. **The state:** two ticks on the unit, `steady_aim_until` for when the extra range runs out and `steady_aim_ready` for when it can be used again.
4. **The reader:** the code that works out a weapon's range.

Hotkey **T** is free on the Marksman's card, and using the same key as Surge means a player who knows the Rifleman reaches for the right key.

## Step 1: Start from the Marksman

Steady Aim needs the Marksman, so start from the branch you made in Chapter 12. From the repository root:

```sh
git switch add-marksman
git switch -c steady-aim
```

The new branch begins with everything from Chapter 12 already in it.

The [Steady Aim patch](labs/chapter-13/steady-aim.patch) applies after the Chapter 12 edits. The [rules test](labs/chapter-13/test_steady_aim.gd) and the [two-Marksman scenario](labs/chapter-13/steady-aim.jsonld) use the real unit and ability. If you apply the patch rather than typing the lesson, compare the affected functions with the steps below. You’ll reuse this exact implementation in Relay Approach.

```sh
godot --headless --path . --script res://book/labs/chapter-13/test_steady_aim.gd
godot --path . -- --scenario=res://book/labs/chapter-13/steady-aim.jsonld
```

## Step 2: Add the button

In the `@graph` array in [`config/abilities.json`](../config/abilities.json), add Steady Aim after the Surge record.

```json
{
  "@id": "urn:robos:starfall:abilities:steady_aim",
  "@type": "robos:RTSAbilityDefinition",
  "id": "steady_aim",
  "name": "Steady Aim",
  "hotkey": "T",
  "target": "none",
  "desc": "+4 range for 6 seconds. 20 second cooldown.",
  "duration": 6.0,
  "range_bonus": 4.0,
  "cooldown_seconds": 20,
  "sfx": "shade_snipe_lock"
}
```

`duration` and `range_bonus` are for your rule to read, and this time you'll make sure something reads them. `cooldown_seconds` is a name the command card already knows; it uses it to work out how far along the dark sweep should be. For the sound, `shade_snipe_lock` borrows the lock-on click of a sniper ability that already exists in the game, the same way the Marksman's rifle borrowed `rifle_fire`.

Then put the button on the Marksman's card. In the Marksman’s record in [`config/units.json`](../config/units.json), update the `abilities` list.

```json
		"abilities": ["move", "stop", "hold_position", "attack", "steady_aim"],
```

You don't need to choose where on the card it goes. For units, the command card puts the basic orders in the top two rows and anything else, like Surge or Steady Aim, on the bottom row.

## Step 3: Write the rule

Steady Aim's block reason comes first, because the rule uses it. In [`SimEngine.gd`](../scripts/engine/SimEngine.gd), find `func surge_block_reason` and add this just above it:

```gdscript
func steady_aim_block_reason(unit: Dictionary) -> String:
	if unit.unit_type != "marksman":
		return "Select a Marksman."
	if int(unit.get("steady_aim_ready", 0)) > tick:
		return "Steady Aim is recharging."
	return ""
```

`unit.get("steady_aim_ready", 0)` reads the key if it's there and uses `0` if it isn't. A Marksman that has never aimed has no such key, and tick 0 is always in the past, so it's ready.

Now the branch itself. In `_issue_command_inner`, find `if ctype == "surge":` and add this just above it:

```gdscript
		if ctype == "steady_aim":
			if steady_aim_block_reason(u).is_empty():
				var aim := RTSData.get_ability_def("steady_aim")
				u["steady_aim_until"] = tick + ceili(float(aim.duration) * TICK_RATE)
				u["steady_aim_ready"] = tick + ceili(float(aim.cooldown_seconds) * TICK_RATE)
				ability_triggered.emit(u, "steady_aim", u.pos)
				accepted += 1
			continue
```

It's the same shape as Surge. `TICK_RATE` is 64, the same number as the `SECOND` constant in your tests, so six seconds from now is `tick + 384`. Unlike Surge, this rule reads its numbers from the data entry, so if you later decide Steady Aim should last eight seconds, you change one place.

`ability_triggered.emit(...)` is the newer way of writing `emit_signal("ability_triggered", ...)`; they do the same thing.

## Step 4: Make the range read it

This is the step that's easy to forget, because without it everything else still looks fine: the button appears, the sound plays, the cooldown sweeps. The Marksman just doesn't reach any further.

Every question the simulation asks about range, whether a unit can shoot what it's attacking, whether an enemy has walked close enough to fire at, how close it needs to walk, ends up in one function: `_effective_weapon_range`. Search for it. It starts like this:

```gdscript
func _effective_weapon_range(unit: Dictionary, weapon: Dictionary) -> float:
	var reach := float(weapon.get("range", 0.0))
```

Below that line come a series of bonuses from upgrades, each adding to `reach`. Add yours straight after the first line:

```gdscript
	if reach > 0.0 and int(unit.get("steady_aim_until", 0)) > tick:
		reach += float(RTSData.get_ability_def("steady_aim").range_bonus)
```

The `reach > 0.0` check follows the pattern of the lines below it: a unit with no ranged weapon shouldn't suddenly get one.

Because every range question goes through this one function, this single edit changes all of them at once. While aiming, the Marksman will fire at a target 20 away, a Marksman on hold position will pick out enemies 20 away by itself, and an attacking Marksman will stop walking as soon as its target is 20 away. That's what you want from one place to change.

## Step 5: A test with a target just out of reach

You can reuse Chapter 12's fixture, `tests/fixtures/muster-hall-ready.jsonld`. It gives you a small empty map and two players, which is all this test needs; you'll put the soldiers on the map with `spawn_unit`.

The setup needs some thought. You want an enemy that is out of the Marksman's normal reach but inside its aimed reach. Remember from Chapter 12 that range is measured edge to edge. Put the Marksman at (20, 40) and an enemy Rifleman at (39, 40): their centres are 19 apart, and with a radius of 0.85 each, the gap is 19 − 1.7 = 17.3. That's more than 16 and less than 20.

There's one more snag. Over the test the Marksman will land four shots of 14 damage, which is 56, and a Rifleman has 45 HP. If the target dies halfway through, the later checks have nothing to measure. So give it 500 HP for the test; it's a target, not an opponent.

Create `tests/test_steady_aim.gd`:

```gdscript
extends SceneTree
## Steady Aim lets a Marksman hit a target it otherwise can't reach.

const FIXTURE := "res://tests/fixtures/muster-hall-ready.jsonld"
const SECOND := 64

var sim: Node
var failures: Array[String] = []


func _initialize() -> void:
	call_deferred("_run")
```

Copy `_finish` and `_check` from [`test_marksman.gd`](labs/chapter-12/test_marksman.gd) to the bottom of the file. Then the first part of `_run`: set the scene up and prove that, without the ability, the target really is out of reach.

```gdscript
func _run() -> void:
	await process_frame
	sim = root.get_node("SimEngine")
	sim.rts_mode = "backend"
	_check(sim.load_scenario_file(FIXTURE).ok, "the fixture loads")

	var marksman: Dictionary = sim.spawn_unit("marksman", 1, Vector2(20, 40))
	var enemy: Dictionary = sim.spawn_unit("rifleman", 2, Vector2(39, 40))
	enemy.max_hp = 500.0
	enemy.hp = 500.0
	sim.issue_command([marksman.tag], "hold_position")
	sim.issue_command([enemy.tag], "hold_position")

	sim.step_ticks(3 * SECOND)
	_check(enemy.hp == enemy.max_hp, "without Steady Aim the Rifleman is out of reach")
```

Both soldiers hold position, so neither walks toward the other. If the Marksman could reach, it would fire on its own, as a unit on hold position does. Three quiet seconds prove it can't.

That first check is easy to skip, and it's the one that makes the rest mean something. Without it, a mistake in the setup, such as placing the enemy a little too close, would let the test pass whether Steady Aim worked or not.

Now use the ability and check each stage of its life:

```gdscript
	var result: Dictionary = sim.issue_command([marksman.tag], "steady_aim")
	_check(result.accepted == 1, "the Marksman takes the order")
	sim.step_ticks(2 * SECOND)
	_check(enemy.hp < enemy.max_hp, "with Steady Aim the Marksman hits it")

	result = sim.issue_command([marksman.tag], "steady_aim")
	_check(result.accepted == 0, "a second Steady Aim is refused while it recharges")
	_check(sim.steady_aim_block_reason(marksman) == "Steady Aim is recharging.", "the reason says why")

	sim.step_ticks(5 * SECOND)
	var hp_after_aim: float = enemy.hp
	sim.step_ticks(3 * SECOND)
	_check(enemy.hp == hp_after_aim, "after 6 seconds the extra range is gone")

	sim.step_ticks(11 * SECOND)
	_check(sim.issue_command([marksman.tag], "steady_aim").accepted == 1, "after 20 seconds it works again")
	_check(sim.issue_command([enemy.tag], "steady_aim").accepted == 0, "a Rifleman can't use it")
	_finish()
```

Follow the clock. The order goes in at 3 seconds, so the extra range lasts until 9 and the button is ready again at 23. The checks look at 5 seconds (shots have landed), at 10 seconds (note the HP), at 13 seconds (no new damage, so the range really did shrink back), and at 24 seconds (ready again). The last check sends the order to the enemy Rifleman, which proves that the unit-type check in your block reason works even when no command card is involved.

Run it from [`games/robos-rts`](..):

```sh
godot --headless --script res://tests/test_steady_aim.gd
```

You should see `PASS`.

## Step 6: Break it on purpose

You know the drill from Chapters 11 and 12: a test you've never seen fail might not be testing anything. This time, break the step that's easiest to forget. In `_effective_weapon_range`, change your new line's `if reach > 0.0 and` to `if false and`, so the bonus is never added, and run the test again:

```
FAIL: with Steady Aim the Marksman hits it
```

Only one check fails. The order is still accepted, the cooldown still refuses a second use, and it's ready again after twenty seconds: everything a player would notice from the command card works. The test caught the one thing that matters, which is that the Marksman doesn't actually reach any further. Put the line back.

Now try the other easy mistake. Delete the `continue` at the end of your `steady_aim` branch and run the test once more:

```
FAIL: after 6 seconds the extra range is gone
```

That's a strange message for a missing `continue`, so it's worth understanding. Without `continue`, the command falls through into the code below the ability branches, which treats it as an ordinary order and replaces whatever the Marksman was doing. Its hold-position order is wiped out. When the extra range runs out, a Marksman with no hold order does what any unit does when it's been fighting: it steps forward to keep shooting. Print `marksman.pos` at the end and you'll see it has moved. The range check didn't fail; the Marksman walked into range. Put the `continue` back and the test passes again.

## Step 7: See it in the game

Tests tell you the rule works. To see it, make a fixture with two Marksmen facing two Rifleman targets at the same distance as in the test. Save this as `tests/fixtures/steady-aim.jsonld`:

```json
{
  "@type": "robos:RTSTestScenario",
  "rdfs:label": "Steady Aim range",
  "seed": 7,
  "paused": true,
  "map": {"width": 64, "height": 48},
  "players": {"1": {"faction": "humans", "crystal": 300, "aether": 100},
              "2": {"faction": "humans", "crystal": 0, "aether": 0}},
  "units": [
    {"id": "m1", "type": "marksman", "owner": 1, "x": 22, "y": 22, "hold_position": true},
    {"id": "m2", "type": "marksman", "owner": 1, "x": 22, "y": 26, "hold_position": true},
    {"id": "r1", "type": "rifleman", "owner": 2, "x": 41, "y": 22, "hold_position": true},
    {"id": "r2", "type": "rifleman", "owner": 2, "x": 41, "y": 26, "hold_position": true}
  ]
}
```

`"hold_position": true` is new: the scenario loader gives the unit a hold-position order as soon as it's placed, just as your test did with `issue_command`. Without it, the Rifleman targets would wander over and start a fight on their own.

Run it:

```sh
godot -- --scenario=res://tests/fixtures/steady-aim.jsonld
```

Drag a box around both Marksmen. The bottom row of the command card has a new button with **T** in its corner.

![Two blue Marksmen selected on the left of a grassy field, two red Riflemen on the right, and the command card showing move, stop, hold, attack, hold fire and patrol in the top rows with a grey T button alone on the bottom row](images/steady-aim-ready.png)

*Steady Aim on the Marksman's card: the basic orders take the top two rows and the new ability starts the bottom one.*

The picture on the button is a plain grey circle. Ability pictures are drawn by hand in [`RTSHud.gd`](../scripts/RTSHud.gd), in a function called `_glyph` with a long `match` on the ability's id, and anything it doesn't know gets this circle. Like the grey box in Chapter 12, it's a sign that something is missing, not that something is broken.

Press **F12** to unpause and wait a few seconds. Nobody fires. Now press **T**. You hear the lock-on click, and moments later both Marksmen start shooting at targets they couldn't reach before.

![The same field a few seconds later: the red Riflemen's health bars have dropped, and the T button on the command card is darkened](images/steady-aim-used.png)

*Two seconds after pressing T: both targets have been hit, and the dark sweep over the button shows Steady Aim recharging.*

Look at the button. It's covered in a dark sweep that shrinks over twenty seconds. Press **T** again while it's dark and you get an error sound and the message "Steady Aim is recharging." You didn't write any of that. The command card found `steady_aim_ready` on the Marksman because of its name, worked out the sweep from `cooldown_seconds`, and wrote the message from the ability's `name`. After six seconds the shooting stops, and after twenty the button is bright again.

## Back to Outpost

In Outpost, a command was a short dictionary that `Sim` turned into an order: `move` gave the unit somewhere to go, `attack` gave it someone to shoot. Abilities would have fitted in the same place, as one more `match` branch in the code that applies commands. That's all Starfall does. The only new idea is that an ability usually doesn't give the unit a job; it leaves a mark, and the code you'd already written for speed, cooldown or range reads the mark.

That's also why the reader is the step to worry about. In Outpost you had one function each for movement, for cooldown and for the gap between units, so you'd have known exactly where to add a bonus. In Starfall, those are `effective_move_speed`, `_update_unit_timers` and `_effective_weapon_range`. When you design an ability, decide first which of these it changes. That tells you where its reader goes.

## When it goes wrong

**Pressing the button does nothing, with no message.** `issue_command` came back with `accepted: 0` and no error. Either the branch isn't there (check the spelling of `ctype == "steady_aim"` against the data entry's `id`), or your block reason refused the unit. In a test, print `sim.steady_aim_block_reason(marksman)` and read what it says.

**The button works, but the unit doesn't change.** The rule set its state and nothing reads it. Search for your state's name, such as `steady_aim_until`, and check it appears in the reader as well as in the rule. This is also what happens when you trust a data field that no code reads, like Surge's `speed_mult`.

**The unit forgets what it was doing when you use the ability.** The branch is missing its `continue`, so the ability also became an ordinary order. You saw this in Step 6.

**The button isn't on the card.** The ability's id isn't in the unit's `abilities` list, or you added it to the Rifleman by mistake. Remember that units already on the map keep their old data, so start a fresh match.

**The cooldown sweep doesn't show.** The card only knows about cooldowns stored under exactly `<ability id>_ready`. A key called `steady_ready` or `aim_ready` works for your rule but is invisible to the card.

## Try it yourself

1. **Let the Marksman Surge.** Add `"surge"` to the Marksman's `abilities`, and check in the game that pressing the button refuses with "Select a Rifleman or Breacher." Then make it work. Add a check to your test that a Marksman's Surge is accepted and costs it 10 HP.

   *Hint:* The refusal comes from `surge_block_reason`. Both Surge and Steady Aim use **T**, so give one of them a different hotkey on the Marksman's card first; the Ridge Scout in Chapter 12 showed you that two buttons on one card can't share a key.

2. **A price for steadiness.** Make the Marksman fire more slowly while it aims: say, one shot every two seconds instead of every one and a half. Add a check that counts the shots over the six seconds.

   *Hint:* You need a reader, not a new rule. `_attack_speed_multiplier` is where Surge speeds up the cooldown; multiply by 0.75 there while `steady_aim_until` is in the future. To count shots, measure the enemy's HP before and after and divide by 14.

3. **Give it a picture.** Draw Steady Aim's button so it isn't a grey circle.

   *Hint:* Add a `"steady_aim":` case to the `match` in `RTSHud._glyph`. The cases around it draw with `draw_circle`, `draw_line` and `draw_arc` around the button's centre `c`, scaled by `u`. A circle with a cross through it makes a fine telescopic sight.

## Recap and what's next

An ability is a command that leaves a mark. It has a button in `RTSData.abilities`, a rule in `_issue_command_inner` that checks a block reason and sets some state on the unit, and a reader elsewhere in the simulation that changes behaviour because of that state. You read Surge to see each part, found a data field that does nothing, and then built Steady Aim with ticks stored under `_until` and `_ready` so the command card showed its cooldown for free. Your test checked every stage of its life, and breaking it on purpose showed which mistakes it catches.

The Marksman now plays properly, but it still doesn't *look* like it's firing a heavy rifle: no recoil, no long flash, and a borrowed gunshot. In the next chapter, [Make combat look and sound right](14-make-combat-look-and-sound-right.md), you follow a shot from the simulation to the screen and the speakers, and give the Marksman a shot that feels as long as its range.
