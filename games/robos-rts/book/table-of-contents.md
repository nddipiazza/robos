# Building a StarCraft II–Style RTS in Godot 4

*A hands-on guide, built around Starfall Command*

**Human Origin, AI-Assisted Content.** Nicholas DiPiazza directed the book and tested exercises in Godot during development. Codex helped draft the text. [Read the original prompts and see the changes they led to](https://rowbose.com/human-origin-ai-assisted-content/starfall-command-chapter-3/#proof).

Each chapter carries its own review status. **Human review pending** means a full human review hasn’t been recorded for that chapter.

Build on Linux, macOS, or Windows. Many people play games on Windows, and we’re proud to give developers the freedom to build on the system they choose. The [setup chapter](00-before-you-start.md#what-you-need-to-install) gets all three platforms started.

![Relay Approach, a Starfall battlefield with a friendly squad on a ridge above a guarded relay.](images/relay-01-ready.webp)

*Relay Approach is the playable scenario you’ll build and test in the capstone.*

This book teaches you to build real-time strategy games in Godot 4. It goes from small to big.

First you get comfortable: you play Starfall Command, a complete open-source RTS, change one number, and learn enough GDScript to read and write game code. Then you build your own small RTS, called Outpost, one system at a time: a camera, selection, orders, a fixed-rate simulation, pathfinding, an economy, and combat. Each of those chapters ends with a short peek at how Starfall Command solves the same problem.

Once you've built a small RTS yourself, Starfall's much larger code stops being intimidating. Every piece will look like something you already wrote, just bigger. So the second half of the book opens Starfall up: you trace and debug it, add units, abilities, and maps, study its AI and co-op, and test your changes.

Read the chapters in order. Each one uses only what earlier chapters have already shown you.

**[Before you start](00-before-you-start.md)** — Who this book is for, what to install, and how the chapters and the Outpost checkpoints work.

## Part I — Get started

1. **[Your first match and your first edit](01-your-first-match.md)** — Play a skirmish, read your first JSON and JSON-LD records, and make the worker unit faster.
2. **[GDScript for programmers from another language](02-gdscript-for-programmers.md)** — Learn the GDScript you need: types, dictionaries, signals, scenes, and autoloads.

## Part II — Build Outpost, a small RTS of your own

3. **[A battlefield you can see](03-a-battlefield-you-can-see.md)** — Set up an angled RTS camera and turn a mouse click into a point on the ground.
4. **[Select units and give orders](04-select-units-and-give-orders.md)** — Add click and box selection, move orders, queued orders, and control groups.
5. **[Simulate the match at a fixed rate](05-a-fixed-rate-simulation.md)** — Move the game rules into a simulation that runs in fixed steps and gives the same result every time.
6. **[Find a path and move through a crowd](06-pathfinding.md)** — Route units around obstacles with `AStarGrid2D` and keep them from piling on top of each other.
7. **[Harvest resources and build a base](07-harvest-and-build.md)** — Add workers, resources, buildings, supply, and a training queue.
8. **[Fight and finish a match](08-fight-and-finish-a-match.md)** — Add attacks, health bars, a command card, a minimap, an enemy, and a way to win.

## Part III — Read and debug Starfall Command

9. **[From Outpost to Starfall Command](09-how-starfall-fits-together.md)** — Match each piece of Outpost to the part of Starfall that does the same job, so you know which file to open.
   - **[9A. KGraph configuration from schema to spawn](09a-kgraph-config.md)** — Follow a Pioneer from authored JSON-LD through SHACL validation, the Godot loader, and a skirmish spawn.
10. **[Follow a right-click through Starfall](10-follow-a-right-click.md)** — Use the debugger to follow one move order from the mouse, through the simulation, to the screen.
11. **[Isolate a gameplay bug](11-isolate-a-gameplay-bug.md)** — Reproduce one rule on a tiny map and check it with a headless test.

## Part IV — Extend Starfall Command

12. **[Add an original unit](12-add-a-unit.md)** — Follow an existing unit through the code, then add your own and train it in a match.
13. **[Give a unit an ability](13-give-a-unit-an-ability.md)** — Study the Rifleman's Surge Injector, then build a small ability with a cooldown.
14. **[Make combat look and sound right](14-make-combat-look-and-sound-right.md)** — Time weapon effects and sounds so they match the hits in the simulation.
   - **[14A. Bring a 3D model from Blender into Starfall](14a-import-3d-models.md)** — Start with a CC0 garage, add a team-colored roof panel, and verify the finished Workshop in a match.
   - **[14B. Read and edit Starfall’s shaders](14b-shaders.md)** — Build a first shader, take apart aether gas, trace fog of war, and identify how the weapon effects are drawn.
15. **[Build a battlefield in the Map Editor](15-build-a-map.md)** — Learn the scenario format and lay out a map, using The Lantern Vault as the example.

## Part V — AI and co-op

16. **[How the built-in AI plays](16-built-in-ai.md)** — Grow Outpost's tiny enemy into a skirmish opponent with an economy, a build order, and attack timing.
17. **[Build a co-op defense objective](17-a-co-op-defense-mission.md)** — Turn The Lantern Vault into a mission with a shared objective, enemy waves, an AI ally, and win and loss rules.
18. **[Inside the engine during a co-op mission](18-inside-co-op-networking.md)** — Follow a guest player's order to the host and the result back to the guest's screen.

## Part VI — Test at full scale

19. **[End-to-end tests with small maps](19-end-to-end-tests-with-small-maps.md)** — Drive the rendered game through real input and check the results.
20. **[Test on the live clock and measure performance](20-real-time-and-performance.md)** — Run in real time and find out whether the simulation or the rendering is slowing you down.

## Part VII — Optional C# and C++ labs

21. **[Build a read-only match panel in C#](21-csharp-lab.md)** — Run a C# script alongside GDScript and pass data between them.
22. **[Move a measured hot spot into C++](22-cpp-lab.md)** — Build a GDExtension and measure whether it's worth using.

## Part VIII — Capstone

23. **[Ship an original scenario](23-capstone.md)** — Combine a unit or ability, a map, a test, and a walkthrough into one finished contribution.

**[Runnable labs and solutions](labs/README.md)** — Run the source lessons and open the playable Relay Approach reference.

## Appendices

- **[A. Where to make a change](appendix-a-where-to-make-a-change.md)**
- **[B. Commands and scenario fields](appendix-b-commands-and-scenario-fields.md)**
- **[C. Debugging checklist](appendix-c-debugging-checklist.md)**
## Starfall source walkthroughs

Return to these when you need the exact functions, diagrams, or fixed-camera test evidence for a subsystem.

- **Architecture and ticks.** [Architecture and file layout](03-game-architecture.md), [runtime entities](03-runtime-entities.md), and [one 64 Hz tick](07-inside-a-simulation-tick.md).
- **Pathfinding.** [Rendered case studies and east-bank recovery](08-pathfinding.md), [inside AStarGrid2D](08-inside-astargrid2d.md), and [local steering through a choke](08-inside-local-steering.md).
- **Economy and combat.** [Pioneer harvest](09-inside-a-pioneer-harvest.md), [Silo construction](09-inside-provision-silo-construction.md), [Rifleman production](09-inside-rifleman-production.md), and [Rifleman attack](10-inside-a-rifleman-attack.md).
- **Presentation and maps.** [Weapon animations](10-troop-weapon-animations.md), [battlefield audio](10-battlefield-audio.md), [Lantern Vault map design](13-map-maker-and-the-lantern-vault.md), and [southwest gate breach](13-inside-the-southwest-ramp.md).
- **AI and co-op.** [AI roles](14-built-in-ai.md), [skirmish opening](14-inside-the-skirmish-ai-opening.md), [ally response and expansion](14-inside-the-coop-ally.md), [early Lantern Vault wave trace](15-inside-a-lantern-vault-wave.md), [co-op engine](16-inside-the-coop-engine.md), and [guest move](16-inside-a-guest-move.md).
- **Test fixtures.** [Rifleman Surge and attachment cancellation](18-e2e-testing-with-rifleman-surge.md).
