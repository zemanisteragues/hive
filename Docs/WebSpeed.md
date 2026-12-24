# Browser playback benchmarks

[Compare the four workloads](WebSpeed.html) · [Read the trial data](WebSpeed.json) · [Earlier native and game measurements](Performance.md)

Open **Try the 100-character player** in the report for a live example. The grid starts only when you open it. Switch between synchronized, ten-phase and independent playback, pause or resume all characters, or tap one to trigger its jump. Closing the panel destroys the players.

## Results on the M4 Mac

Each cell shows median browser CPU time in ms/s followed by extra renderer memory in MiB. These are the measurements for this build on Chrome 159, with 16 GiB RAM and macOS 26.5.1. Lower values are better.

| Workload | Earlier Hive | Current default | Current canvas option |
| --- | ---: | ---: | ---: |
| Synchronized | 664 / 101.7 | 639 / 103.6 | 678 / 75.4 |
| Ten repeating times | 722 / 100.5 | 714 / 100.2 | 727 / 97.1 |
| Independent times | 1,690 / 137.9 | 1,608 / 183.4 | 1,544 / 128.4 |

For a dense grid of independently timed characters, try **canvas from the first copy**. CPU time was 8.7% lower and extra renderer memory was 6.9% lower than the earlier build. In this test the current default increased median renderer memory by 45.5 MiB. Its readings varied from 133.7 to 185.8 MiB. For synchronized playback the canvas option saved 26% of the renderer memory at a small CPU cost. The default CPU change on the ten-phase grid was only 1.1%.

In Pip Patrol, browser CPU time fell from 660.7 to 597.4 ms/s and extra renderer memory from 113.8 to 109.2 MiB. Rive Canvas Lite used 531.7 ms/s and 176.1 MiB. Rive WebGL2 used 554.0 ms/s and 115.4 MiB. All 12 game runs scored 2,400 points, and all 144 jumps were confirmed. Both Rive players used less CPU in this game. This comparison does not rank the runtimes across other games or devices.

On the main thread, the median time to advance 100 independently timed characters fell from 5.3 to 3.8 ms. The 95th percentile fell from 6.8 to 4.7 ms. The ten-phase median fell from 1.5 to 1.3 ms. The synchronized median stayed at 0.5 ms and its 95th percentile rose from 0.5 to 0.6 ms. These are timings of the update calls. They explain why a 28% reduction in update time can coexist with a much smaller change in whole-browser CPU time.

The [lifetime test](../Scripts/check-crowd-lifetime.mjs) mounted and destroyed 12 batches of 100 players, alternating between the default and canvas options. It checked transitions before each removal, then verified the absence of pending animation callbacks. After forced garbage collection, the first and last batches for each mode left six document nodes and zero event listeners. This check covers retained browser objects. It does not establish a bound on GPU memory or peak resident memory.

## Choosing a renderer

The default `mount(host)` uses SVG for the first copy of a clip. Other copies can reuse compiled vector geometry and rendered poses. A game can ask Hive to try canvas for the first copy as well.

```js
import mountPip from "./Pip.js"

const players = Array.from(document.querySelectorAll(".avatar"), (host, i) =>
    mountPip(host, { renderer: "canvas", label: "Player " + (i + 1) })
)
players[0].fire("Jump")

// When the host screen closes
for (const player of players) player.destroy()
```

Each imported module schedules one browser callback for all playing instances, including their crossfades. Starting or resuming a character establishes its own time origin on the next callback. A paused player can still be stepped with `advance(seconds)`. The last pause or removal cancels the callback. Pip Patrol also stops its countdown loop on pause, victory and defeat.

The canvas path reads transform keyframes, times and cubic easing curves from the generated SVG once. It evaluates them without a hidden SVG clock. It can apply animated opacity to a single fill, such as the shadow in Pip’s **Hop**. A shape with both fill and stroke needs compositing and stays on SVG, as in **Listen**. Use `renderer: "svg"` to always use the browser’s SVG renderer. [Web playback details](Web.md) describe the remaining limits.

The browser chooses the canvas backing store. In a prototype we asked Chrome for canvases suited to frequent reads on small grids with high frame reuse. That reduced CPU use in some cases but changed small-scale antialiasing. At a 96-pixel checkpoint the mean per-channel difference reached 2.44 against SVG, above the 1.5 test limit. The released version measured 0.26 at that checkpoint. The benchmark report excludes prototype timings.

## Method

All timed workloads use the previous exported player as the reference. Each grid uses 100 instances of the same artwork, with 96 × 96 backing pixels per tile. The new default and the canvas option use the same JavaScript file. Each variant runs three times in fresh headless Chrome processes, rotating the order across rounds. Each trial measures four seconds after startup. Screenshot comparisons outside the timing window verify movement in every tile.

- **In sync** starts every character at the same time.
- **Ten poses** repeats ten interleaved times with a 125 ms offset between adjacent tiles.
- **Independent times** spaces all 100 clocks at 40 ms intervals through the four-second clip. This tests many poses of one character. Other artwork, device scales or effects can have different costs.
- **Pip Patrol** uses the same game, deal sequence, controls and answer timing across the earlier Hive player, the current one and the two official Rive players. The current game requests canvas on the first copy. The earlier player used its default behavior for that option. Each Rive player runs Hive’s exported Pip.riv. The driver verifies state transitions and scoring, excludes loading and completes all 12 targets.

The separate main-thread test times 100 public `advance(1 / 60)` calls together at each browser callback, with autoplay disabled. Both players use their default renderer. Each of the three workload pairs runs three times with alternating build order. The test keeps the browser process open, creates a fresh page for each trial and records 90 updates after 24 warm-ups. This isolates synchronous work, including any browser stalls inside the calls. Later painting, asynchronous GPU execution and presentation are outside that interval.

Browser CPU is the sum of process CPU seconds divided by wall time, expressed in milliseconds per second. Extra resident memory measures renderer processes relative to a blank page. It excludes GPU process memory. The GPU process CPU column is part of the browser total. A physical device, display capture and power monitor would be needed for claims about delivered frames and battery consumption. Three trials provide limited evidence for small changes.

## Repeat locally

Use the [existing benchmark dependencies](Benchmarks.md#repeat-the-measurements), Chrome and Python 3. Use an otherwise quiet Mac for timing. From the checkout, extract the `baseline` folder from `dist/Hive-WebSpeed.zip` to `.build/web-speed/baseline` if the original files are missing. The ZIP also includes a copy of the measured exports in `current`.

```sh
Scripts/benchmark-web-speed.sh compare
python3 Scripts/build-game-lab.py --reuse-results
node Scripts/check-game-lab.mjs
```

To make a new comparison, preserve earlier results outside `.build/web-speed`, then run `Scripts/benchmark-web-speed.sh capture` before modifying the exports. After changing the Swift exporter or player sources regenerate the examples.

```sh
HIVE_WEB_EXAMPLES="$PWD/Examples" swift test --filter CrowdTests
python3 Scripts/build-patrol.py
python3 Scripts/build-web-demo.py
Scripts/benchmark-web-speed.sh compare
```

The [scheduler test](../Scripts/check-web-scheduler.mjs) checks 100 independently controlled instances, the [transform test](../Scripts/check-transform-sampling.mjs) exercises loop boundaries, and the [small canvas test](../Scripts/check-small-canvases.mjs) compares tiles with an SVG control before and after de-synchronizing. The [playback checks](../Scripts/check-playback.mjs) compare 178 pose pairs against earlier exports and 178 more against SVG, including fractional advances and transition frames.
