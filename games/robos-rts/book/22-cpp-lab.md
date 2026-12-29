# Chapter 22 — Move a measured hot spot into C++

Send two large armies across the same narrow route. Every moving unit needs to find nearby units before it steers or resolves a collision. In Chapter 6 you separated the route around a rock from the local work of walking past another unit. This lab takes one part of that local work, the nearby-body query, and checks a C++ implementation against the GDScript rules.

## What you’ll learn

- Build and measure the crowd-grid kernel in isolation.
- Build the Godot extension and compare the neighbor results and full crossing state against GDScript.
- Measure the effect in a match before deciding whether the extension is worth maintaining.

You should already know C++ functions, structs, vectors and references. You’ll need a C++17 compiler and CMake. For the Godot build you’ll also need Python 3, the Godot 4.8 console executable and matching Godot C++ bindings. The [Godot GDExtension tutorial](https://docs.godotengine.org/en/4.8/tutorials/scripting/cpp/gdextension_cpp_example.html) explains how Godot discovers a native class.

## Pick the boundary you can check

The movement solver uses spatial cells so a unit looks at nearby bodies instead of scanning the whole army. It visits the cells and the candidates in a stable order. During a tick, a unit’s position can change while its cell membership stays based on the start of the tick. Returning the same tags in a different order can still change the solver’s decisions and the match.

Open [crowd_grid.cpp](../native/src/crowd_grid.cpp). The grid stores cell entries in a sorted contiguous array and has separate ground and air indexes. The Godot adapter in [crowd_binding.cpp](../native/godot/crowd_binding.cpp) wraps the kernel in `StarfallCrowdGrid`: `rebuild` receives the tick’s tags, positions, radii and flags, `set_position` updates a moving body’s current position, and `neighbors` returns candidate tags for the query. `_bind_methods()` exposes those calls to GDScript.

The bridge is part of the math experiment. A per-unit language call can cost more than the work inside a very small query. The optional native batch moves a larger slice of steering and contact resolution across the boundary together. It hands special cases back to the reference solver before committing the step.

## Build and test the kernel first

From the repository root, build outside the Godot project:

```sh
cmake -S games/robos-rts/native -B build/starfall-crowd -DCMAKE_BUILD_TYPE=Release
cmake --build build/starfall-crowd --config Release --parallel
ctest --test-dir build/starfall-crowd -C Release --output-on-failure
```

Run `crowd_grid_benchmark` from the build output. A multi-configuration generator usually puts it in `Release`. With Ninja it is usually directly in `build/starfall-crowd`. It rebuilds the index, queries every body and moves every body. Compare `open` and `choke` at the same crowd size. In one release run with 400 bodies, p95 grid time was about 0.09 ms in the open and 0.12 ms in the choke. The choke processes more nearby candidates. These times describe the bare kernel, so compare them with your own standalone run before drawing conclusions about a rendered frame. Read the [benchmark source](../native/tests/crowd_grid_benchmark.cpp) to see its input and sampling loop.

## Add Godot and check parity

Fetch the godot-cpp revision that includes the stable 4.8 API and configure a second build. The Starfall CMake file selects that API explicitly. Replace `/path/to/godot` below with the full command path from your installation. To find it, run `command -v godot` on macOS or Linux, or `$env:GODOT_BIN` in the PowerShell session you set up earlier.

```sh
git init build/godot-cpp
git -C build/godot-cpp fetch --depth 1 https://github.com/godotengine/godot-cpp.git 7d69bf214ce5f4bd2a75ce9047f606bdd536e679
git -C build/godot-cpp checkout --detach FETCH_HEAD
godot --headless --path games/robos-rts --import
cmake -S games/robos-rts/native -B build/starfall-extension -DCMAKE_BUILD_TYPE=Release "-DGODOT_CPP_DIR=$PWD/build/godot-cpp" "-DGODOT_EXECUTABLE=/path/to/godot"
cmake --build build/starfall-extension --config Release --parallel
ctest --test-dir build/starfall-extension -C Release --output-on-failure
```

The build puts `starfall_native.gdextension` beside the library in `build/starfall-extension/Release`. The manifest identifies the platform library and its entry point. Keep the files together. If your Windows build uses a toolchain that links the C++ runtime dynamically, put its required runtime DLLs beside the extension so Godot can load them. The Godot parity script uses the manifest to load the extension and compare ordered neighbors with `SimEngine._nearby_collision_bodies()`. The crossing parity test runs a fixed-input game with the GDScript and native batch backends. It compares exact positions and simulation state at selected ticks. Both checks matter: a correct list of candidate tags is only one requirement for a correct movement solver. See the [native build and parity notes](../native/README.md).

## Trace one candidate query across the bridge

Use the GDScript path as the contract. At tick start the engine has a tag, position, radius and flags for every body. The binding groups them into packed arrays. The C++ `rebuild()` checks that the arrays all have the same length before using corresponding elements to construct bodies. That keeps the tag, position and contact properties on the same row.

Inside the adapter’s `neighbors()` call, the native object makes a body for the querying unit and calls the existing grid. The last steps are:

```cpp
grid_.neighbors(unit, reach_scale, tick, candidates_);
result.resize(static_cast<std::int64_t>(candidates_.size()));
if (!candidates_.empty()) {
    std::copy(candidates_.begin(), candidates_.end(), result.ptrw());
}
```

The resulting array contains stable unit tags, not pointers into Godot dictionaries. Back in GDScript, steering can resolve each candidate against the live state. The engine and the extension still have to agree about the order of those candidates and the updates made mid-tick.

Use [`native/godot/parity.gd`](../native/godot/parity.gd) to study a small mismatch. At the point where it compares results, log the querying tag, simulation tick, range scale and first index where the arrays differ. If the bodies appear in a different order, look at the order in which the correct implementation visits cells and candidates. If a body is missing, compare its contact flags and starting cell to its updated position. That helps you choose between a binding problem, a grid problem and a steering problem before timing changes.

For a deliberate error on a practice branch, insert one duplicate candidate into the result after a nonempty query. The bridge parity check should fail immediately with a short neighbor-list difference. Restore the return value before the crossing parity check. Comparing at the smaller boundary lets you locate the cause without diffing a full match.

## Compare the same match

Use the same Godot executable, display settings and supply for each run of the [co-op supply benchmark](../tests/e2e/coop_supply_benchmark.gd). Close other game windows between runs. Start at 20 supply for a small sample. Repeat at 200 to build the pressure that motivated the movement backends.

```sh
godot --path games/robos-rts --resolution 1280x720 --disable-vsync --script res://tests/e2e/coop_supply_benchmark.gd -- 20 --cross-map
godot --path games/robos-rts --resolution 1280x720 --disable-vsync --script res://tests/e2e/coop_supply_benchmark.gd -- 20 --cross-map --native-crowd "$PWD/build/starfall-extension/Release/starfall_native.gdextension"
godot --path games/robos-rts --resolution 1280x720 --disable-vsync --script res://tests/e2e/coop_supply_benchmark.gd -- 20 --cross-map --native-movement "$PWD/build/starfall-extension/Release/starfall_native.gdextension"
```

Record crossing completion, p95 frame time, steering time and native/fallback tick counts. A lower kernel cost can coincide with similar rendered frame times if drawing or the rest of the simulation dominates. A fallback tick still needs to give the same outcome as the GDScript path. If a scheduled checkpoint diverges, find the first divergent tick and reduce the crowd until you can compare one body’s ordered candidates and position updates.

Here is one rendered run at 20 supply per seat. Each backend finished the crossing in about 63 seconds on the same clock.

| Backend | Steering per tick | Steady p95 frame time |
| --- | ---: | ---: |
| GDScript | 0.73 ms | 10.1 ms |
| Native grid | 0.59 ms | 9.6 ms |
| Native batch | 0.20 ms | 11.2 ms |

The batch saved about half a millisecond of steering work in this example. Its p95 frame time was higher on that run. Measure again at your target army size and look at rendering and frame pacing before choosing a backend. The crossing time shows that all three runs simulated the movement at about the same real-time rate. The full fixed-clock parity test is what checks exact state.

## When it goes wrong

- The extension class never registers. Check the Godot and bindings versions, manifest path and sibling binary.
- Candidate sets match but position parity fails. Compare candidate order, tick-start membership and the order of position write-back.
- Frame time improves while the army takes a different route. Treat the parity failure first and rerun the timing after correcting it.

## Try it yourself

Change the crowd density in the standalone benchmark and keep the crowd size fixed. Explain what changed by looking at the number of candidates each step processes. Then repeat the Godot comparison on an open and a congested crossing. Record the parity result along with the timings.

## Recap

You measured a small native kernel, learned what the adapter must preserve and set up a like-for-like match comparison. Keep the GDScript path as a reference you can run. In the capstone, use the same habit of making a focused change and proving it in a scenario someone else can play.
