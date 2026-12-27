# Chapter 21 — Build a read-only match panel in C#

Open a skirmish and watch the tick, crystal and supply in a small panel above the battlefield. It refreshes a few times a second while you play. In Chapter 20 you watched those values from outside the game. This panel reads them from C# inside the same Godot process.

![The C# match panel open over a running Starfall match, with a row of resource and army information for each seat.](images/ch21-match-panel.png)

Use the panel in a local development match. It reads both seats for debugging and follows the simulation’s own tick and clock.

## What you’ll build

- Compile a C# node using the Godot .NET build and add it to the existing GDScript scene.
- Read Godot values, connect a simulation signal and update a label.
- Use a small probe to see which shared values change across the language boundary.

## Launch the lab

Use the [Godot 4.8 .NET build](https://godotengine.org/download/archive/4.8-stable/) and the [.NET 10 SDK](https://dotnet.microsoft.com/en-us/download/dotnet/10.0). You should be comfortable with C# methods and loops. The [Godot C# guide](https://docs.godotengine.org/en/4.8/tutorials/scripting/c_sharp/index.html) introduces node scripts and the engine’s value types.

From the game directory, build the existing [Starfall.Managed.csproj](../Starfall.Managed.csproj). Use the platform steps in [Before you start](00-before-you-start.md#make-godot-available-in-your-terminal) with the .NET download. Name this command `godot-mono` and keep it alongside your standard installation. On macOS, point the link at the binary inside the .NET app bundle. On Windows, create the alias from the console launcher in the .NET download. Run `godot-mono --version` to check it before building. Use the standard Godot command for the Python-driven tests in the earlier chapters.

```sh
dotnet build Starfall.Managed.csproj -p:Optimize=true
godot-mono --headless --editor --import --path .
godot-mono --path . -- --match-panel
```

Start a skirmish. The `--match-panel` user flag tells [RTSMain.gd](../scripts/RTSMain.gd) to call `_add_match_panel()` when the battlefield starts. The loader checks for C# support before loading the script, then adds the new panel to a `CanvasLayer`. Ordinary launches leave the panel off.

## Read the state that already exists

Open [MatchPanel.cs](../managed/lab/MatchPanel.cs). Its class extends `PanelContainer`, a Godot control that wraps its child in a panel. In `_Ready()` it locates the autoload at `/root/SimEngine`, creates a label and connects to `match_finished` and `scenario_loaded` so the end-of-match message resets when a new scenario loads. The panel and label ignore the mouse, so you can still use battlefield input through them.

The simulation is a GDScript node. Access its properties by their GDScript names.

```csharp
long tick = _engine.Get("tick").AsInt64();
double seconds = _engine.Get("sim_time").AsDouble();
var players = _engine.Get("players").AsGodotDictionary();
var units = _engine.Get("units").AsGodotDictionary();
```

Godot passes these through a `Variant`, a value that can hold different Godot types. Use the conversion corresponding to each field. The view formats those values as text. Its army count loops over unit records, selects the current owner and excludes workers and structures. Compare the panel’s crystal and supply to the HUD for your seat. Training can reserve supply before a new unit appears in the army count, which is a good way to check both numbers against Chapter 7.

The panel refreshes every quarter second using accumulated frame time. It displays the previous refresh’s read duration. Try a longer refresh interval and see how the label responds while the match keeps running at the same fixed rate. That stopwatch times the panel’s work, including lookups and formatting. Use Chapter 20’s frame measurement to determine whether the panel changes match performance.

## Build the panel in three passes

**Start with the tick.** In a practice editor run, read only `tick` from the autoload and display it in the label. Build and launch again. In a paused match the number should stop even though the C# node still receives `_Process()` callbacks. Resume and the label should advance with the simulation. That check tells you which clock your view is reading. Accumulate frame time to decide when to refresh the label, and use the simulation’s time to display match time.

**Add one row per seat.** Read the `players` and `units` dictionaries on each refresh. A new match can replace those dictionaries, so keep the engine node as a field and fetch the current collections when you need them. In the shipped panel, `CountArmy()` skips records that represent workers and structures. Try selecting your Muster Hall, queue a Rifleman and observe two transitions. Supply is reserved immediately on acceptance. The army number changes when the finished Rifleman actually appears.

**Observe a state transition without polling it.** The engine emits `match_finished` after it resolves the winner. In the panel you can see the two connections in `_Ready()`:

```csharp
_engine.Connect("match_finished", Callable.From(OnMatchFinished));
_engine.Connect("scenario_loaded", Callable.From<string>(OnScenarioLoaded));
```

`OnMatchFinished()` changes only the panel’s own flag. `OnScenarioLoaded()` clears that flag for the next match. Test both by ending a skirmish and opening a new one. If you only respond to the first signal, a reused view can keep saying “Match over” even after a fresh scenario begins.

Now place the panel over a unit and try selecting it. Both the container and label use `MouseFilterEnum.Ignore`. If you make the panel interactive later, choose which controls need to consume the event. A read-only overlay should let battlefield clicks pass through.

## See what crosses the boundary

Marshalling is the conversion between values a GDScript call supplies and the .NET types a method receives. [BoundaryProbe.cs](../managed/lab/BoundaryProbe.cs) shows both behaviors with fresh test values.

```sh
godot-mono --headless --path . --script res://managed/lab/boundary_demo.gd
```

The [demo](../managed/lab/boundary_demo.gd) passes a Godot dictionary with 50 crystal, then prints 9999 after C# writes to the shared collection. Passing a GDScript `PackedByteArray` as a C# `byte[]` yields a managed array. When C# writes to it, the original still prints `[0, 0, 0]`. Returning that array explicitly yields `[7, 0, 0]`.

That distinction matters for live state. Keep the panel’s dictionary access read-only. If you later write an adapter intended to copy state, test the conversion for its actual types and make the ownership explicit. Passing fewer, larger results is often easier to reason about than crossing the boundary for every unit’s every field.

## When it goes wrong

- The project runs but the panel is missing. Check the user flag after `--`, the .NET editor version, and whether the assembly built in this checkout.
- The panel prints values from the wrong game. Check that it is attached to the same scene tree and reads the `SimEngine` autoload for that window.
- The stopwatch rises in large matches. Compare one pass over all units against one pass per seat, keeping the same update cadence and map.

## Try it yourself

Add a label field for the local seat’s queued production. Start by printing one known Hall’s observed production state and identifying the queue entries you need. Update the label as jobs finish and check that your changes leave the underlying queue untouched. Then finish or surrender a match and confirm the panel keeps its `Match over` message through later refreshes.

## Recap

You attached a managed view to a GDScript game and used it to read data and receive a signal. You also checked a shared dictionary against a marshalled array before trusting either one with live state. In Chapter 22 you’ll move work across a native boundary while checking that every simulated result stays the same.
