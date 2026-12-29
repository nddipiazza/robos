# Chapter 16 — How the built-in AI plays

In Chapter 15 you built a map. A map isn't much fun alone, and most of the time the opponent on the other side of it is the computer. You've met a computer player before: at the end of Chapter 8 you wrote Outpost's `EnemyAI`, a small script that mines, builds a barracks, trains soldiers and attacks once it has six. In Chapter 9 you saw that Starfall also has an AI, and that it runs every eighth tick. This chapter opens it up.

You'll find that Starfall's opponent is the same idea as yours, with three rules added so that it plays like a person instead of like a program: it pays for everything, it sees only what fog of war lets it see, and it can only give orders where its "camera" is looking.

## What you'll learn

- How Starfall decides which seats the computer plays, and how often it thinks.
- Why the AI has a camera of its own, and what it does when an order is "waiting for the camera".
- How its opening build order is written: a list of checks that each stop the turn early.
- When it decides to attack, and how fog of war decides *where* it goes.
- How to watch its opening in a few seconds with a headless lab script, and compare strategies.

## The idea: a fair opponent

Open your Outpost project from Chapter 8 and look at `enemy_ai.gd` again. Its whole life is one function, `think()`, which `Sim` calls every 20 ticks. Each time, it looks at every unit in the game, sorts out its own, and decides what to do from scratch. It keeps no memory. It gives orders only through `issue_command`, the same door the player's mouse uses, so it can't cheat by moving units directly.

That part is fair. But look at how it chooses where to attack:

```gdscript
## The enemy building that was placed first: usually their base.
func _enemy_building() -> Dictionary:
	for id in sim.units:
		var unit: Dictionary = sim.units[id]
		if unit.team != team and sim.is_building(unit):
			return unit
	return {}
```

It reads `sim.units`, the whole game, and picks your base off the list. You never showed it your base. It just knows. In Outpost that's fine, because the map is small and has no hidden areas. In a game like StarCraft II, it would be cheating. A human player can't see the whole map. They see a screen's worth of it at a time, and even on that screen, places far from their own units are covered by **fog of war**.

Fog of war is something Outpost doesn't have, so here it is in plain words. Each unit and building can see a circle around itself. Inside those circles you see everything live. Outside them, the map is darkened: you remember the ground you've explored, but enemy units there are hidden, and you only know about enemy buildings you've seen before. You played with fog on in Chapter 1 without thinking about it; it's why the far side of Frontier Hunters looked dim. In Starfall's simulation, `SimEngine.can_see_unit(pid, unit)` and `SimEngine.can_see_position(pid, point)` answer "can this player see that right now?"

A good built-in AI follows the same limits as the player. Starfall's does this with three rules, and you'll see each of them in its code:

1. **It pays.** Every building and unit goes through the same paid commands the player uses. Difficulty changes how often it decides, how many workers it wants and how big an army it waits for. It never changes damage, income or starting resources.
2. **It only knows what it has seen.** Enemy units count only while visible. Enemy buildings are remembered once seen, the way a player remembers them under the fog.
3. **It acts through a screen.** The AI has a rectangle, the size of a normal game camera, and it can only select units and click targets inside it. Moving that rectangle takes time.

Rule 3 is the one most RTS AIs skip, and it's the reason this AI feels less like a machine. A program could give orders to forty units on four parts of the map in the same tick. A player can't.

## Step 1: Find where the AI runs

You saw this line in Chapter 9, inside `SimEngine._step_single_tick`:

```gdscript
		RTSCommanderAI.step_ai(TICK_DT * 8.0)
```

It runs every eighth tick, eight times a second. `RTSCommanderAI` is an autoload, like `SimEngine`, and lives in [`scripts/engine/RTSCommanderAI.gd`](../scripts/engine/RTSCommanderAI.gd). It doesn't hold one enemy object the way your `Sim.ais` array does. It holds a dictionary of **directives**, one per seat, that says whether the computer plays that seat and how. When you start a skirmish from the VERSUS menu, `SimEngine` sets one for seat 2:

```gdscript
func set_skirmish_directive(pid: int, difficulty: String, strategy: String) -> void:
	player_directives[pid] = {"enabled": true, "mode": "skirmish", "difficulty": difficulty, "strategy": strategy}
```

`difficulty` and `strategy` are the **AI difficulty** and **AI strategy** you chose in Chapter 1's skirmish panel: Easy, Normal or Hard, and Rush, Balanced, Economy or Siege.

Now open `step_ai`. Here is its skeleton, with the start-up code and the other modes cut out:

```gdscript
func step_ai(_dt: float) -> void:
	for pid in [1, 2, 3]:
		var cfg = player_directives.get(pid, {})
		if not bool(cfg.get("enabled", false)):
			continue
		var view := _view(pid)
		if not view.center.is_finite():
			# Start at the seat's base, or at its first controlled unit in a scenario.
			# ...
		var mode = str(cfg.get("mode", "idle"))
		match mode:
			"skirmish":
				if SimEngine.tick % 16 == 0:
					_run_howitzer_micro(pid, false)
				skirmish_ai.step_player(pid, cfg)
			"coop_partner":
				# ... the co-op ally, Chapter 17
```

For every seat with an enabled directive, it makes sure the seat has a `view` (that's the camera, Step 2), then hands the seat to a mode. A skirmish seat goes to `skirmish_ai.step_player`, which lives in [`scripts/engine/RTSSkirmishAI.gd`](../scripts/engine/RTSSkirmishAI.gd). That's the function that corresponds to your `think()`. The `"coop_partner"` mode is the AI ally in co-op, which you'll meet in Chapter 17; it's built from the same pieces.

`step_player` is called eight times a second, but it doesn't make big decisions that often. Its first lines set a slower pace:

```gdscript
# Macro decisions use the same paid commands as the player. Difficulty changes
# cadence, worker targets and army size, never damage, income or starting assets.
func step_player(pid: int, cfg: Dictionary) -> void:
	if _continue_defense_intercept(pid, cfg):
		return
	var defense_only := SimEngine.tick < int(cfg.get("next_tick", 0))
	if defense_only and SimEngine.tick < int(cfg.get("defense_recheck_tick", 2147483647)):
		return
	cfg.erase("defense_recheck_tick")
	var difficulty = str(cfg.get("difficulty", "normal"))
	var cadence = {"easy": 256, "normal": 128, "hard": 64}[difficulty]
	if not defense_only:
		cfg["next_tick"] = SimEngine.tick + cadence
```

That comment at the top is rule 1, written down. The **cadence** is the number of ticks between decisions: 64 ticks (one second) on Hard, two seconds on Normal, four on Easy. Your `EnemyAI` had one fixed `THINK_TICKS`; Starfall makes it the main thing difficulty controls. Between decisions, the function can still wake up early to check whether its base is under attack, which is what the `defense_only` lines allow.

Notice where the AI keeps its state: in `cfg`, the directive dictionary itself. `next_tick`, and later `attacking`, are written straight into it. Unlike your `EnemyAI`, this one has a memory, and the directive is where most of it lives.

## Step 2: Give the AI a camera

Open [`scripts/engine/RTSCommanderView.gd`](../scripts/engine/RTSCommanderView.gd). It's short enough to read whole:

```gdscript
extends RefCounted

# A conservative footprint inside the normal gameplay camera at its default zoom.
const HALF_VIEW := Vector2(26.0, 16.0)
const PAN_TICKS := 16

var center := Vector2.INF
var ready_tick := 0
var hold_until := 0
var selection_pan := false
var selected := {}
var active_selection: Array = []
var buildings := {}

func contains(point: Vector2, tick: int) -> bool:
	return tick >= ready_tick and Rect2(center - HALF_VIEW, HALF_VIEW * 2.0).has_point(point)

func focus(point: Vector2, tick: int, cadence: int) -> bool:
	if contains(point, tick):
		return true
	if point.is_finite() and tick >= hold_until:
		center = point
		ready_tick = tick + PAN_TICKS
		hold_until = ready_tick + cadence
	return false

func acted(tick: int) -> void:
	hold_until = tick
	selection_pan = false
```

This is the AI's screen. It's a rectangle 52 by 32 map units around `center`, about what a player sees at the normal zoom. There's no `Camera3D` here and nothing is drawn; it's only a rule about where the AI may act.

`contains` asks "is this point on my screen right now?" Note the `tick >= ready_tick` part: right after the camera moves, nothing counts as on screen for `PAN_TICKS`, a quarter of a second. That's the time a person needs to look at a new place before they can click in it.

`focus` moves the camera to a point, but not whenever it likes. After a move, the camera has to stay put until `hold_until`, which is the quarter-second plus a cadence. A player who jumps to their base to queue a unit doesn't jump away again in the same instant.

`acted` is called after a successful order. It ends the hold early, because once you've done what you came to do, you're free to look elsewhere.

`RTSCommanderAI.look_at` wraps `focus` and picks the hold time from the difficulty:

```gdscript
func look_at(pid: int, point: Vector2) -> bool:
	var difficulty: String = player_directives.get(pid, {}).get("difficulty", "hard")
	var view := _view(pid)
	var prev_center: Vector2 = view.center
	var ok: bool = view.focus(point, SimEngine.tick, {"easy": 256, "normal": 128, "hard": 64}[difficulty])
	if view.center != prev_center:
		_notify_replay_camera(pid)
	return ok
```

So an Easy AI lingers four seconds on each place it looks at, and a Hard one only one second. That's how "harder" means "a faster player", not "a player with bonuses". The `_notify_replay_camera` line records each camera move in the replay, so you can watch where the AI was looking when you play a replay back.

## Step 3: Send orders through the camera

The skirmish AI never calls `SimEngine.issue_command` directly. It calls `RTSCommanderAI.issue_order`, which takes the same arguments and checks rules 2 and 3 first. The middle of the function is the interesting part:

```gdscript
	var chosen: Array = []
	for tag in tags:
		var unit: Dictionary = SimEngine.units.get(int(tag), {})
		if unit.is_empty() or unit.owner != pid or not SimEngine.can_see_unit(pid, unit):
			continue
		var on_screen: bool = view.contains(unit.pos, SimEngine.tick)
		if on_screen:
			view.selected[tag] = true
		if on_screen or (targeted and view.selected.has(tag)):
			chosen.append(tag)
	if chosen.is_empty():
		look_at(pid, actor.pos)
		return {"ok": false, "camera_pending": true}
	view.active_selection = chosen.duplicate()
	if targeted and not view.contains(point, SimEngine.tick):
		if view.contains(actor.pos, SimEngine.tick) and not view.selection_pan:
			view.acted(SimEngine.tick)
			view.selection_pan = true
		look_at(pid, point)
		return {"ok": false, "camera_pending": true}
	# ...
	var result := SimEngine.issue_command(chosen, command, point, target_tag, order_extra, queued, stay_on_route)
```

Read it as what a player does with a mouse:

1. **Select.** Only units on screen can be picked. A unit that was selected earlier stays selected when the camera moves, just as your selection does when you scroll away. That's the `view.selected` dictionary.
2. **If nothing could be selected, look.** The camera starts moving toward the first unit, and the function returns `camera_pending`.
3. **If the target is off screen, look there.** A player who wants to send units across the map selects them, then scrolls to the destination and clicks. The function does the same: it pans to the target and returns `camera_pending` again.
4. **Click.** Only when the units are chosen and the target is on screen does the order go to `SimEngine.issue_command`, the same function your right-click reached in Chapter 10.

Before all this, the top of the function also rejects orders aimed at things the AI can't see: an enemy unit that's hidden by fog, or a build site in a place it hasn't got vision of. That's rule 2.

`camera_pending` isn't an error. It means "I've started looking; ask me again." Because the AI decides again a moment later, the next call usually finds the camera in place and the order goes through. You'll see it written out explicitly in the co-op ally in Chapter 17, which stores the waiting order and retries it.

## Step 4: Read the build order

Back in `step_player`, after the cadence check, the AI sorts its own units into lists: workers, army, town halls, and a count of each unit type. That's the same first move your `think()` makes with `mine`. It sends idle workers to mine, then decides what to build. For the Meridian Guard, the opening looks like this:

```gdscript
	var needs_muster_hall := int(counts.get("muster_hall", 0)) == 0
	var needs_supply: bool = p.supply_cap < 200 and p.supply_cap - p.supply_used <= 4 and pending_supply == finished_supply
	if needs_supply or (needs_muster_hall and pending_supply == 0):
		_build(workers, "silo", base)
		return
	if needs_muster_hall:
		_build(workers, "muster_hall", base)
		return
	# ... (detectors when it has seen invisible enemies)
	if (strategy != "rush" or air_needed > 0 or tech_transition) and int(counts.get("aether_tap", 0)) == 0:
		_build(workers, "aether_tap", base)
		return
```

This is a build order written as a list of checks. Each one that applies tries to build something and then **returns**, ending this decision. The next check is only reached once the earlier ones are satisfied. So the opening is:

1. A **Provision Silo** if supply is nearly full and no Silo is already going up, or if there's no Muster Hall and no Silo at all. (A Muster Hall requires a finished Silo, so the first Silo always comes first.)
2. A **Muster Hall**, if there isn't one.
3. An **Aether Tap** to collect aether, unless the strategy is Rush.

Your Outpost `_build` worked the same way: a barracks first, then a depot whenever supply ran low. Starfall just has a longer list. This list is the Meridian Guard's; just above it, a Gnarl Brood or Aurelian Concord seat is sent off to its own list in the same file, built the same way.

`_build` itself checks the price before doing anything:

```gdscript
func _build(workers: Array, structure_type: String, base: Vector2, exact: bool = false) -> void:
	if workers.is_empty():
		return
	var def = RTSData.get_unit_def(structure_type)
	var p: Dictionary = SimEngine.players[workers[0].owner]
	if p.crystal < int(def.get("crystal_cost", 0)) or p.aether < int(def.get("aether_cost", 0)):
		return
```

If it can't afford the building yet, it returns without doing anything, and the `return` after `_build` in `step_player` means it doesn't spend the money on something else either. That's how the AI saves up: the decision just stops until the Silo is affordable. Then `_build` finds a free spot near the base that it can see, picks a worker that is idle or mining, and sends a `build_silo` order through `issue_order`.

Further down, a few targets depend on difficulty and strategy:

```gdscript
	var production_target = 3 if difficulty == "hard" or strategy == "rush" else 2
	if strategy == "siege":
		production_target = 1
	if int(counts.get("muster_hall", 0)) < production_target and p.crystal >= 150:
		_build(workers, "muster_hall", base)
	var worker_target = {"easy": 14, "normal": 20, "hard": 24}[difficulty]
	if strategy == "economy":
		worker_target += 8
```

Hard players and rushers run three Muster Halls at once; Siege runs one and saves for a Workshop and its Howitzers instead. Easy stops making Pioneers at 14; Economy keeps going much longer.

Finally, each idle Muster Hall trains a soldier:

```gdscript
			var unit_type = "breacher" if air_needed == 0 and strategy in ["economy", "balanced"] and army.size() % 3 == 2 and p.aether >= 25 else "rifleman"
			if p.crystal - expansion_reserve >= int(RTSData.get_unit_def(unit_type).crystal_cost):
				RTSCommanderAI.issue_order([u.tag], "train_" + unit_type)
```

Mostly Riflemen. On Economy and Balanced, every third soldier is a Breacher, the armored infantry you saw in the Muster Hall's list in Chapter 12, if there's aether to pay for it. The `expansion_reserve` is money set aside for a second Colony Hub, so that soldiers don't eat the savings.

## Step 5: Decide when to attack

`step_player` ends by calling `_attack`. The first lines decide *whether*:

```gdscript
func _attack(pid: int, army: Array, cfg: Dictionary, desperate: bool) -> void:
	var threshold = {"rush": 6, "balanced": 10, "siege": 12, "economy": 18}[str(cfg.get("strategy", "balanced"))]
	if cfg.get("difficulty", "normal") == "easy":
		threshold += 6
	if SimEngine.tick < int(cfg.get("counterattack_until", 0)):
		threshold = mini(threshold, 10)
	if army.size() < threshold and not desperate and not bool(cfg.get("attacking", false)):
		return
	cfg["attacking"] = true
	# ...
	var known := _known_enemy_buildings(pid)
```

This is your `WAVE_SIZE` with a table in place of one number. A rusher goes with six soldiers, like your Outpost enemy. An economic player waits for eighteen. Easy waits six more on top of that. Once it has attacked, `cfg["attacking"]` stays true, so the army keeps pushing even after losses. `desperate` is for a player who has lost every town hall and has nothing left to save for.

The last line in that excerpt is where *where* is decided, and it's where rule 2 comes in. `_known_enemy_buildings` asks the commander for `observed_enemy_buildings`:

```gdscript
func observed_enemy_buildings(pid: int) -> Array:
	var view := _view(pid)
	var live := {}
	for tag in view.buildings.keys():
		var point: Vector2 = view.buildings[tag].pos
		if view.contains(point, SimEngine.tick) and SimEngine.can_see_position(pid, point):
			view.buildings.erase(tag)
	for unit in SimEngine.units.values():
		if unit.owner == 0 or unit.owner == pid or not SimEngine.can_see_unit(pid, unit):
			continue
		if view.contains(unit.pos, SimEngine.tick) and unit.is_structure:
			view.buildings[unit.tag] = {"tag": unit.tag, "pos": unit.pos, "radius": unit.radius}
			live[unit.tag] = unit
	var result := live.values()
	for tag in view.buildings:
		if not live.has(tag):
			result.append(view.buildings[tag])
	return result
```

This is the AI's memory of your base. `view.buildings` holds every enemy building it has seen *on its screen*. The first loop forgets a remembered building only when the AI is looking straight at the spot and it's gone. The second loop adds buildings that are visible and on screen right now. Buildings it saw once and then lost sight of stay in the list, at the place it last saw them. That's what a player's memory of the fog is like: "their Muster Hall was over there."

If the list is empty, the soldiers don't head for your base, because the AI doesn't know where it is. They go to `_scout_position` instead, which starts like this:

```gdscript
	# Check plausible bases first, without reading which start the opponent got.
	var sites: Array = SimEngine.match_state.get("starts", []) + SimEngine.match_state.get("expansions", [])
	for site in sites:
		var pos := Vector2(site.x, site.y)
		# ...
		var seen: int = SimEngine.vision.last_seen_at(pid, pos)
		var distance := from.distance_squared_to(pos)
		if seen < best_seen or (seen == best_seen and distance < best_distance):
```

It goes to the starting position or expansion site it saw least recently, nearest first, the way a player sweeps the possible bases when they haven't scouted. Frontier Hunters has eight starting positions, so this can take a while. To shorten the search, the AI also sends one Pioneer to scout once it has twelve workers and the match is 40 seconds old.

## Step 6: Watch an opening in a lab

You could start a skirmish, set the game speed to 8×, and watch. It's more useful to let the simulation run with no window and print what the AI builds. That's the same approach as Chapter 11, with one difference: this time you're not checking a rule, you're watching behavior.

In [`games/robos-rts`](..), save this as `tests/ai_opening_lab.gd`:

```gdscript
extends SceneTree
## Watches the skirmish AI's opening with nobody playing against it.
## Usage: -- <easy|normal|hard> <rush|balanced|economy|siege>

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	await process_frame   # let the autoloads finish their _ready()
	var sim: Node = root.get_node("SimEngine")
	var args := OS.get_cmdline_user_args()
	var difficulty: String = args[0] if args.size() > 0 else "normal"
	var strategy: String = args[1] if args.size() > 1 else "balanced"
	sim.structure_construction_finished.connect(func(building):
		if building.owner == 2:
			print("%s  built %s" % [_clock(sim.sim_time), building.unit_type]))
	sim.start_skirmish("frontier-hunters", {"seed": 6, "difficulty": difficulty, "strategy": strategy})
	var plan: Dictionary = root.get_node("RTSCommanderAI").player_directives[2]
	while sim.sim_time < 300.0 and not plan.get("attacking", false):
		sim.step_ticks(64)
	var army := 0
	for unit in sim.units.values():
		if unit.owner == 2 and not unit.is_structure and not unit.is_worker:
			army += 1
	print("%s  attacking: %s, soldiers: %d" % [_clock(sim.sim_time), plan.get("attacking", false), army])
	quit()

func _clock(seconds: float) -> String:
	return "%d:%02d" % [int(seconds) / 60, int(seconds) % 60]
```

It starts the same skirmish the VERSUS menu starts, with a fixed seed so every run is the same. Seat 1 is yours, and nobody is playing it, so your Pioneers just mine. The lab listens for `structure_construction_finished`, a signal `SimEngine` emits whenever a building completes, and prints the AI's. Then it steps one second at a time until the AI decides to attack or five minutes pass.

Run it from [`games/robos-rts`](..):

```sh
godot --headless --script res://tests/ai_opening_lab.gd -- normal balanced
```

You'll see a line about the game's control service starting; Chapter 19 uses that, and you can ignore it here. Then the opening:

```
0:38  built silo
1:19  built aether_tap
1:53  built muster_hall
1:57  built muster_hall
2:52  built silo
3:45  built silo
4:31  attacking: true, soldiers: 10
```

Match it against the code from Step 4. The Silo comes first. The Aether Tap comes before any Muster Hall, because Balanced isn't Rush and the Tap check `return`s until it's built. Two Muster Halls follow, because Normal Balanced has a `production_target` of 2. More Silos appear as supply fills up. And at ten soldiers, Balanced's threshold, it attacks.

Five minutes of game time take a few seconds of real time, because nothing is drawn.

## A Hard Rush opening, minute by minute

![Diagram of the Hard Rush opening on Frontier Hunters: step_ai runs every 8 ticks and step_player decides every 64; the AI builds a Provision Silo, then Muster Halls, then trains Riflemen; with six soldiers it sends an attack_move order.](images/skirmish-ai-opening.png)

*The Hard Rush opening: a fast decision cadence, a short build order, and an attack as soon as six soldiers are ready.*

Now run the lab with `hard rush`:

```sh
godot --headless --script res://tests/ai_opening_lab.gd -- hard rush
```

```
0:38  built silo
1:47  built muster_hall
1:50  built muster_hall
1:50  built muster_hall
2:25  built silo
2:51  attacking: true, soldiers: 6
```

Here's how that game goes, with the code that causes each part.

**The first half-minute.** The AI starts like you do: a Colony Hub, twelve Pioneers already mining, and 50 crystal. It decides once a second, and each time, the first check in the build order says "no Muster Hall and no Silo: build a Silo." `_build` sees it can't afford the Silo yet and returns, and then `step_player` returns too. That second `return` matters: the lines that train Pioneers and soldiers come later in the function, so they're never reached. The AI doesn't spend a crystal on anything else. It's saving.

**0:38, the first Provision Silo.** As soon as there's enough crystal, a Pioneer walks out and builds the Silo, and it's finished at 0:38. While it was going up, the next check ("no Muster Hall") was already waiting for money, and stopping the turn the same way.

**1:47 to 1:50, three Muster Halls.** Rush skips the Aether Tap, so the next checks ask for Muster Halls, and Hard Rush wants three. They finish within three seconds of each other. A Normal Balanced AI gets its two Halls a few seconds later, because it paid for the Tap first.

**Then Riflemen.** With the build order satisfied, the decision finally reaches the training lines. Every idle Hall trains a Rifleman, and the Hub starts making Pioneers again. A second Silo finishes at 2:25 as supply starts to run out.

**2:51, the attack.** With six soldiers the rush threshold is reached and `cfg["attacking"]` becomes true. The lab stops here, but if you let it continue you'd see the army walk off toward the starting positions. It hasn't seen any of your buildings, so `observed_enemy_buildings` is empty and `_scout_position` sends it to look. Once one of its units spots your Colony Hub on its screen, the Hub goes into `view.buildings`, and the next decision turns the search into an attack.

Compare that with your Outpost enemy, which walked straight to your base on its first wave because `_enemy_building` read it off `sim.units`. Starfall's rusher is a little slower, and a lot fairer.

## When it goes wrong

**The AI does nothing at all.** Check that the seat has a directive. In the debugger, or with a `print` in your lab, look at `RTSCommanderAI.player_directives[2]`. It should say `"enabled": true` and `"mode": "skirmish"`. A test scenario you wrote yourself, like the fixtures in Chapter 11, has no AI unless the scenario asks for one. Also check that the seat still has a town hall: without one, `step_player` skips the build order and goes straight to a desperate attack.

**An order you added never seems to happen.** Look at what `RTSCommanderAI.issue_order` returns. If it's `{"ok": false, "camera_pending": true}`, the AI is looking, not failing. Your code has to try again on a later decision, as the build order does by simply running again. Calling `SimEngine.issue_command` directly would make the order work, but it would let the AI act off screen, which breaks rule 3. If `issue_order` returns `{"ok": false}` with no `camera_pending`, the target is hidden by fog or the units can't do that command.

**The army gathers at home and never leaves.** Count the soldiers against the threshold table in `_attack`, and remember that Easy adds six. An army that's stuck below the threshold is often short of supply: if every Silo is built and the AI still can't train, check whether its Pioneers are all busy, because `_build` needs an idle or mining worker.

**The army wanders around the map instead of attacking your base.** That's usually not a bug. It means the AI has never had one of your buildings on its screen, so it's searching. Open the match from **REPLAYS** and press **2** to follow seat 2's camera (press **0** to get your free camera back); you'll see the AI's screen sweep from site to site. If it really should have found you, check that `observed_enemy_buildings` is seeing your buildings when one of its units stands next to them.

## Try it yourself

1. **Give Outpost's enemy eyes.** Change your Chapter 8 `EnemyAI` so that it plays by rule 2. Add a dictionary, `known`, that maps a building's ID to the position where the AI last saw it. At the start of `think()`, add any enemy building that is within 10 units of one of the AI's own units, and forget a remembered building only when the AI can see its spot and the building is gone. In `_use_army`, attack the nearest remembered building; if there are none, walk to the mirror image of the AI's own base, where your base probably is.

   *Hint:* a helper `_can_see(point)` that loops over the AI's own units and checks `unit.pos.distance_to(point) <= 10.0` is all the "vision" you need. Make `_enemy_near` use it too, so the enemy can't react to soldiers it can't see. For a difficulty setting, replace `THINK_TICKS` with a per-AI `think_ticks` (60, 40 or 20) set in `_init`, and change the line in `sim.gd` that reads `EnemyAI.THINK_TICKS` to ask each AI for its own value. When I tried this against a player who did nothing, the Hard enemy's first wave left for the mirror point a little before three minutes, spotted the player's base on the way a few seconds later, and won soon after. The Easy one did the same about fifteen seconds later, because in a game this small, the slower thinking only matters a little. That's why Starfall also changes worker and army targets with difficulty.

2. **Compare the four strategies.** Run the lab with `normal economy` and `normal siege` and predict the output from Step 4 before you look. Economy should keep making Pioneers and wait for eighteen soldiers; Siege should build one Muster Hall and then a Workshop. Then change `300.0` in the lab to `480.0` and run `normal economy` again to see when it takes its second Colony Hub and when it finally attacks.

   *Hint:* the expansion only starts once the AI has 18 workers and the match is 90 seconds old, and it sets money aside for the Hub, which slows down its army.

## Recap

- Starfall's AI runs in `RTSCommanderAI.step_ai` every eighth tick. A **directive** per seat says whether the computer plays it. Skirmish seats go to `RTSSkirmishAI.step_player`, Starfall's version of your `think()`.
- **Difficulty** sets the cadence (one, two or four seconds between decisions), the worker target, the number of production buildings and the attack threshold. It never changes damage, income or starting resources.
- The AI has a **camera**, `RTSCommanderView`: a screen-sized rectangle that takes time to move. `issue_order` only selects and targets what's on it, and returns `camera_pending` while it looks.
- The **build order** is a list of checks in `step_player`, each of which builds something and returns.
- `_attack` waits for a strategy's threshold, then attacks the buildings it **remembers seeing**, or searches the likely bases if it has seen none.
- A headless lab that starts a seeded skirmish and prints events shows an opening in seconds.

The skirmish AI plays *against* you. In Chapter 17 you'll play a co-op mission with an AI *beside* you, defending the Lantern Temple from scripted waves, and you'll see that the ally and the waves are built from the same directives and orders you just read.
