# Starfall Command native simulation

The first C++ module finds nearby bodies for crowd steering and contact resolution. Each tick, Starfall already groups bodies into spatial cells so a moving unit can look nearby instead of scanning the map. The C++ version stores those cells in a contiguous sorted array. Ground and air have separate indexes. Queries visit cells in the same order as the GDScript engine and see position changes made during the tick.

The core builds with CMake and a C++17 compiler. The optional GDExtension exposes it to Godot 4.3. Normal matches use the GDScript path. The co-op benchmark can select the C++ grid or the batched C++ movement solver.

## Headless build and tests

Run from the repository root. Use a build directory outside the Godot project.

```sh
cmake -S games/robos-rts/native -B build/starfall-native -DCMAKE_BUILD_TYPE=Release
cmake --build build/starfall-native --config Release --parallel
ctest --test-dir build/starfall-native -C Release --output-on-failure
```

The C++ test compares grid results with a full scan and checks tick-start cell membership, stable ordering, movement, and flight, burrow, mineral-walk and march contact rules. Run the `crowd_grid_benchmark` executable from the build output for median and p95 grid step times with 40, 400 and 1,600 bodies. A grid step rebuilds the index, queries every body and updates each position in an open or dense formation. It measures the C++ kernel in isolation.

## Check parity in Godot

Use Python 3 and [godot-cpp at the Godot 4.3 stable tag](https://github.com/godotengine/godot-cpp/tree/godot-4.3-stable). On a fresh game checkout, import the project once with `godot --headless --path games/robos-rts --import`.

```sh
git clone --depth 1 --branch godot-4.3-stable https://github.com/godotengine/godot-cpp.git build/godot-cpp
cmake -S games/robos-rts/native -B build/starfall-native -DCMAKE_BUILD_TYPE=Release \
  -DGODOT_CPP_DIR="/absolute/path/to/build/godot-cpp" \
  -DGODOT_EXECUTABLE="/absolute/path/to/godot"
cmake --build build/starfall-native --config Release --parallel
ctest --test-dir build/starfall-native -C Release --output-on-failure
```

Use the console Godot executable on Windows. The parity test loads the extension from the build directory and compares ordered results against `SimEngine._nearby_collision_bodies` for three query ranges, twelve tick phases and mixed crowds that move across cell boundaries. The crossing parity test runs the 200-supply fixture with GDScript and the C++ batch and compares exact positions and simulation digests at six fixed ticks. The generated manifest and native binaries live in the build directory.

## Compare rendered co-op crossings

Run the same fixture sequentially with each movement mode. Both commanders send their armies west to east on The Lantern Vault at the requested supply. The benchmark follows both armies and reports first movement, arrival times at the eastern line, FPS, p95 frame time and steering cost. Use the same window size and vsync setting for all runs.

```sh
godot --path games/robos-rts --resolution 1280x720 --disable-vsync --script res://tests/e2e/coop_supply_benchmark.gd -- 20 --cross-map
godot --path games/robos-rts --resolution 1280x720 --disable-vsync --script res://tests/e2e/coop_supply_benchmark.gd -- 20 --cross-map --native-crowd "/absolute/path/to/Release/starfall_native.gdextension"
godot --path games/robos-rts --resolution 1280x720 --disable-vsync --script res://tests/e2e/coop_supply_benchmark.gd -- 20 --cross-map --native-movement "/absolute/path/to/Release/starfall_native.gdextension"
```

Repeat with `200` for the max-supply comparison. The `FIXTURE` and `CROSSING` records identify the active grid and supply per player. The grid mode supplies collision candidates to GDScript. The batch mode reads the unit state once per tick, applies ordered steering and contact corrections in C++, and writes back the resulting state. It uses the existing terrain rules for steps near obstacles and hands scripted interactions back to the existing solver before committing any movement. The benchmark reports native and fallback tick counts.

The spatial subdivision follows the uniform-grid broad phase described in [GPU Gems 3, Chapter 32, section 32.1.2](https://developer.nvidia.com/gpugems/gpugems3/part-v-physics-simulation/chapter-32-broad-phase-collision-detection-cuda). The Godot adapter uses the [Godot 4.3 C++ GDExtension API](https://docs.godotengine.org/en/4.3/tutorials/scripting/gdextension/gdextension_cpp_example.html).

## Try the C# batch

The benchmark selects C# with `--managed-movement`, `--managed-packed-movement`, or `--managed-dictionary-copy`. Use the [Godot 4.3 .NET build](https://godotengine.org/download/archive/4.3-stable/) and a .NET SDK that can target `net6.0`. The normal game launcher can still use standard Godot.

```sh
dotnet build games/robos-rts/Starfall.Managed.csproj -p:Optimize=true
```

To compare positions and simulation state for GDScript, C++, and both managed backends, use the .NET Godot executable and the C++ extension manifest produced above.

```sh
cmake -DINCLUDE_MANAGED=ON -DGODOT_EXECUTABLE="/absolute/path/to/godot-dotnet" \
  -DGAME_DIR="$PWD/games/robos-rts" \
  -DEXTENSION_MANIFEST="/absolute/path/to/Release/starfall_native.gdextension" \
  -P games/robos-rts/native/tests/crossing_parity.cmake
```

For a rendered language comparison, use that same .NET Godot executable for each run. Run the benchmark at `200 --cross-map` with no backend flag for GDScript, `--native-movement /path/to/starfall_native.gdextension` for C++, `--managed-movement` for direct Godot dictionary access, and `--managed-packed-movement` for packed-array transfers. Add a run with `--managed-dictionary-copy` to test copying the top-level fields of each unit into a reused .NET dictionary and writing back changed movement fields. All three C# paths use the same steering and collision solver. The C++ grid-only flag profiles the grid with GDScript steering and contacts.

## Benchmark the final Lantern Vault assault

Use the same rendered command with `200 --late-wave` in place of `200 --cross-map`. The fixture stages both commanders at 200 supply, opens the approaches, and seeks to just before the final Brutal wave. The mission director spawns the attackers and applies the normal victory and defeat rules.

Run GDScript, `--native-movement`, or any managed movement backend sequentially using the same Godot executable and display settings. `LATE_COMBAT` times twelve simulated seconds once both defenders and the wave are firing. It reports frame pacing, wall-clock time, movement fallbacks, and the work spent on orders and steering, along with median simulation, world update, and HUD time per frame. `LATE_OUTCOME` records how the mission ends. Pass a capture directory immediately after `200` to save a screenshot after the timed sample.

Add `--headless` before the script and `--fixed-late-wave` after `--late-wave` to sample the same combat at fixed simulation ticks without rendering. Compare the checkpoint and final state digests and shot counts across backends.

## Enable the combat and vision backends

Append `--native-combat=/path/to/starfall_native.gdextension` after the Godot `--` separator to use the C++ common-unit combat pass during large co-op battles. It processes ordinary combatants in the same tag order as the reference solver. It calls the existing gameplay rules for unusual unit states, path changes, damage, and visibility. Target scoring uses the same ordered spatial candidates and tie-breaking rules.

Add `--managed-vision` to use C# for coverage stamping and fog-cell updates. It requires the .NET Godot build and the managed assembly from the build command above. The game still owns explored cells, scanner lifetimes, building memory, and replay checkpoints. These switches work in the game and in the benchmark, and can be combined with either benchmark movement backend.

The final-wave benchmark reports compiled combat turns, compiled vision refreshes, and draw calls. Its fixed-tick mode also hashes fog cells and last-seen timestamps so they can be checked along with combat state and shot counts. Hybrid mesh batching runs in the regular renderer and needs no backend switch.

## Windows From Source launcher

The Windows From Source shortcuts can use the optimized source launcher in `scripts/source-shortcuts/launch-starfall.ps1`. Run it with `-InstallShortcuts` to update existing Starfall Desktop and Start Menu shortcuts and keep their icon. When the cached toolchains are available, the launcher keeps the managed assembly and native build current, starts the .NET engine, and enables native combat, native movement, and managed vision. The renderer uses batching and camera culling automatically.

Use `-CheckBackends` to check the engine startup and `-BenchmarkFinalWave` to run the 200-supply Brutal fixture with the same backends. An interactive developer launch can select the same movement extension with `--native-movement=/path/to/starfall_native.gdextension` after the Godot `--` separator.
