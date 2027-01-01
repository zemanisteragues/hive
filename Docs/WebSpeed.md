# Browser playback benchmarks

[Compare the four workloads](WebSpeed.html) · [Read the trial data](WebSpeed.json) · [Earlier native and game measurements](Performance.md)

Open **Try the 100-character player** in the report for a live example. The grid starts only when you open it. Switch between synchronized, ten-phase and independent playback, pause or resume all characters, or tap one to trigger its jump. Closing the panel destroys the players.

## Results on the M4 Mac

These archived trials predate automatic Canvas promotion, synchronized grids and the new Pip Patrol idle cap. See [the current renderer options](Web.md#control-playback-cost) and [the paired test commands](#compare-playback-and-cpu-locally).

Each cell shows median browser CPU time in ms/s followed by extra renderer memory in MiB. The comparison ran in Chrome 159, with 16 GiB RAM and macOS 26.5.1. Lower values are better.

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

The default `mount(host)` starts on SVG. When a second player uses the same compatible clip, both switch to Canvas and can reuse compiled vector geometry and rendered poses. A game can ask Hive to try Canvas immediately.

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

## Compare playback and CPU locally

Install the [benchmark dependencies](Benchmarks.md#repeat-the-measurements). The commands below compare the current export with the last build before automatic Canvas promotion. They write local JSON reports under `.build/comparison` and leave published results untouched.

```sh
mkdir -p .build/comparison
export HIVE_PIP_BASELINE="$PWD/.build/comparison/previous.js"
git show e41d63a:Examples/Pip/Pip.js > "$HIVE_PIP_BASELINE"
node Scripts/benchmark-crowd-updates.mjs
node Scripts/benchmark-crowd-updates.mjs --matched
node Scripts/benchmark-patrol.mjs --paired --adaptive
```

The [crowd benchmark](../Scripts/benchmark-crowd-updates.mjs) checks that the asset payloads match. It runs three rotated rounds with 1,000 visible 30 × 30 tiles and a partial final row. The first two variants mount 1,000 individual players at the same time. The third repeats a single timeline on [one canvas](Web.md#draw-a-synchronized-grid). Only use the third variant when one shared pose and no per-character interaction are acceptable. Screenshots outside the timed interval verify that each occupied tile changes.

The first command measures unrestricted playback. The second requests 30 manual steps over three seconds for each variant. Compare achieved rates alongside browser CPU time in ms per wall-clock second. Values above 1,000 are possible across multiple cores. Playback clock changes do not verify displayed frames, and CPU time alone cannot establish battery savings.

Two further paired tests cover pages outside the crowd and the browser editor. The [workload test](../Scripts/benchmark-player-workloads.mjs) compares 100 independently timed players, 100 synchronized players, one visible player, and players and a grid mounted 3,000 pixels below the viewport. The [editor test](../Scripts/benchmark-studio-playback.mjs) plays the Windows probe scene at 240 and 500 layers in two copies of Studio, at full speed and with Chrome's 4× CPU throttle. It reports update rate and main-thread time per update in headless Chrome on the host. It says nothing about WebView2 or Windows.

```sh
node Scripts/benchmark-player-workloads.mjs
mkdir -p .build/comparison/previous
git archive 1dee9ae Studio | tar -x -C .build/comparison/previous
HIVE_STUDIO_BASELINE=.build/comparison/previous/Studio node Scripts/benchmark-studio-playback.mjs
```

For Firefox and WebKit, keep the baseline variable above and install the matching Playwright browser builds. Run each test alone on macOS.

```sh
.build/web-bench/node_modules/.bin/playwright-core install firefox webkit
HIVE_BROWSER=firefox node Scripts/benchmark-crowd-updates.mjs
HIVE_BROWSER=webkit node Scripts/benchmark-crowd-updates.mjs
```

Chrome reports CPU through the DevTools Protocol. Firefox and WebKit use macOS `ps` counters for the browser processes, including the separate WebKit content, GPU and network services. The benchmark rejects samples if the measured process set changes. Close any other Playwright WebKit sessions first. Compare builds within each browser. The Playwright WebKit build cannot establish results for Safari on an iPhone.

The [Patrol comparison](../Scripts/benchmark-patrol.mjs) runs the same seeded game uncapped on the previous player and at 30 idle and 60 active updates per second on the current player. It checks all twelve jumps and the final score. Omit `--adaptive` to compare both runtimes with uncapped playback. Cross-engine comparisons always use each engine’s native callback rate.
