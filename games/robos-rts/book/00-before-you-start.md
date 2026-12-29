# Chapter 0 — Before you start

You can build Outpost and work on Starfall Command from Linux, macOS, or Windows. Start with a folder in your home directory, `~/godot-projects`, and use the Godot download for your platform.

This book is about building a real-time strategy game in Godot 4. You know the kind: you drag a box around a handful of workers, send them to mine crystal, build a barracks, train soldiers, and march them across the map before the other side does the same to you.

Games like that look simple from the outside and turn out to be surprisingly deep on the inside. A single right-click has to become a destination, a path around rocks and buildings, a group of units that spread out instead of piling into one spot, and an order that the game can replay exactly. This book walks you through all of that, one step at a time.

## Who this book is for

You should be comfortable programming in at least one language. If you know what a function, a loop, a dictionary (or hash map) and a class are, you're ready.

You do **not** need to know:

- Godot. Chapter 1 opens the editor for the first time and Chapter 2 teaches GDScript.
- Game development. We'll explain frames, scenes, cameras and game loops when they come up.
- How RTS games work under the hood. That is what the book is for.

If you have shipped a Godot game before, you can skim Chapters 1 and 2. Everything after that is written for you too.

## The two games in this book

You'll spend time with two games.

**Starfall Command** is a finished, StarCraft II–style RTS that lives in this repository under [`games/robos-rts`](..). It has three factions, a campaign, skirmish matches against a computer opponent, co-op missions, a map editor and a lot of tests. It's big. You'll play it, change it, take it apart and extend it.

**Outpost** is a tiny RTS that *you* build, starting from an empty Godot project. It has one map, two kinds of units (a Worker and a Soldier), three buildings (a Base, a Barracks and a Depot) and one resource (crystal). It's small on purpose: small enough that you write every line and understand every line.

Why two games? Because reading a big codebase is hard when you don't know what you're looking at. Once you've built camera controls, unit selection, a simulation loop, pathfinding, harvesting and combat yourself, opening Starfall stops being scary. You'll look at one of its files and think, "oh, that's my selection code, with more cases."

## How the book climbs

The chapters are ordered small to big. Each one adds a few new ideas on top of the last, and nothing is used before it has been introduced.

**Part I — Meet Godot and Starfall.** You install Godot, play a match of Starfall, make your first change to it, and learn enough GDScript to read and write Godot code.

**Part II — Build Outpost.** You build your own small RTS from an empty project. Chapter by chapter you add a camera, then selection and orders, then a fixed-rate simulation, then pathfinding, then harvesting and building, and finally combat and a way to win.

**Part III — Read Starfall.** With Outpost behind you, you get a map of Starfall's files and follow a single right-click all the way from the mouse to a unit moving on screen. Then you learn how to track down a gameplay bug.

**Part IV — Extend Starfall.** You add a unit, give it an ability, make combat look and sound right, and build a map.

**Part V — Opponents and allies.** The built-in AI, a co-op defense mission, and how co-op networking works.

**Part VI — Testing and performance.** End-to-end tests on small maps, and keeping the game fast.

**Part VII — Other languages.** Optional labs for a C# match panel and a C++ movement kernel.

**Part VIII — Capstone.** A project that pulls everything together.

The appendices are for later, when you want to look something up quickly: where to make a given kind of change, the commands and scenario fields, and a debugging checklist.

You can stop after Part II and have a working little RTS of your own. You can also skip ahead to a later part if you only care about one topic, but the step ladder works best if you climb it in order.

## What you need to install

You need three things.

1. **Godot 4.8, the standard version.** Starfall and the Outpost checkpoints target 4.8. Use the .NET build with the .NET 10 SDK when you reach the C# lab. [Godot 4.8 downloads](https://godotengine.org/download/archive/4.8-stable/)
2. **Git.** You'll use it to get the code and to keep your experiments on their own branches so you can always get back to a clean state.
3. **A text editor you like**, if you'd rather not edit everything inside Godot. Godot's built-in script editor is fine for this whole book, though.

Extract the download for your platform. On macOS, you can keep the Godot app in `~/Applications`. On Linux and Windows, a folder such as `~/godot-tools/standard` is a convenient place for the extracted files. Open the editor once to make sure it launches.

## Make Godot available in your terminal

Later chapters use `godot` from the terminal for headless tests and scripted runs. Use the instructions for your platform. Here, `~` means your home folder.

**macOS.** If you extracted the app to `~/Applications`, link the command inside its bundle to a directory on your command search path. Adjust the first path if you put the app somewhere else.

```sh
mkdir -p "$HOME/.local/bin"
ln -s "$HOME/Applications/Godot.app/Contents/MacOS/Godot" "$HOME/.local/bin/godot"
export PATH="$HOME/.local/bin:$PATH"
export GODOT_BIN="$(command -v godot)"
```

**Linux.** Name the extracted Godot program `godot` in `~/godot-tools/standard`, then make it executable and add that directory to your command search path.

```sh
chmod +x "$HOME/godot-tools/standard/godot"
export PATH="$HOME/godot-tools/standard:$PATH"
export GODOT_BIN="$(command -v godot)"
```

**Windows.** In PowerShell, point `godot` at the console launcher from the extracted download. It prints test results in the terminal.

```powershell
$godotConsole = Get-ChildItem "$HOME/godot-tools/standard" -File -Filter "*_console.*" | Select-Object -First 1
Set-Alias godot $godotConsole.FullName
$env:GODOT_BIN = $godotConsole.FullName
```

Run `godot --version` to check that your terminal finds Godot 4.8. `GODOT_BIN` points the Python test runners at the same installation. The terminal settings apply to the current session. Repeat the setup in a new terminal or add the relevant settings to your shell profile. [Godot command-line setup](https://docs.godotengine.org/en/4.8/tutorials/editor/command_line_tutorial.html)

## Getting the code

Keep your projects in a folder in your home directory. On macOS or Linux, run `mkdir -p ~/godot-projects`. In PowerShell, run `New-Item -ItemType Directory -Force ~/godot-projects`. Then run the same Git commands on any platform.

```sh
cd ~/godot-projects
git clone --branch starfall-command-book-v0.1.0-unit-controls-checkpoints --single-branch https://github.com/nddipiazza/robos.git
cd robos
git switch -c main
```

The `starfall-command-book-v0.1.0-unit-controls-checkpoints` tag contains the game, Outpost checkpoints, and runnable labs for this edition. The last command creates a local `main` branch at that snapshot. In Chapter 1, you’ll branch from it for your first experiment and switch back afterward.

The book’s source links open the repository’s current `main` branch on GitHub. The exercise checkout above gives you the version used in the walkthroughs.

If you already have a folder named `robos` in `~/godot-projects`, add `robos-book` to the end of the `git clone` command and use `cd robos-book` on the next line. Then open [`games/robos-rts/project.godot`](../project.godot) inside that new checkout.

The repository holds a lot more than this game. The parts you'll use are all under [`games/robos-rts`](..):

| Folder | What's in it |
| --- | --- |
| [`games/robos-rts/`](../) | The Starfall Command Godot project. Its [`project.godot`](../project.godot) is what you open in Godot. |
| [`games/robos-rts/book/`](./) | This book. |
| [`games/robos-rts/book/labs/`](labs/) | Exercises that use the Starfall project. Open their scene and script resources under [`res://book/labs/`](labs/) in Godot. |
| [`games/robos-rts/book/outpost/`](outpost/) | Finished Outpost projects, one per Part II chapter. |
| [`games/robos-rts/book/images/`](images/) | Pictures used in the chapters. |

Don't worry about the rest of the Starfall folders yet. Chapter 1 shows you the handful you need, and Part III gives you a full map.

## Outpost checkpoints

Building a game from scratch goes wrong sometimes. You mistype a node name, or a later step depends on something you skipped. To make that painless, every Part II chapter comes with a finished copy of Outpost as it should look at the end of that chapter:

```text
games/robos-rts/book/outpost/chapter-03/
games/robos-rts/book/outpost/chapter-04/
...
games/robos-rts/book/outpost/chapter-08/
```

Each folder is a complete Godot project you can open on its own. Use them however you like:

- Build along with the chapter, and only open the checkpoint when you're stuck.
- Compare your version with the checkpoint to find the one line that's different.
- Start a chapter from the previous checkpoint if your own copy got into a tangle.

Outpost uses only simple shapes that Godot can draw by itself: boxes, cylinders, planes and flat colours. There are no models or textures to download.

## How each chapter is laid out

Most chapters follow the same shape, so you always know where you are:

1. **A short opening** that connects to the chapter before.
2. **What you'll build or learn**, as a few bullet points.
3. **The idea in plain words**, before any code.
4. **Small steps**, each with a short code block and a way to check it worked.
5. **A look at Starfall**, showing how the full game does the same thing. In Part II these "peeks" are short; you don't need to follow them to finish Outpost.
6. **When it goes wrong**, with the mistakes people usually make and how to spot them.
7. **Try it yourself**, a small exercise with a hint.
8. **Recap and what's next.**

Code blocks are kept short. When a chapter changes an existing file, it shows the part that changes and says where it goes, rather than reprinting the whole file.

Commands such as `git status` and `godot --version` work in the usual terminals on all three platforms. Where the shell syntax differs, use the block labeled for your platform. On macOS, use Command for editor shortcuts shown with Ctrl. If a function key controls the hardware, hold Fn or use the matching editor menu item.

## A word on file paths

The book uses forward slashes for file paths on every platform. A path such as [`games/robos-rts/scripts/engine/RTSData.gd`](../scripts/engine/RTSData.gd) starts from the repository root. Inside Godot, [`res://scripts/engine/RTSData.gd`](../scripts/engine/RTSData.gd) starts from the game folder containing [`project.godot`](../project.godot).

## Ready

That's everything. In [Chapter 1](01-your-first-match.md) you'll open Godot for the first time, play a match of Starfall Command, and make your first change to the game.
