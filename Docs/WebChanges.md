# Repeating a web character

[Latest browser measurements](WebSpeed.html) · [Reproduce the comparison](WebSpeed.md)

## Earlier results

For 100 synchronized copies of Pip, the median increase in Chrome renderer memory fell from **440.1 MiB to 103.0 MiB**. Each copy in the [first grid test](Lab.md#character-grids) built and sampled its own animated SVG tree. The [module](Web.md) shares work across copies imported from the same file. Across three trials per version, Chrome CPU time fell from 1,294 to 730 ms per wall-clock second. Both versions recorded 60 clock updates per second. See the [new comparison](GameLab.md) for the other grid sizes and Rive results.

## What is shared

By default the first player of a clip uses browser SVG. When a second player enters the same compatible clip, Hive switches the first player to Canvas at its existing time. Both use a shared set of vector paths, fills and strokes. A player explicitly mounted with `renderer: "svg"` stays on SVG and does not count toward the switch. The canvas renderer reads the exporter’s key times and easing curves once and evaluates each transform at the player's exact time. Each canvas matches the container and device pixel ratio.

Hive indexes the canvases it has already drawn for this clip. An exact match on elapsed time and both backing dimensions lets a peer copy a visible canvas. Otherwise Hive draws directly into the requesting canvas. It removes a source from the index before resizing, repainting or destroying that source. The index holds references to live canvases. It does not retain a sequence of previous bitmaps. This helps when many different phases repeat across a crowd. See [the current measurements](WebSpeed.html).

Each player keeps its own inputs, clock, state transitions, accessible label and pointer listeners. A pointer hit uses the transforms at that player's time, including after another player has advanced.

Use `player.destroy()` on unmount. Destroying the last player releases the shared clip. Pass `{ renderer: "svg" }` when mounting to keep a separate SVG tree, for example when enlarging a player with a CSS transform. Pass `{ renderer: "canvas" }` to try canvas even on the first copy.

For a synchronized crowd with no separate hit targets, [`mount.grid`](Web.md#draw-a-synchronized-grid) repeats one tile over a single canvas. It has one timeline and one accessible label for the whole group.

## When to expect a benefit

Repeated characters of the same size playing in sync have the most reuse. Pip's **Hello** and **Hop** qualify. The shadow in **Hop** has a single animated fill opacity. **Listen** fades a shape with a stroke as well as a fill, which needs SVG compositing. The module keeps SVG for boards with live property bindings and clips with masks, filters, blend modes, animated paths, text, images, radial gradients or group opacity. The standalone character HTML page always uses SVG.

Large canvases consume memory proportional to their backing pixel count. A crowd with many different motions or sizes can have different performance from the grid. The helper also increases download size. [Pip.js](../Examples/Pip/Pip.js) grew from 15,877 to **17,194 bytes** with `gzip -9cn` in this pass. The editable project remains 7,682 bytes.

## What was checked

On an Apple M4 with macOS 26.5.1, the tests compared animated copies from the same module with the browser's SVG rendering. Lower error means a closer match. Values are mean absolute differences per RGB channel on a 0–255 scale.

| Browser | Measurement | Observed error |
| --- | --- | ---: |
| Chrome 159.0.8154.113 at 1× | 320 × 320 pixels, six comparisons | 0.068–0.074 |
| Chrome at 2× | 640 × 640 pixels, six comparisons | 0.042–0.044 |
| Chrome, 100 staggered clocks | 96 × 96 pixels, six spot checks | 0.278 maximum |
| macOS WebKit | 96 × 96 samples after advancing to 0.85 s | 0.236 |

The Chrome check compares five poses across a loop boundary, then advances a third copy independently and verifies that its image diverges. It exercises resizing while paused, letterboxed hit targets, hover, click, play, pause, reset, forced SVG, removal of a frame source and repeated cleanup. WebKit also confirms that the second copy stays still until explicitly advanced. These comparisons cover Pip's greeting, with small differences at antialiased edges possible on other devices.

A separate visual test mounts 100 paused copies at 40 ms intervals across the four-second clip. The reference SVG advances to the times of six different tiles while the others stay paused. This checks that the shared renderer can show different poses simultaneously. The [game lab](GameLab.md) also measures throughput and memory with ten staggered groups.

## Reproduce

From the repository root, install the [isolated browser test dependencies](Benchmarks.md#repeat-the-measurements). The first command below refreshes just the browser exports for Pip, Chase and Kite from their checked-in HivePack files. The last command times the three engines in fresh Chrome processes. Run it without other heavy workloads.

```sh
HIVE_WEB_EXAMPLES="$PWD/Examples" swift test --filter CrowdTests
node Scripts/check-crowd.mjs
xcrun swift Scripts/check-modules.swift
HIVE_LAB_DIR=.build/after node Scripts/benchmark-grid.mjs
```

The grid checks clock updates and verifies motion in every tile using screenshots taken outside the timing window. It excludes GPU process memory from renderer RSS. Clock updates alone cannot establish how many frames reached the display.
