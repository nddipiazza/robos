# Chapter 20 — Test on the live clock and measure performance

Every test in Chapter 19 stopped time. The map started paused, the test clicked and pressed keys while nothing moved, and then it said "advance 192 ticks". That made the tests exact, and it also hid a whole class of problems. While a player is at the keyboard, nobody stops the clock. Godot draws a frame, the simulation catches up on the ticks it owes, the HUD redraws, and all of that has to fit before the next frame is due. If it doesn't, the game stutters, the mouse lags, and at fast-forward the match quietly runs slower than the player asked.

This chapter lets the clock run. First you'll measure: how long a frame takes, how much of it the simulation uses, and what changes when the match speeds up or the armies grow. Then you'll run end-to-end tests that never call `/step` at all, where a full match against the built-in AI plays out on the live clock, and you'll record one of them as a captioned video.

## What you'll build

- A short Python script that runs a real match at 1×, 4× and 8× speed and prints how long frames take and how much of that time is simulation.
- A reading of Starfall's frame budget: what the game does when a tick costs too much.
- A run of Starfall's live-clock tests, including a whole match against the AI that no test ever steps.
- A recorded walkthrough: a video with captions at each milestone of the match.

## The idea in plain words

There are two ways to move time in Starfall, and you've now seen both.

The **stepped clock** is the one from Chapter 19. A test or a bot sends `/step`, and exactly that many ticks run, no matter how long they take. Nothing else moves time. This is perfect for checking rules and terrible for checking feel, because a stepped game never has to hurry.

The **live clock** is the one you built for Outpost in Chapter 5. Godot calls `_process` once per frame with `delta`, the real time since the last frame. The simulation adds `delta` to its accumulator and runs as many whole ticks as fit. Every frame, that simulation work shares the frame with everything else: moving the 3D models to where the units are, redrawing the HUD and minimap, and the renderer drawing the scene.

On a 60 Hz monitor a frame is due every 16.7 milliseconds. That is the **frame budget**. If everything fits, the player sees smooth motion. If one frame takes 50 ms, they see a hitch. If most frames take 35 ms, the game runs at under 30 frames a second and feels sluggish, even though every tick is still correct.

So performance in an RTS comes down to two numbers per frame:

- **Frame time:** how long the whole frame took. This is what the player feels.
- **Simulation time:** how much of that frame went to running ticks. This is what your game logic costs.

If the frame is slow and the simulation is cheap, the time is going to drawing. If the simulation takes most of the frame, the game logic is the problem, and no graphics setting will fix it.

One frame tells you little, so games are measured over many frames, and the results are given as **percentiles**. The **p50** (the median) is the typical frame: half the frames were faster. The **p95** is a bad-but-common frame: only one frame in twenty was slower. A game with a p50 of 17 ms and a p95 of 18 ms feels smooth. A game with a p50 of 17 ms and a p95 of 60 ms stutters, though the typical frame looks fine. The **max** is the single worst frame, which is often something one-off like loading a map.

Fast-forward changes the arithmetic. At 8× speed, the simulation owes eight times as many ticks per second of real time. Starfall ticks 64 times a game second (Chapter 9), so at 8× it has to run 512 ticks every real second, about eight or nine per frame. If ticks are cheap, that fits. If the armies are big and each tick is slow, it can't, and something has to give.

## Step 1: Let the clock run

From [`games/robos-rts`](..), start Starfall with a window this time. Leave out `--headless`:

```sh
godot --path . -- --skip-title
```

A Starfall window opens on the default skirmish, and the match is already playing. Without `--headless`, Starfall runs in **human mode**, the same mode Chapter 19 used for its UI tests. Those tests didn't see the clock move because their tiny maps said `"paused": true`. This map doesn't.

In a second terminal, activate the Python environment from Chapter 19 and open an interactive `python` prompt. Define the same `request()` helper from [Talk to a running game](19-end-to-end-tests-with-small-maps.md#step-1-talk-to-a-running-game). Then ask for the tick twice, a second apart.

```python
import time

print(request("/health")["tick"])
time.sleep(1)
print(request("/health")["tick"])
```

Once the map has loaded and play is running, the second number is about 64 higher than the first. Nobody sent `/step`; the frame loop moved time on its own.

Start a fresh match with a fixed seed, so you and the book are measuring the same game. Use the same Python prompt.

```python
request("/match", {"difficulty": "normal", "strategy": "balanced", "seed": 42})
```

`/match` starts a skirmish on Frontier Hunters against the built-in AI from Chapter 16. The window switches to it and play begins right away.

The clock is controlled with `/playback`. It takes two fields, `paused` and `speed`:

```python
request("/playback", {"paused": True, "speed": 1})    # freeze
request("/playback", {"paused": False, "speed": 4})   # run at 4×
request("/playback", {"paused": False, "speed": 1})   # resume normal speed
```

Watch the window as you send each one. At 4× the workers dart back and forth to the crystals. Speeds from 1 to 8 are allowed. Ask for 9 and you get `"ok": False` with the message "Playback speed must be between 1 and 8".

`/playback` is different from `/step` in an important way. `/step` runs ticks right now, inside the request. `/playback` only changes two settings that the frame loop reads; the ticks happen later, frame by frame, at whatever pace the frame loop can manage.

## Step 2: Read `/performance`

The control server keeps a record of the last 600 frames, about ten seconds at 60 frames a second. Ask for it:

```python
perf = request("/performance")
perf["frame"]
perf["simulation"]
```

Each of the two dictionaries includes these fields: `count`, `p50_ms`, `p95_ms`, `p99_ms` and `max_ms`. On my machine, a few seconds into the match, the frame line read about 16.7 for p50 and 18 for p95, and the simulation line read about 0.9 and 1.6. The frames arrive every 16.7 ms because the window waits for the monitor's refresh, and the simulation uses only about a millisecond of each one. There's a lot of room.

The `max_ms` for frames may be huge, a second or more. That's the frame in which the new map was built. To measure play, not loading, clear the record first and wait:

```python
_ = request("/performance", {"reset": True})
time.sleep(5)
perf = request("/performance")
{key: perf[key] for key in ("fps", "units", "sync_ms", "hud_ms", "backlog_seconds")}
```

A POST with `"reset": true` returns the numbers so far and then empties the record. Besides the two percentile tables, the answer has some single readings from the most recent frame:

- `fps`: Godot's own frames-per-second counter.
- `units`: how many units exist, buildings included.
- `sync_ms`: how long the 3D view took to move its models to match the simulation's units.
- `hud_ms`: how long the HUD took to redraw.
- `backlog_seconds`: how much game time the simulation owes and hasn't run yet. This is Starfall's accumulator, and it should stay near zero.
- `profile_usec`: total microseconds the simulation spent in each of its big phases since the last reset. You'll use this in Step 4.

There are a few more, like `draw_calls` and `scene_nodes`, which come from Godot's own `Performance` monitors. You don't need them yet.

## Step 3: Measure three speeds

Checking numbers by hand gets tedious. Leave the Python prompt with `exit()` and save the following as `measure_speed.py` in [`games/robos-rts`](..), next to the SDK, with the game still running:

```python
import time
from robos_rts_bot_sdk import RTSClient

client = RTSClient()
client.new_match("normal", "balanced", seed=42)

def measure(speed, seconds=10):
    client.set_playback(paused=False, speed=speed)
    time.sleep(2)  # let the new speed settle
    client._request("POST", "/performance", {"reset": True})
    start = client.health()["sim_time"]
    time.sleep(seconds)
    perf = client._request("GET", "/performance")
    game_seconds = client.health()["sim_time"] - start
    frame, sim = perf["frame"], perf["simulation"]
    print(f"{speed}x: frame p50 {frame['p50_ms']:.1f} ms, p95 {frame['p95_ms']:.1f} ms"
          f" | simulation p50 {sim['p50_ms']:.1f} ms"
          f" | {game_seconds / seconds:.1f} game seconds per real second")

for speed in (1, 4, 8):
    measure(speed)
client.set_playback(paused=True, speed=1)
```

`new_match` and `set_playback` are SDK wrappers for the two requests you sent by hand. The SDK has no method for `/performance`, so the script calls `_request`, the method every SDK wrapper uses underneath. The leading underscore is Python's way of saying "internal", but it's fine to use in your own tools. `sim_time` in `/health` is the game clock in seconds, so dividing how far it moved by how long you waited tells you how fast the match really ran.

Run it with your virtual environment active:

```sh
python measure_speed.py
```

It takes about 40 seconds. On my machine it printed:

```text
1x: frame p50 16.7 ms, p95 17.4 ms | simulation p50 1.0 ms | 1.0 game seconds per real second
4x: frame p50 16.6 ms, p95 18.2 ms | simulation p50 3.3 ms | 4.0 game seconds per real second
8x: frame p50 16.6 ms, p95 18.0 ms | simulation p50 7.1 ms | 8.1 game seconds per real second
```

Your numbers will differ, but the shape should match. Simulation time grows roughly with speed: four times the ticks cost about three or four times as much. The frames don't change at all, because even at 8× the simulation fits easily inside 16.7 ms. And the match really ran at the speed asked for.

That's the start of a match: a few workers, two bases, no armies. The interesting question is what happens later.

## Step 4: Measure a big fight

To measure a late match, something has to play it: build an army, send it out, fight. The repository has a tool that does exactly that, [`tests/e2e/performance_probe.py`](../tests/e2e/performance_probe.py). It starts its own copy of Starfall, starts a match against the hard AI, and lets a scripted build-order bot play the player's side. It plays at 8× until the game clock reaches the `--warmup` time, then measures for `--duration` real seconds at `--speed`.

Close the Starfall window from Step 1 first. Then, from [`games/robos-rts`](..):

```sh
python tests/e2e/performance_probe.py --warmup 240 --duration 20 --speed 8 --label late-8x
```

The game starts hidden, and the warm-up takes a little under a minute. The probe prints a line of JSON every five seconds and a summary at the end, and it saves everything in `tests/e2e/reports/performance/late-8x/metrics.json`, with a screenshot of the last frame beside it as `result.png`. It also takes `--headless` (no rendering at all) and two budget flags, `--p95-ms` and `--max-frame-ms`, which make the run fail when frames are slower than you allow. That turns the probe into a test.

Here is what I saw, rounded, with about 65 units on the field:

| | Early match, 8× | Late match, 8× |
|---|---|---|
| Frame time, p50 | 17 ms | 35 ms |
| Simulation time, p50 | 7 ms | 29 ms |
| Frames per second | 60 | 27 |
| Real speed | 8× | about 7× |
| Backlog | none | about 12 seconds |

Three things happened at once. The simulation now takes most of each frame, so the frame rate halved. The match fell behind: it was asked for 8× and managed about 7×. And the backlog grew to twelve seconds of game time the simulation owed but never ran.

That is Starfall protecting the player, and the next section shows how. First, though, look at where the simulation time went. Open `metrics.json` and find `profile_usec`. Mine said, in round numbers, that over the 20 seconds the simulation spent 8.6 seconds in `orders`, 4.7 in `steering`, under a second each in `vision` and `navigation`, and a tenth of a second in `ai`. The built-in AI, which sounds like the expensive part, is nearly free. The expensive part is the work every unit does every tick: following its order, and being pushed apart from its neighbours. Keep that in mind; it is the hot spot Chapter 22 moves into C++.

## Inside Starfall: the frame budget

Open [`scripts/engine/SimEngine.gd`](../scripts/engine/SimEngine.gd) and find `func _process`. You've seen its loop in Chapter 5's peek. Here is the top half, which you haven't:

```gdscript
func _process(delta: float) -> void:
	frame_sim_usec = 0
	frame_sim_ticks = 0
	...
	if _at_title or rts_mode == "backend" or network_clock or remote_replica or paused or _scenario_finished():
		return
	var started = Time.get_ticks_usec()
	var fast_speed: bool = sim_speed > 1.05
	var ultra_speed: bool = sim_speed > 2.05
	var max_accum: float = maxf(2.5, sim_speed * 1.5) if fast_speed else 1.5
	_accum_time = minf(_accum_time + delta * sim_speed, max_accum)
	var max_steps: int = 256 if ultra_speed else (96 if fast_speed else 64)
	var budget_usec: int = 28000 if ultra_speed else (22000 if fast_speed else 14000)
```

The early return lists every situation in which the frame loop must not move time. You know most of them now. `rts_mode == "backend"` is Chapter 19's stepped clock: no frame ever runs a tick. `network_clock` and `remote_replica` are the co-op cases from Chapter 18, where the host's simulation owns time and a guest only follows. `paused` is what `/playback` sets.

Then come the limits, and each one answers a "what if" from this chapter:

- **`budget_usec`** is how much of a frame the simulation may use: 14 ms at normal speed, 22 ms up to 2×, 28 ms above that. After each tick the loop checks the clock and stops once the budget is spent. That's why the late match's simulation p50 was 29 ms: it was hitting the 28 ms budget nearly every frame. Even at 8×, the HUD, the camera and the mouse get the rest of the frame.
- **`max_steps`** caps the number of ticks per frame, like Outpost's `MAX_STEPS_PER_FRAME`.
- **`max_accum`** caps the backlog. At 8× it is 12 seconds of game time (8 × 1.5), and that is exactly where the late-match backlog stopped. Anything past that is dropped, so the match simply runs slower instead of trying forever to catch up.

A little further down, after the loop's budget check, there's one more line:

```gdscript
		if Time.get_ticks_usec() - started >= 34000:
			break
```

That is a hard stop at 34 ms, about two frames at 60 Hz, which ends the loop no matter what. And at the end, `_process` stores how long it ran in `frame_sim_usec`. That's where `/performance` gets its simulation numbers.

Remember from Chapter 5 why reading the clock here is safe: the budget only decides how many ticks run this frame, never what happens inside one. Two machines running the same commands still reach the same state; the slower one just gets there later.

### Where the measurements come from

Now open [`scripts/GameControlServer.gd`](../scripts/GameControlServer.gd) and find its `_process`. It starts like this:

```gdscript
func _process(_delta: float) -> void:
	var now = Time.get_ticks_usec()
	if _last_frame_usec > 0:
		frame_samples.append((now - _last_frame_usec) / 1000.0)
		sim_samples.append(SimEngine.frame_sim_usec / 1000.0)
	_last_frame_usec = now
	if frame_samples.size() > 600:
		frame_samples.pop_front()
		sim_samples.pop_front()
```

Frame time is simply the gap between two calls to this function. Simulation time is read from `SimEngine`. Both lists keep their last 600 entries. When you ask for `/performance`, `_sample_stats` copies a list, sorts it and reads the entries at the 50%, 95% and 99% positions, which is all a percentile is.

The phases in `profile_usec` are timed inside `_step_single_tick`, the function that runs one tick. Each phase is wrapped in the same three lines:

```gdscript
	var orders_started = Time.get_ticks_usec()
	for tag in all_tags:
		_step_unit_order(tag, mineral_walkers)
	profile_usec.orders += Time.get_ticks_usec() - orders_started
```

You saw `all_tags` in Chapter 5's peek: every unit, in sorted tag order. `_step_unit_order` advances one unit's current order, whether that's walking, gathering, building or attacking (it's where Chapter 10's right-click ended up). The `steering` phase right after it pushes overlapping units apart and moves projectiles and spell effects. Neither phase is slow per unit. They're slow because they run for every unit, 64 times a game second, and at 8× that's 512 times a real second.

The view keeps its own timers the same way: [`RTSWorld3D.gd`](../scripts/RTSWorld3D.gd) sets `sync_ms` at the end of the function that moves the 3D models, and [`RTSHud.gd`](../scripts/RTSHud.gd) sets `draw_ms` when it finishes redrawing. A pair of `Time.get_ticks_usec()` calls around a piece of work is all you need to time anything in Godot.

### Outpost has the same budget problem

Outpost's `Sim._process` from Chapter 5 has a step limit but no time limit. With a few dozen units that's fine. If you followed Chapter 5's exercise and added a speed setting, try a hundred units at a high speed: Outpost's frames will grow until it runs five ticks per frame and throws the rest away. The game slows down, as Starfall's does, but the frames also get long, because nothing stops the loop after a set number of milliseconds. Starfall's extra lines exist so that a slow simulation costs speed, not smoothness.

## Step 5: Run a match on the live clock

Measuring tells you how fast the game is. Testing on the live clock tells you whether it still works when it runs at its real pace, with nobody stepping it.

Starfall's live-clock features are in [`tests/e2e/features/realtime/`](../tests/e2e/features/realtime/). Open [`01_editor_matches.feature`](../tests/e2e/features/realtime/01_editor_matches.feature):

```gherkin
@realtime
Feature: Live player versus AI matches on editor-authored maps
  The map editor creates and saves each scenario. The player controller uses
  ordinary paid commands while the built-in opponent runs independently.
  The live frame clock advances the match; these tests never call /step.

  Scenario: The built-in AI defeats an unattended player in a live match
    Given the editor saves a "idle" scenario against "hard" "rush" AI with seed 6
    And the saved scenario opens as a paused playtest with the standard opening
    When the player plays the authored scenario on the live game clock
    Then the match has a valid structure-elimination result
    And the unattended player lost to the built-in AI
    And the live clock advanced without manual simulation steps
```

The file also has a Scenario Outline above this one, which plays several build orders against several AI strategies to a real victory or defeat. The scenario shown is the simplest: the player does nothing, and the hard AI should win.

Read the steps in order and you can see the whole test:

1. The map comes from the Map Editor you met in Chapter 15. The test opens Frontier Hunters in the editor, sets the AI's difficulty and strategy, paints one water tile, saves the result as a new scenario file and loads it back. A broken editor fails this test too.
2. The editor starts a playtest of that file, paused, with the standard opening of a Colony Hub, twelve Pioneers and 50 crystal per side. The test checks that, then unpauses with `/playback`.
3. The test watches. It polls `/observation` about twenty times a second, notes milestones such as "Workers gather crystal" and "The armies engage", and gives the player's orders, if any.
4. The match ends on its own, and the test checks the result.

Run it from [`games/robos-rts`](..) with your virtual environment active:

```sh
python -X utf8 run_cucumber_tests.py --realtime-headless --speed=8 -n "unattended"
```

You met [`run_cucumber_tests.py`](../run_cucumber_tests.py) at the end of Chapter 19. `--realtime-headless` tells it to run the `realtime` folder with the live clock and no window. `--speed=8` plays the match at 8× (1, 2, 4 and 8 are allowed), and anything it doesn't recognise, like `-n "unattended"`, is passed on to Behave. On my machine the AI won at about 4 minutes 50 seconds of game time, after about 40 seconds of real time, and the run passed.

Headless isn't backend. With `--realtime-headless`, Godot skips rendering but the frame loop still runs and still moves time. It's the fastest way to play a whole match, but the frame times it reports don't include drawing, so use a window when you want to measure.

### Three rules that keep a live test honest

A live test is easy to fake by accident: one stray `/step` and the "live" match is really a stepped one. Three guards in [`tests/e2e`](../tests/e2e) prevent that.

**The client refuses to step.** When `RTS_MODE` is `realtime`, [`environment.py`](../tests/e2e/environment.py) gives the test a `LiveRTSClient` in place of the usual `RTSClient`. It's the same class with one method replaced:

```python
class LiveRTSClient(RTSClient):
    def step(self, ticks=16):
        raise AssertionError("Live match tests must never call /step")
```

**The game counts steps.** Every `/step` request increments `manual_step_requests` in `SimEngine`, and `/health` reports it. The step "the live clock advanced without manual simulation steps" asserts that the count is still zero, so even a request sent around the client would be caught.

**The player's bot can't touch the opponent.** The player's orders go through a small class in [`tests/e2e/live_match.py`](../tests/e2e/live_match.py), `PlayerActions`, which refuses any command for a unit that isn't player 1's:

```python
    def command(self, command, **args):
        assert args.get("owner", 1) == 1, "Player bot attempted to command the AI"
        assert set(args.get("tags", [])) <= self.owned, "Player bot selected opponent units"
        result = self.client.command(command, **args)
```

The built-in AI runs inside the game on its own schedule, exactly as it does for a human player, so a victory means the bot really out-played it.

### A bug only the live clock could find

The second feature, [`02_frame_responsiveness.feature`](../tests/e2e/features/realtime/02_frame_responsiveness.feature), exists because of a real bug. The control server reads requests inside its own `_process`, on the same thread that runs the simulation and draws the frame. An earlier version waited up to 100 ms for each half-sent request to finish arriving. A stepped test never noticed, because a paused game has no frame to miss. On the live clock, a single slow client froze the whole game in short hitches.

The test reproduces that with two connections that deliberately send only part of a request:

```python
        for fragment in (b"GET /health HTTP/1.1\r\n", b"POST /action HTTP/1.1\r\nContent-Length: 100\r\n\r\n{"):
            peer = socket.create_connection(("127.0.0.1", context.port))
            peer.sendall(fragment)
            peers.append(peer)
        time.sleep(.8)
        context.slow_client_ticks = client.health()["tick"] - start
        context.slow_client_performance = client._request("GET", "/performance")
```

Then it checks the two numbers that matter to a player:

```python
    assert context.slow_client_ticks >= 40, context.slow_client_ticks
    assert context.slow_client_performance["frame"]["max_ms"] < 100, context.slow_client_performance
```

At 1×, 0.8 seconds is about 51 ticks, so "at least 40" means the simulation kept its pace. And no single frame may take 100 ms. Run it on its own like this:

```sh
python -X utf8 run_cucumber_tests.py --realtime-headless -n "Slow control clients"
```

It takes about ten seconds. If you use `--realtime` to open a window, the feature also takes a screenshot while the match runs and checks that ticks kept coming while the picture was being saved. Saving a 1080p image is slow enough to make a frame hitch, so Starfall encodes it on a separate thread. That's what `screenshot(path, asynchronous=True)` asks for, with `capture_status` to find out when it's done.

## Step 6: Record a walkthrough

A passing test says the match worked. A video shows it. Add `--record` to a rendered live run:

```sh
python -X utf8 run_cucumber_tests.py --realtime --record --speed=8 -n "unattended"
```

`--realtime` (without `-headless`) renders in a real window, which the test keeps hidden unless you add `--show-window`. `--record` needs FFmpeg, the command-line video tool, on your `PATH`. If `ffmpeg -version` fails, install FFmpeg through your platform’s package manager or the [FFmpeg download page](https://ffmpeg.org/download.html).

While the match plays, the test grabs a frame about ten times a second, records the game's audio, and puts a banner on screen at each milestone. When the match ends, FFmpeg turns the frames and the audio into a video. Look in `tests/e2e/reports/realtime/`: there's a folder named after the scenario and the time, and in it:

- `walkthrough.mp4`, the video, about 45 seconds long for this match.
- `walkthrough.vtt`, its captions: one per milestone, with the banner text.
- `walkthrough.md`, a short written summary with a table of milestones at their real and game times.
- `editor.png` and `result.png`, the map in the editor and the last frame.
- `proof.json`, everything the test measured, including the `/performance` samples it took every eight game seconds.

A copy of the walkthrough also goes to `~/.robos/development/walkthroughs/`, where RobOS keeps every recorded walkthrough.

![A Starfall frame from the recorded walkthrough: twelve blue Pioneers gather crystal around a Colony Hub; a banner near the bottom reads "Workers gather crystal" with "8x live clock | Player: idle | AI: hard rush" beneath it, and the FPS counter at the top right reads 26.](images/ch20-live-walkthrough.png)

*A frame from the recorded 8× match. The banner is the test's latest milestone, and the FPS counter shows the cost of 8× late in the match.*

The milestones are plain Python in `LiveMatch.milestones`: "both players have collected 100 crystal", "both have a Muster Hall", "someone has lost a unit". Each one calls `set_overlay` to show the banner and points the camera at the action, so the video always shows what the caption says.

On Windows there's also `--record-window`, which films the game window directly with FFmpeg instead of saving screenshots. It's smoother, but it needs an FFmpeg build with the `gfxcapture` filter. The normal `--record` works everywhere.

## When it goes wrong

**The runner crashes at once with `UnicodeEncodeError`.** [`run_cucumber_tests.py`](../run_cucumber_tests.py) prints a rocket emoji, and when its output goes into a pipe or a file, Python on Windows falls back to an old character set that has no rocket. Run the command again starting with `python -X utf8 run_cucumber_tests.py`.

**`--record` stops with "--record requires rendered --realtime matches".** A recording needs pictures, so it doesn't work with `--realtime-headless` or in backend mode. Use `--realtime --record`.

**Your numbers don't match mine.** They shouldn't exactly. Frame times depend on your processor, your graphics card and your monitor's refresh rate, and on whatever else is running: a browser playing a video can add milliseconds. Compare runs on the same machine, and read the shape: which number moved, and by how much.

**A live match runs slower than the speed you asked for.** At 8× with big armies, that's the frame budget doing its job. Check `backlog_seconds` and the simulation p50 in `/performance`. If the simulation is pinned near 28 ms and the backlog is at its cap, the simulation is the bottleneck; `profile_usec` tells you which phase. A test that needs to finish in time can be given more room with `RTS_WALL_TIMEOUT`, in seconds.

## Try it yourself

1. **Find the cost of drawing.** Run the probe from Step 4 twice, once as it is and once with `--headless`, using different labels. Compare the simulation p50 and the frame p50 in the two `metrics.json` files. What does the difference between the frame numbers tell you, and why are the simulation numbers so close?
   *Hint:* a headless run never waits for the monitor and draws nothing, so its frame time is almost all simulation. The simulation itself does the same work either way.

2. **Give Outpost a performance readout.** In Outpost's `Sim._process`, time the tick loop with `Time.get_ticks_usec()` and keep the last 600 results in an array, as `GameControlServer` does. Add a key that prints the p50 and p95 of the array, and a `Label` that shows the latest value. Then spawn a hundred units, raise the speed from Chapter 5's exercise, and watch the numbers. Finally, add a time budget: stop the loop once it has used 10 ms.
   *Hint:* sort a copy of the array and read the entry at `int((size - 1) * 0.95)`. With the budget in place, the frames stay short and the game falls behind instead, which you can see in `_accumulator`.

## Recap

- Starfall has two clocks. The stepped clock moves only on `/step`; the live clock is Chapter 5's accumulator, fed by real frame time. `/playback` pauses the live clock and sets its speed from 1× to 8×.
- A frame at 60 Hz lasts 16.7 ms. The simulation, the 3D view, the HUD and the renderer all share it. Frame time is what the player feels; simulation time is what the game logic costs.
- `/performance` reports p50, p95, p99 and max over the last 600 frames for both, plus timings for the view and HUD, the backlog, and `profile_usec` for the simulation's phases.
- Starfall's `_process` gives the simulation a time budget per frame and caps the backlog, so an overloaded game runs slower rather than freezing.
- In a late match at 8×, unit orders and steering take most of the simulation time; the AI takes very little.
- Live-clock tests play whole matches without a single `/step`, guarded by a client that refuses to step, a step counter in the game, and a bot that can only command its own units. `--record` turns a run into a captioned video.

Starfall is written in GDScript from top to bottom, and for most of the game that's the right choice. Godot also runs C#, and some programmers would rather build tools in it. In the next chapter you'll add a small C# script to Starfall that reads the match and shows it in a panel, and you'll see what it takes for C# and GDScript to talk to each other.
