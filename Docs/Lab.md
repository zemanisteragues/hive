# Hive and Rive runtime lab

This is the earlier baseline. The [game lab](GameLab.md) retests character grids, adds two playable games and links to updated mesh and import measurements.

[Interactive results](Lab.html) · [Raw observations](Lab.json) · [Earlier single-scene test](Benchmarks.md)

This suite tests six questions raised by the first comparison. The nine categories on [Rive's use cases page](https://rive.app/use-cases) describe different products and platforms. The report maps component tests to those categories and identifies the untested parts. None of these experiments establishes that an engine is suitable for safety-critical instrumentation, live broadcast or a production game.

## What changed from the first benchmark

The first benchmark played one exported timeline. The larger comparison also exercises many characters, state machines, bone-driven meshes, numerical UI data and Rive files authored elsewhere. The Hive and Rive web players received exports from the same Hive source, except in the independent file test. The measurement scripts do not require changes to the production player.

### Character grids

Each trial used a fresh Chrome process with hardware acceleration and a 960 × 960 viewport at device scale 1. Each visible tile contained one 96 × 96 instance of Pip in the Hello state. All instances animated concurrently. The test reused one Hive module or one [parsed Rive file](https://rive.app/docs/runtimes/web/caching-a-rive-file) per page. Rive WebGL2 used the [shared offscreen renderer](https://rive.app/docs/runtimes/web/rive-parameters) to avoid exhausting browser contexts. Both Rive packages were pinned to 2.61.0.

Three rounds rotated the sizes and the order of the players. Each of the 27 trials started from a blank page. After all clocks advanced and a 500 ms warm-up elapsed, the observer checked changes to each animation clock on every browser animation callback for at least four seconds. It recorded update rates, long gaps and p95 intervals. These are clock readings. Screenshots at least 630 ms apart after timing confirmed movement in every tile. The screenshots cannot establish the number of distinct frames physically presented.

The reported values are medians of trial measurements. CPU time sums all test Chrome processes per wall-clock second. It can exceed 1,000 ms/s on a multicore computer. Renderer RSS is the difference between the blank page and the end of playback summed over the same renderer PIDs. These estimates exclude device GPU work and GPU process memory. OS memory pressure, shared memory, runtime caches and other applications can affect results. No power-use ranking follows from these figures.

### Interactive behavior and live data

The pointer test runs three sequences per engine, with two separately mounted Pips. Each sequence checks enter, click, completion while hovered, leave, a direct trigger and completion while outside. The second instance must stay in Hello. The test measures correctness without asserting precise input latency.

The original Lock in timing game provides a dial, timer, score and boost display. Its host supplies four numerical inputs and two triggers. The Hive state machine decides whether an attempt lands in the 40–60 target range. Scripts replay 3,600 steps at a simulated 60 Hz without waiting for wall time. At each step, the native test checks one rotation plus the width and horizontal position of three bars. The web test reads the matching SVG attributes. The Rive test sends the same inputs and reads state changes and the actual speed node rotation. Hive's exporter reported omitted input bindings and text. The exported graph retained the decisions but lacked the live dial. This result describes Hive's exporter.

### Mesh deformation

The native test renders 1, 10, 50 and 100 synthetic flag meshes using optimized Swift and C++ code. Each flag has an 8 × 8 grid of cells, 16 nested bones and two influences per vertex. An independent calculation verifies the vertices. Per count, 12 warm-up frames precede 180 timed frames. Sampling, layout, mesh deformation, scene construction, drawing and flushing are included. The 960 × 600 offscreen Core Graphics context excludes editor and display overhead.

The delivery check searches the single flag's exported SVG for the 60 reference paths at two wind settings. It also compares 60 rendered frames in Rive Canvas Advanced. Hive bakes a static pose into the Rive file and samples the default animation into the JavaScript module. Since the live rigs differ, these numbers cannot rank the speed of Hive against a native Rive rig.

### Mobile and memory

The phone test uses a touch-enabled 390 × 844 Chrome viewport, device scale 3, a 390 × 219 CSS pixel stage and 4× emulated CPU slowdown. The Apple M4 GPU remains active. Each player gets three trials of at least 6.4 seconds after 800 ms of warm-up. The separate memory test was running concurrently. This is desktop Chrome emulation. No native mobile, hardware energy or battery-life result was obtained. Xcode listed the paired phone as unavailable, and a disposable simulator ran out of disk space while building the host.

The offline Mobile-Lab.html file in the ZIP includes the three players, a still-image baseline and longer test durations. For a physical comparison, keep brightness and device settings constant, alternate order, allow cooling, and repeat unplugged. Treat percentage readings as coarse estimates and discard interrupted runs. Measure subtle differences with a device energy profiler.

The five-minute memory screen uses one Chrome process per engine running concurrently. Each keeps a single character alive through 100 hover, jump and exit cycles while mounting and removing a second instance. Every ten cycles the test checks cleanup, requests garbage collection, and samples DOM nodes, listeners, live JS heap, buffers and renderer RSS. The first minute allows warm-up. JS heap excludes most native, WASM and GPU allocations. Transient memory pressure from other workloads makes RSS especially noisy. Neither this duration nor these counters can rule out slower leaks.

### Independent Rive compatibility

The test fetches 15 small [upstream runtime fixtures](https://github.com/rive-app/rive-runtime/tree/8f62ac2b48e5742f29d8db31fd52f4f02baebd70/tests/unit_tests/assets) at a fixed revision. It includes buttons, state machines, interpolation, inverse kinematics and trim effects. This is a targeted selection, with no claim of population representativeness. The reference is the official Canvas Advanced 2.61.0 runtime under Node with a local Canvas implementation. One sample failed to load there and is excluded from the denominator. For each matched raw timeline on the first artboard the suite compares 16 samples, including repeated timestamps on very short timelines. It also exercises reference inputs for two examples whose graphs did not survive import. See the JSON for source URLs, loader errors, warnings and per-clip pixel differences.

## Repeat locally

Use macOS, Node.js, Chrome, Python 3, Swift 6 and the [isolated npm setup](Benchmarks.md#repeat-the-measurements). From the repository root run the commands below. The upstream fixture check requires an internet connection. The other tests use local files. Run the grid test without competing workloads. The report builder includes the saved earlier single-chase measurements.

```sh
node Scripts/benchmark-grid.mjs
node Scripts/benchmark-interaction.mjs
node Scripts/benchmark-soak.mjs
node Scripts/benchmark-mobile.mjs
Scripts/benchmark-rig.sh .build/web-bench
Scripts/benchmark-telemetry.sh
Scripts/external-rive.sh
python3 Scripts/build-lab.py
```

Each browser test supports `--smoke` for a short validation. The full reports use the unsuffixed files in `.build/comparison`. The Python command writes Docs/Lab.html, Docs/Lab.json and dist/Runtime-Lab.zip with the portable reports, phone test, timing game and two editable Hive fixtures. The command rebuilds the data tables. Recheck written conclusions before sharing a new run.
