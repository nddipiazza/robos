# Chapter 19 — End-to-end tests with small maps

In Chapter 11 you learned to pin down a rule with a tiny fixture scenario and a headless GDScript test. That kind of test talks to the simulation directly: it loads units, calls `SimEngine.issue_command`, advances ticks and checks numbers. It is fast and precise, and it can't see the part of the game the player touches.

Think about Rifleman Surge from Chapter 13. A headless test can prove that a `surge` command costs 10 HP and makes the Rifleman faster. It can't prove that a player who clicks a Rifleman and presses **T** gets that result. Between the key and the command sit the selection code, the command card, the hotkey table and the HUD. Any of them can break while the simulation stays perfect. A renamed hotkey, a button that no longer forwards its click, or a selection that silently picks the wrong unit would all pass a headless test.

This chapter closes that gap. You'll drive Starfall from outside the game, the way a player does: click a unit on the screen, press a key, watch what happens. You'll still keep the two things that made Chapter 11's tests reliable, a tiny map and a clock you control.

## What you'll build

- A conversation with a running copy of Starfall over HTTP: load a two-unit map, give an order, advance the clock, read the state back.
- A short Python script that does the same through Starfall's bot SDK, and then clicks a Rifleman and presses **T** with real input events.
- An end-to-end test written in Gherkin, the plain-English test language, that checks Surge's health cost, speed boost, fire rate and its effect on a squad fight.
- Screenshots and JSON snapshots at chosen moments, so a failed test shows you what the game looked like.

## The idea in plain words

An **end-to-end test** exercises the whole path a real action takes, from the player's input to the final state of the match. For an RTS that path is long, and three choices keep such a test small and trustworthy.

1. **A tiny map written inside the test.** The test describes its own battlefield: a few Riflemen on an empty field, nothing else. You already did this with fixture scenarios in Chapter 11. Nothing from a full match (workers, an AI opponent, decorations) can wander in and change the outcome.
2. **A paused clock that the test advances.** The map starts paused. The test does its clicking and key-pressing while no time passes, then says "advance 192 ticks". At Starfall's 64 ticks per second that is exactly three seconds of game time, whether the computer is fast or slow. This is the same fixed-step clock you built for Outpost in Chapter 5, now driven from outside.
3. **Real input, not shortcuts.** The test doesn't call `issue_command`. It sends a mouse click at a screen position and a key press, and Godot routes those events through the same handlers a real mouse and keyboard use.

After acting and advancing, the test **observes**: it asks the game for a snapshot of every unit's health, position and timers, and checks the numbers. When it wants evidence, it also **captures** a screenshot. That gives every end-to-end test the same rhythm: set up, act, advance, observe.

All of this needs a way for a program outside Godot to talk to the running game. That's the first thing to look at.

## Set up Python

Install [Python 3.10 or later](https://www.python.org/downloads/). Create a virtual environment under `~/godot-projects` so it sits outside the Godot project.

**macOS or Linux**

```sh
python3 -m venv "$HOME/godot-projects/starfall-venv"
. "$HOME/godot-projects/starfall-venv/bin/activate"
```

**Windows (PowerShell)**

```powershell
py -3 -m venv "$HOME/godot-projects/starfall-venv"
& "$HOME/godot-projects/starfall-venv/Scripts/Activate.ps1"
```

After activating it, use the same command on every platform.

```sh
python -m pip install behave
```

Behave is the test runner you’ll use in Step 4. The prompts and scripts below use `python` from the virtual environment. Activate it again in a new terminal.

## Step 1: Talk to a running game

Starfall has an autoload called `GameControlServer` (in [`scripts/GameControlServer.gd`](../scripts/GameControlServer.gd)). Autoloads are the always-present nodes from Chapter 2, and `SimEngine` is another one. When the game starts, this one opens a small web server on your own machine, at `http://127.0.0.1:18095`. Programs on your computer send it short JSON requests and get JSON back. Chapter 9 called this "the bot API": it is how test scripts and bots play the game.

From [`games/robos-rts`](..), start Starfall without a window. On a fresh checkout, import the project first with `godot --headless --editor --import --path .`.

```sh
godot --headless --path . -- --skip-title
```

`--headless` you know from Chapter 5. `--path .` tells Godot which project to run. Everything after the lone `--` is passed to the game itself, and `--skip-title` makes Starfall skip its title screen. Among the startup lines you should see:

```text
[GameControlServer] RTS control service listening on http://127.0.0.1:18095
```

Leave the game running and open a second terminal. Activate the virtual environment and enter `python` to open its interactive prompt. Define this helper and enter a blank line after the function body. Then read `/health`.

```python
import json
from urllib.request import Request, urlopen

def request(path, data=None):
    body = None if data is None else json.dumps(data).encode("utf-8")
    req = Request("http://127.0.0.1:18095" + path, data=body,
                  headers={"Content-Type": "application/json"})
    with urlopen(req) as response:
        return json.load(response)

request("/health")
```

You'll get back a handful of fields. The interesting ones are `"tick": 0`, the name of the default scenario, and `"rts_mode": "backend"`.

**Backend mode** is what Starfall calls a run with no screen. In backend mode the simulation never advances by itself, not even by one tick. Time only moves when someone asks for it. That's exactly what a test wants.

### Load a tiny map

The `/scenario` endpoint accepts the same fields as the files in [`scenarios/`](../scenarios/). Pass a dictionary to send it as JSON.

```python
request("/scenario", {
    "name": "Two Riflemen", "paused": True, "decor": False,
    "map": {"width": 64, "height": 40},
    "units": [
        {"id": "left",  "type": "rifleman", "owner": 1, "x": 10, "y": 16},
        {"id": "right", "type": "rifleman", "owner": 1, "x": 10, "y": 24},
    ],
})
```

The reply includes `"ok": True`, `"scenario": "Two Riflemen"`, and `"unit_count": 2`. A few fields deserve a word:

- `"paused": true` starts the match paused. In backend mode it changes nothing, but you'll need it once there is a screen.
- `"decor": false` leaves out the rocks and plants Starfall normally scatters over a map. A test map should hold only what the test needs.
- `"id"` is a name you choose for the unit. Starfall still gives each unit a **tag**, the integer ID you met in Chapter 9, but the `id` lets a test say `"left"` instead of guessing a number.

### Read the state

`/observation` returns a snapshot of the match: the tick, the players, recent events and a list of units. Pick out the fields you care about:

```python
[(u["id"], u["tag"], u["hp"], u["pos"]["x"], u["pos"]["y"])
 for u in request("/observation")["units"]]
```

```text
[('left', 1001, 45, 10, 16), ('right', 1002, 45, 10, 24)]
```

Tags start at 1001, as Chapter 9 told you. Both Riflemen have their full 45 HP.

### Give an order and advance the clock

`/action` is the simulation's front door: it hands a command to `SimEngine.issue_command`, the same function the player's right-click reaches. Send the left Rifleman east, then advance one second of game time with `/step`:

```python
request("/action", {"command": "move", "tags": [1001], "x": 40, "y": 16})
obs = request("/step", {"count": 64})
obs["tick"]
[(u["id"], u["hp"], u["pos"]["x"]) for u in obs["units"]]
```

The action reply says `"accepted": 1`. After the step, the tick is 64, the left Rifleman stands at x = 17.2 and the right one hasn't moved. A Rifleman's speed is 7.2 map units per second, so after exactly one second it has gone exactly 7.2. The numbers come out the same on every run and every computer, because the clock only moves when you say so.

You have just written a test by hand: set up, act, advance, observe. You can stop the headless game with Ctrl+C in its terminal.

## Step 2: Use the Starfall Python SDK

You’ve seen which routes the server exposes. Starfall’s [`robos_rts_bot_sdk.py`](../robos_rts_bot_sdk.py) wraps them in methods such as `load_scenario`, `get_observation`, `command` and `step`. Leave the interactive Python prompt with `exit()` before running a script.

Start the headless game again as in Step 1. Save this as `surge_by_hand.py` in [`games/robos-rts`](..), next to the SDK:

```python
from robos_rts_bot_sdk import RTSClient

client = RTSClient()  # http://127.0.0.1:18095
client.load_scenario({
    "name": "Surge by hand", "paused": True, "decor": False,
    "map": {"width": 64, "height": 40},
    "units": [{"id": "surge", "type": "rifleman", "owner": 1, "x": 10, "y": 20}],
})

def find(name):
    return next(u for u in client.get_observation()["units"] if u["id"] == name)

unit = find("surge")
print("start:", unit["hp"], "HP")
client.step(64)
print("1 s later, tick", client.get_observation()["tick"])
```

Run it with `python surge_by_hand.py`. It prints 45 HP and tick 64. This is a bot in its simplest form: a loop of observe, act, step would play a whole match. The SDK even has a starting point for that, `RTSBotBase`, with helpers like `my_units` and `enemy_units`. You won't need it in this chapter; tests only ever play a few moves.

## Step 3: Press the real key

So far the script has only used the simulation's front door. Now let it act like a player. Replace the last two lines of `surge_by_hand.py` with:

```python
x, y = client.project((unit["pos"]["x"], unit["pos"]["y"], 1.15))[0]
client.mouse(x, y)                  # left button down
client.mouse(x, y, pressed=False)   # and up: a click
client.key("T")
client.key("T", pressed=False)

unit = find("surge")
print("after T:", unit["hp"], "HP,", unit["surge_timer"], "s of Surge")
client.step(192)
unit = find("surge")
print("3 s later:", unit["hp"], "HP,", unit["surge_timer"], "s of Surge")
```

Run it again:

```text
after T: 35 HP, 11 s of Surge
3 s later: 35 HP, 8 s of Surge
```

Three new calls did the work.

1. `project` turns a map position into a screen pixel. It is the reverse of the camera ray you built in Chapter 3: that one went from a click to the ground, this one goes from the ground to where the camera draws it. The third number, 1.15, is a height above the ground, roughly a Rifleman's chest, so the click lands on the body and not on its feet.
2. `mouse` sends a mouse-button event at that pixel. A click is a press followed by a release, just as Godot sees it from a real mouse.
3. `key` sends a key event. Again: press, then release.

Nothing in the script mentions Surge. The click selected the Rifleman because Starfall's selection code found a unit under the cursor. The **T** started Surge because the Rifleman's command card maps **T** to the Surge Injector. If someone moved Surge to a different key tomorrow, this script would print 45 HP and 0 seconds, and you'd know.

### Where the events go

Mouse and key requests arrive at the control server's `/input` endpoint. It hands them to the battle scene's `inject_input` function in [`scripts/RTSMain.gd`](../scripts/RTSMain.gd):

```gdscript
# Synthetic input for scripted demos and UI tests: goes through the same handlers as real input.
func inject_input(d: Dictionary) -> void:
	var event := GameInput.from_request(d)
	if not event:
		return
	if DisplayServer.get_name() == "headless":
		_input(event)
		_unhandled_input(event)
	else:
		get_viewport().push_input(event)
```

`GameInput.from_request` builds a genuine Godot `InputEventMouseButton` or `InputEventKey` from the JSON. With a window, `push_input` feeds it to the viewport exactly as the operating system would, so the HUD gets first chance to consume a click and the rest falls through to `_unhandled_input`. Without a window there is no viewport input to push through, so the handlers are called directly. Either way, the event reaches the same `_unhandled_input` you stopped in with the debugger in Chapter 10. A left click there becomes a selection. A key goes on to `_handle_hotkey`, which looks for a command card button with that key and issues its command, much as your Outpost buttons and keys both went through `_use_hotkey`.

So the test enters at the top, where the player does, and everything below runs unchanged. In Outpost terms: your `_unhandled_input` turned clicks into selection and orders, and your simulation only ever saw commands. A test that injects input exercises all of that, not just the simulation.

### When a command is refused

Try one more thing. Give the Rifleman `"hp": 10` in the scenario (a scenario unit can start with less than full health) and run the script again. This time the Rifleman stays at 10 HP with 0 seconds of Surge, and asking the HUD for its state with `client.ui()["state"]["messages"]` shows `['Not enough health.']`. Surge costs 10 HP, and Starfall refuses it when a unit can't afford to pay and survive. Sending the same command through `client.command("surge", tags=[1001])` gives `accepted: 0`. Input and front door agree, which is what you want.

## Step 4: Write the test in Gherkin

A Python script that prints numbers is a good experiment and a poor test. Nobody re-reads the output, and it says nothing about what it's checking or why. Starfall's end-to-end tests are written in **Gherkin**, a plain-English format from the Cucumber testing tool, and run by **Behave**, the Python tool you just installed.

A Gherkin file is called a **feature**. It holds one or more **scenarios**, and each scenario is a list of steps starting with `Given` (the setup), `When` (the actions) and `Then` (the checks). `And` continues whichever came before. Here is the start of Starfall's Surge feature, in [`tests/e2e/features/ui/56_rifleman_surge.feature`](../tests/e2e/features/ui/56_rifleman_surge.feature):

```gherkin
@rifleman_surge
Feature: The Rifleman's Surge Injector trades health for a temporary speed boost
  Scenario: One Rifleman activates Surge and outruns an unboosted Rifleman
    Given the game view is ready for control group input
    And an RTS test scenario
      """
      {
        "name": "Surge Injector - movement",
        "seed": 42, "paused": true, "decor": false,
        "map": {"width": 88, "height": 56},
        "units": [
          {"id": "control", "type": "rifleman", "owner": 1, "x": 24, "y": 23},
          {"id": "surge", "type": "rifleman", "owner": 1, "x": 24, "y": 33}
        ]
      }
      """
    When the commander clicks unit "surge"
    And the commander frames (40, 28) at zoom height 38
    Then "surge" has 45 HP and 0 seconds of Surge
    And the Surge checkpoint "ready" is captured
    When the commander presses "T"
    Then "surge" has 35 HP and 11 seconds of Surge
    And "control" has 45 HP and 0 seconds of Surge
```

Read it aloud and you know what it tests. The map is the same kind you sent to the control server: two Riflemen, one called `control` that will never use Surge and one called `surge` that will. The block between the triple quotes is a **doc string**, a chunk of text handed to the step above it. The `seed` field fixes the random number generator, as you did for Outpost in Chapter 5.

Each line is matched to a Python function, a **step definition**, in [`tests/e2e/steps/`](../tests/e2e/steps/). The match is made by a decorator with a pattern. This is the step that loads the doc string, from [`rts_steps.py`](../tests/e2e/steps/rts_steps.py):

```python
@given("an RTS test scenario")
def step_load_inline_scenario(context) -> None:
    context.inline_scenario = json.loads(context.text)
    step_reload_inline_scenario(context)
```

`context.text` is the doc string, and the loader it calls ends in `context.client.load_scenario(...)`, the same SDK call your script made. `context` is Behave's bag of shared values for one scenario; Starfall's setup code puts an `RTSClient` in it as `context.client`.

Words in braces in a pattern become arguments. This is the step behind `When the commander clicks unit "surge"`, from [`control_group_steps.py`](../tests/e2e/steps/control_group_steps.py):

```python
@when('the commander clicks unit "{name}"')
def click_unit(context, name):
    unit = next(u for u in context.client.get_observation()["units"] if u["id"] == name)
    if context.rts_mode != "backend" and not context.live_headless:
        context.client.focus_camera(35, 28, 40)
    x, y = context.client.project((unit["pos"]["x"], unit["pos"]["y"], 1.15))[0]
    context.client.mouse(x, y)
    context.client.mouse(x, y, pressed=False)
    _assert_state(context, lambda s: s["selected"] == [unit["tag"]], f"Click selects {name}")
```

That is your Step 3 script with two additions. It first moves the camera to a known spot, so the unit is on screen when it projects. And it doesn't trust the click: it waits until the HUD reports that exactly this unit is selected, and fails right there if it never is. A test that fails at "click selects surge" is far easier to fix than one that fails three steps later at "surge has 35 HP".

`the commander presses "T"` is the same idea for keys: press, release. `frames (40, 28) at zoom height 38` moves the camera so both Riflemen are in the picture for the screenshots. `the game view is ready for control group input` makes sure the battle screen is showing. Another feature may have left the Map Editor from Chapter 15 open, and this step quietly loads a map and starts a paused playtest if so.

### Who starts the game?

You started Godot by hand in Steps 1 to 3. In a Behave run you don't have to. [`tests/e2e/environment.py`](../tests/e2e/environment.py) holds Behave's setup and cleanup **hooks**, functions it calls before and after the run and each scenario. Before the run it:

1. finds Godot through the `GODOT_BIN` environment variable,
2. picks a free port, so a test run never collides with a game you have open on 18095,
3. starts the game with `--skip-title`, adding `--headless` in backend mode,
4. waits up to 15 seconds for `/health` to answer, and
5. puts a connected `RTSClient` in `context.client`.

After each scenario it saves the final observation as JSON in `tests/e2e/reports/`. After the run it closes the game and reads the game's log, `tests/e2e/reports/engine.log`. If the log contains a script error, the whole run fails, even if every step passed. A test that "passes" while the game prints errors is not a pass.

## Step 5: Check the effects, not the label

`"surge" has 35 HP and 11 seconds of Surge` proves the ability started. It doesn't prove the ability does anything. A buff that shows a timer and changes nothing would pass that line. So the feature goes on to check what Surge is for: moving and shooting faster.

### Faster movement

The rest of the movement scenario sends both Riflemen east with right-clicks and lets three seconds pass:

```gherkin
    When the commander clicks unit "control"
    And the commander frames (40, 28) at zoom height 38
    And the commander right-clicks terrain at (65, 23)
    And the commander clicks unit "surge"
    And the commander frames (40, 28) at zoom height 38
    And the commander right-clicks terrain at (65, 33)
    And the simulation advances 192 ticks
    Then "surge" has 35 HP and 8 seconds of Surge
    And "surge" has traveled 1.50 times as far east as "control" from x 24
```

Both clicks happen while the clock is paused, so both Riflemen start moving on the same tick. After 192 ticks the control Rifleman has gone 21.6 map units (three seconds at 7.2) and the Surge Rifleman 32.4. The check compares the two distances rather than testing exact positions:

```python
@then('"{boosted}" has traveled {ratio:f} times as far east as "{control}" from x {start:d}')
def compare_movement(context, boosted, control, ratio, start):
    boosted_dx = find_unit(context, boosted)["pos"]["x"] - start
    control_dx = find_unit(context, control)["pos"]["x"] - start
    assert control_dx > 0, f"{control} did not move east"
    assert abs(boosted_dx / control_dx - ratio) <= 0.05, (boosted_dx, control_dx)
```

Comparing against a control unit makes the test about Surge alone. If someone later makes all Riflemen faster, both distances grow and the ratio stays 1.5. The test only fails when Surge stops being a 50% boost. The first assertion guards against a silly pass: if neither unit moved, the ratio would be meaningless.

![Four screenshots of the movement test. Ready: two Riflemen at the west edge with full health. Activated: the lower one at 35 HP with Surge. Moving: the lower Rifleman far ahead of the upper one. Expired: Surge gone, health still 35.](images/e2e-rifleman-surge-movement.png)

*The movement test's checkpoints: before Surge, just after T, three seconds into the race, and the tick Surge runs out.*

The scenario ends by walking the timer to its end. Surge lasts 11 seconds, which is 704 ticks. After 703 ticks a sliver of 1/64 second is left, and the observation (which rounds timers to two decimals) reports `0.02`. One more tick and it reads 0, with health still at 35: Surge doesn't refund its cost. Checking the last tick on both sides of the boundary is how you catch an ability that lasts one tick too long or too short.

### Faster shooting

The second scenario puts each Rifleman five map units from an enemy Provision Silo, a supply building that never shoots back, and gives only one of them Surge. To compare fire rates the test needs to know when each shot happened. The observation has a list called `recent_events`, and every shot appears there as a `weapon_fire` event with the attacker's tag, the target's tag and the tick:

```python
def shot_ticks(observation, attacker, target):
    return [
        event["tick"]
        for event in observation["recent_events"]
        if event["type"] == "weapon_fire"
        and event["attacker_tag"] == attacker
        and event["target_tag"] == target
    ]
```

Over 192 ticks the control Rifleman fires at ticks 5, 49, 93, 137 and 181: one shot every 44 ticks. The Surge Rifleman fires at 4, 34, 64, 94, 124, 154 and 184: one every 30. The step takes the median gap between consecutive shots for each and requires the ratio to be 1.5, give or take 0.10 (44 ÷ 30 is about 1.47, since shots land on whole ticks). It deliberately ignores the first shot, which depends on how long the unit took to aim, and looks only at the steady rhythm afterward.

![The firing test: two Riflemen each shooting at a Provision Silo, beside a timeline of their shots. The boosted Rifleman's shots are closer together.](images/e2e-rifleman-surge-firing.png)

*Shot times from the firing test. Seven shots against five in the same three seconds.*

### A fight that Surge should win

The last scenario asks the question a player cares about: does Surge win fights? Four blue Riflemen face four red ones, ten map units apart. The test presses **F2**, Starfall's "select all army" key, checks that exactly the four blue units are selected, presses **T** once, and confirms each blue Rifleman is now at 35 HP with Surge while every red one is at 45 without it. Then it lets the units fight on their own, with no orders at all; automatic targeting from Chapter 8 does the rest.

At tick 95 every unit is still alive, blue at 17 HP and red at 21. Blue started 10 HP behind and is now only 4 behind. By tick 256 all four blue Riflemen are standing at 5 HP each and red has none left. The test asserts the outcome, not the exact numbers: player 1 has at least one Rifleman and player 2 has none.

![Three screenshots of the squad fight: both lines full at the start, both wounded at tick 95, only the blue line standing at tick 256.](images/e2e-rifleman-surge-squad.png)

*Four Surged Riflemen against four without it. Paying 10 HP each still wins the fight.*

This kind of outcome test catches the subtle breakage. If Surge's fire-rate bonus were lost, the HUD would still show the timer and the health would still drop. Only the fight would turn out differently.

## Step 6: Capture what happened

When a test fails on a numbers check, the assertion message tells you what was wrong but not what the game looked like. So the Surge feature takes **checkpoints**: at a few chosen moments it saves a screenshot and a JSON file side by side. The step, from [`rifleman_surge_steps.py`](../tests/e2e/steps/rifleman_surge_steps.py), shortened:

```python
@then('the Surge checkpoint "{checkpoint}" is captured')
def capture_surge_checkpoint(context, checkpoint):
    output = context.reports_dir / "rifleman-surge"
    output.mkdir(exist_ok=True)
    ui = context.client.ui(banner=0, clear_messages=True, hover=[1450, 820])
    assert ui["ok"], ui
    observation = context.client.get_observation()
    proof = {"tick": observation["tick"], "units": {...}, "weapon_fire": [...]}
    screenshot = context.client.screenshot(str(output / f"{checkpoint}.png"))
    assert screenshot["ok"], screenshot
    (output / f"{checkpoint}.json").write_text(json.dumps(proof, indent=2) + "\n", encoding="utf-8")
```

Before the shot it tidies the screen: it hides the banner, clears HUD messages and parks the mouse over the HUD so the unit panel shows its details. The JSON holds the tick and each unit's tag, health, position and Surge timer. Together the two files tell you what the screen showed and why. In the "moving" checkpoint, for example, the selected unit's panel reads "Moving · Surge 8s" and a speed of 10.8, which is 7.2 × 1.5.

Notice where the checkpoints sit in the feature: right after the action they document, before the checks that follow. If a later step fails, Behave skips the rest of the scenario, but the picture of the moment before the failure is already on disk.

## Run the feature

A screenshot needs a screen. In backend mode Godot runs with no renderer, so there is no camera to frame and nothing to capture. Starfall's UI features therefore run in **human mode**: the game opens a real window and draws every frame, but the clock is still paused and only moves on `/step`. The mode comes from the `RTS_MODE` environment variable.

If you have opened the Starfall project in the Godot editor before, its assets are already imported. On a fresh clone, import them once from [`games/robos-rts`](..):

```sh
godot --headless --editor --import --path .
```

With the virtual environment active, choose your shell and run the feature from [`games/robos-rts`](..). Use the `GODOT_BIN` setting from [the terminal setup](00-before-you-start.md#make-godot-available-in-your-terminal).

**macOS or Linux**

```sh
RTS_MODE=human python -m behave tests/e2e/features/ui/56_rifleman_surge.feature
```

**Windows (PowerShell)**

```powershell
$env:RTS_MODE = "human"
python -m behave tests/e2e/features/ui/56_rifleman_surge.feature
```

A Starfall window appears and the three scenarios play out in a few jerky jumps, one per `/step`. Behave prints each step in green as it passes and ends with `3 scenarios passed`. The checkpoint pictures and JSON files are in `tests/e2e/reports/rifleman-surge/`.

To run a single scenario, add `-n` and part of its name, for example `-n "squad"`.

Not every feature needs a window. The ones in [`tests/e2e/features/engine/`](../tests/e2e/features/engine/) give orders through `/action` instead of clicks, so they run in backend mode, with no window and no waiting:

```sh
python -X utf8 run_cucumber_tests.py --backend -n "stutter-step kiting"
```

That scenario plays a fight of more than 500 ticks and finishes in under a second. The repository also has a runner script, [`run_cucumber_tests.py`](../run_cucumber_tests.py), which runs the whole `engine` folder in backend mode and is what you'd use before sharing a change. Use backend features for rules and human-mode features for anything the player touches.

### Case study: cancel a production attachment

![Three rendered attachment test checkpoints: an unfinished module after X, a clear pad after Escape, and a completed replacement.](images/e2e-attachment-cancellation.png)

The failed run pressed **X** on an unfinished module. The HUD showed **Esc** as its cancel shortcut, and the foundation stayed in place. The corrected test used **Escape**. The pad cleared and the resource counter rose from 150 crystal and 75 aether to 187 and 93. The fixture then completed a replacement on the same pad.

Follow the [input, refund and rebuild trace](18-e2e-testing-with-rifleman-surge.md#debug-a-failing-test-from-its-screenshot) to see how capturing right after the failed input distinguishes a stale test shortcut from a simulation refund problem.

## When it goes wrong

**Every UI scenario fails at "the commander frames … at zoom height".** You're in backend mode, where there is no camera. Set `RTS_MODE` to `human` using the command for your shell above, and check that the window actually opens.

**The run stops before the first step, saying Godot didn't answer.** The hooks couldn't start the game or reach `/health` within 15 seconds. Check that `GODOT_BIN` points at a real file, and that the project has been imported. Then open `tests/e2e/reports/engine.log`: Godot's own startup errors end up there.

**The click selects the unit, but after T the Rifleman still has 45 HP.** Something between the key and the command broke, so look at the screenshot first, then the code. Is the command card showing the button you think, with the key you pressed? This happens for real: a Starfall test once pressed **X** to cancel a building under construction, after the game had moved that command to **Escape**. Every number in the test's JSON said "still not cancelled", and one look at the screenshot showed the button labelled **Esc**. If the key is right, ask the HUD for `messages`: a refusal like "Not enough health." comes from `surge_block_reason` in [`SimEngine.gd`](../scripts/engine/SimEngine.gd), the function that decides whether a unit may use Surge right now.

**The firing check finds fewer shots than it should.** `recent_events` holds only the last 15 events. The firing scenario produces 12 shots in three seconds and fits. If you lengthen it, older shots fall out of the list before you read them. Advance in shorter steps and collect the events after each one.

## Try it yourself

1. **Break the binding.** In the movement scenario, change `When the commander presses "T"` to press `"G"`. Run it and read where it fails and what the message says. Look at the "activated" checkpoint picture. Change it back.
   *Hint:* it fails at the very next check, `"surge" has 35 HP and 11 seconds of Surge`, and Behave prints the unit's actual record. The screenshot shows a Rifleman at full health with no Surge.

2. **Test a refusal.** Add a fourth scenario to the feature: one Rifleman with `"hp": 10`, clicked, then **T**. It should end with `"weak" has 10 HP and 0 seconds of Surge`. Then, on a scratch Git branch, open `_attack_speed_multiplier` in [`SimEngine.gd`](../scripts/engine/SimEngine.gd), change its `1.5` to `1.0`, and run the whole feature. Which scenarios fail, and which still pass? Put the 1.5 back when you're done.
   *Hint:* scenario units accept an `hp` field. The step `"{name}" has {hp} HP and {seconds} seconds of Surge` already exists, so you only write Gherkin. For the experiment, the movement scenario should keep passing, because movement speed has its own multiplier. Watch what the squad fight does.

## Recap

- The control server, [`GameControlServer.gd`](../scripts/GameControlServer.gd), lets a program outside Godot load a scenario (`/scenario`), give orders (`/action`), press keys and click (`/input`), advance the clock (`/step`) and read the match (`/observation`).
- [`robos_rts_bot_sdk.py`](../robos_rts_bot_sdk.py) wraps those endpoints for Python. A bot and a test use the same calls.
- `/input` builds real Godot input events and sends them through the same handlers as the mouse and keyboard, so a test can prove the player's path and not only the simulation's rules.
- A good end-to-end test uses a tiny map written in the test, a paused clock it advances itself, and checks against a control unit rather than exact positions.
- Gherkin features describe each test in plain English. Behave matches each line to a Python step function and starts the game for you.
- Backend mode is fast and has no screen, and its clock never moves by itself. Human mode draws a window for clicks and screenshots. The test's map starts paused, so there too the clock only moves on `/step`.

Every test in this chapter stopped time to look around. Real players don't get that luxury: the game runs on the frame clock, the renderer draws sixty frames a second, and the simulation has to keep up. In the next chapter you'll let the clock run, test a match the way it is actually played, and measure where each frame's time goes.
