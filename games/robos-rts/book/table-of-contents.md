# Building a StarCraft II–Style RTS in Godot

*A hands-on developer’s guide to Starfall Command*

Start by playing a match and changing a unit in GDScript. Then build a small RTS in a practice project and follow each system back to its counterpart in Starfall Command. By the end, you’ll be able to find where a gameplay rule lives, change it, and demonstrate that it works in a playable scenario and a repeatable test.

## Before you start

- **Main course.** Know how to write and debug a small program in a scripting language such as Python, JavaScript, or GDScript. You should be comfortable with variables, functions, conditionals, loops, arrays, and dictionaries. Prior Godot experience is optional.
- **Setup.** The course follows Starfall Command’s Godot 4.3 project. Chapter 1 covers importing the project, running the first match, and making a change on a Git branch. Python and `behave` enter when you reach the end-to-end testing labs.
- **C# lab.** Be comfortable with basic C# by the lab and install the .NET edition of Godot and its matching SDK. [Microsoft’s introductory C# tutorials](https://learn.microsoft.com/en-us/dotnet/csharp/tour-of-csharp/tutorials/)
- **C++ lab.** Know basic C++ before starting, including functions, classes, references, pointers, standard containers, and how to compile and debug a small program. [LearnCpp](https://www.learncpp.com/)

Each chapter pairs a guided code or data change with a way to verify it, a common failure to diagnose, and a short exercise to try on your own.

The construction and co-op ally walkthroughs use the synced game. Earlier measured traces use the [original walkthrough revision](https://github.com/nddipiazza/robos/tree/3ef5d6015fdf3e4e70da2b2583cd4248498fcb85/games/robos-rts). Use that revision to reproduce their exact tick counts, map coordinates, and function names.

## Part I — Play the game and make your first change

1. **Your first match and your first edit** — Open `project.godot`, play Frontier Hunters, change the Pioneer’s movement speed in `RTSData.gd`, and confirm the effect in a fresh match. Use the scene tree, Inspector, and debugger on a real project. [Your first 3D game](https://docs.godotengine.org/en/4.3/getting_started/first_3d_game/index.html)
2. **GDScript for developers coming from another language** — Read a typed function and a unit dictionary. Practice signals, exported properties, scene instances, and autoloads in a small debugging exercise. [GDScript reference](https://docs.godotengine.org/en/4.3/tutorials/scripting/gdscript/gdscript_basics.html)
3. **How Starfall Command fits together** — Read the system diagram, follow orders and match state across layers, and use the repository diagram to find the right file for a change. [Read Chapter 3](03-game-architecture.md), [Runtime entity diagrams](03-runtime-entities.md)
4. **Follow a right-click through the codebase** — Set a breakpoint and trace a move order from `RTSMain.gd` to `SimEngine.gd`, then watch the result reach the 3D world and HUD. Identify where to look when a click is ignored, an order is rejected, or a unit moves to the wrong place.

## Part II — Build a small playable RTS

5. **A battlefield you can see and navigate** — Build a small 3D map, pan and zoom an angled camera, and project a screen click onto the ground. Compare your prototype with `RTSWorld3D.gd`.
6. **Select units and give orders** — Add click and box selection, context-sensitive right-clicks, queued orders, and control groups. Keep selection local to the player and pass unit IDs to the simulation.
7. **Simulate the match at a fixed rate** — Separate match state from the scene tree. Validate and queue commands, advance a fixed tick, and reproduce an outcome from the same seed and tick-by-tick inputs. [Source walkthrough of Starfall Command’s 64 Hz tick](07-inside-a-simulation-tick.md)
8. **How pathfinding is implemented** — Build clearance-aware grids from the map, project goals, smooth A* routes, and follow waypoints through crowds. See how formations share routes and how orders survive a crossing that closes mid-move. [Read Chapter 8](08-pathfinding.md), [Inside AStarGrid2D](08-inside-astargrid2d.md), [Inside local steering](08-inside-local-steering.md)
9. **Harvest resources and build a base** — Give a worker a harvest-and-return loop. Add resource costs, construction placement and site clearance, supply, training queues, and rally points. Check that rejected orders leave resources and queues consistent. [Pioneer harvest](09-inside-a-pioneer-harvest.md), [Provision Silo construction](09-inside-provision-silo-construction.md), [Rifleman production](09-inside-rifleman-production.md)
10. **Fight, read the battlefield, and finish a match** — Implement target acquisition, attack timing, damage, and death. Add health bars, a command card and a minimap, then end the match when the last opposing structure falls. Play a complete prototype skirmish from the opening harvest to the result. [Source walkthrough of a Rifleman attack](10-inside-a-rifleman-attack.md)

**Companion chapter — Animate troop weapons** — Follow blade windup and recovery, muzzle flashes, rifle tracers, flame jets, beams, and missiles through the game’s renderer. Use captured frames to see when a hit changes the simulation. [Read the weapon animation chapter](10-troop-weapon-animations.md)

**Companion chapter — How the battlefield sounds** — Listen to the same shot at two camera positions, then follow its event into the sound mix. Pan and zoom to hear distance falloff, then compare it with UI cues, unit voices, and music. [Read the audio chapter](10-battlefield-audio.md)

## Part III — Extend Starfall Command

11. **Add an original unit to the roster** — Follow an existing unit through its stable ID, stats, production building, cost, model, portrait, and command card. Add a unit and train it through the same UI a player uses.
12. **Give the unit an ability and a faction role** — Study the Howitzer’s mobile and emplaced forms, Gnarl Brood swarm units, and Aurelian shields. Implement a small ability with target validation and a cooldown, then exercise it in a focused scenario.
13. **Build a battlefield in the Map Editor** — Follow The Lantern Vault from its early defensive basin to the current Broken Wheel. See how we laid out the plateau, starts, expansions, rock gates, and raid approaches. Edit a separate copy, playtest it in 3D, and check the routes the mission depends on. [Read Chapter 13](13-map-maker-and-the-lantern-vault.md), [Southwest ramp breach](13-inside-the-southwest-ramp.md)

## Part IV — Built-in AI and co-op missions

14. **How the built-in AI commands opponents and allies** — Compare the skirmish opponent, scripted raider waves, and co-op ally. Follow decisions through the shared simulation and use a seeded lab to observe the ally defending the temple. [Read Chapter 14](14-built-in-ai.md), [Hard Rush opening walkthrough](14-inside-the-skirmish-ai-opening.md), [Borer response and expansion walkthrough](14-inside-the-coop-ally.md)
15. **Build a co-op defense objective** — Trace The Lantern Vault’s waves, shared objective, and victory and defeat rules. Make a small mission variant and test its outcome with a human or AI partner. [Source walkthrough of Wave 1](15-inside-a-lantern-vault-wave.md)
16. **Inside the engine during a co-op mission** — Trace The Lantern Vault from the lobby handshake through scenario load, the 64 Hz simulation, a remote order, and the first visible result. Follow the boundary between GDScript and Godot’s native C++ services, then compare player-hosted, AI partner, and dedicated sessions. [Read Chapter 16](16-inside-the-coop-engine.md), [Guest move and snapshot walkthrough](16-inside-a-guest-move.md)

## Part V — Debug, test, and profile your changes

17. **Isolate a gameplay regression** — Make a minimal scenario and write a headless GDScript assertion for one rule. Use breakpoints and state inspection to diagnose a stuck worker, rejected build, or stalled order.
18. **Build small maps for end-to-end tests** — Create paused scenario maps and drive the rendered game through its normal input handlers. Use Rifleman Surge to verify health cost, movement, fire rate, expiration, and a squad fight from screenshots and recorded game state. [Read Chapter 18](18-e2e-testing-with-rifleman-surge.md)
19. **Run the same feature on the live frame clock** — Test player input and HUD feedback in a rendered match. Use `/performance` to distinguish simulation and rendering costs, then capture a short walkthrough with the result.

## Part VI — Optional C# and C++ labs

20. **Build a read-only match panel in C#** — Set up Godot .NET, attach a C# script to a test scene, and show a small match summary from GDScript. Work through signal and data conversion at the language boundary. [Godot C# basics](https://docs.godotengine.org/en/4.3/tutorials/scripting/c_sharp/c_sharp_basics.html)
21. **Move a measured spatial query into C++** — Build and register a small GDExtension against the project’s Godot version. Call it from GDScript, compare its results with the existing spatial query tests, and benchmark it under the same workload before deciding whether to use it. [Godot’s C++ GDExtension example](https://docs.godotengine.org/en/4.3/tutorials/scripting/gdextension/gdextension_cpp_example.html)

## Part VII — Capstone

22. **Ship an original Starfall Command scenario** — Add a distinct unit or ability, give it a role on a new map, and demonstrate it in a match. Submit the patch, the playable JSON-LD scenario, a focused regression test, and a short walkthrough that shows how to reproduce the result.

## Appendices

- **A. Where to make a change** — Source map for unit data, orders, camera and HUD, maps, AI, co-op, and tests.
- **B. Commands and scenario fields** — Launch and test commands, bot API examples, and a map and scenario field reference.
- **C. Debugging checklist** — Common GDScript errors, invalid scenario data, blocked paths, timing differences, and co-op state issues.
