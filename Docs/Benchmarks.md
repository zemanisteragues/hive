# Hive and Rive web benchmarks

For multiple players, live input, mobile emulation and file compatibility, see the [extended runtime lab](Lab.html) and [test methods](Lab.md).

[Explore the comparison](Benchmarks.html) or [inspect the measurements](Benchmarks.json). The animation is [Midnight Sprint](../Examples/Chase/README.md), a 960 × 540 chase with 192 frames at 30 fps. [Pip](../Examples/Pip/README.md) adds a second size comparison for an interactive character with three clips.

Hive authored both scenes and produced both sets of exports. Rive's official web players ran the exported `.riv` files. Neither file went through Rive's editor, which could yield different sizes. An editable HivePack and a [Rive runtime export](https://rive.app/docs/editor/exporting/exporting-for-runtime) serve different purposes.

## Download size

All sizes below are bytes. The JS column includes Hive's player and the artwork. The last column assumes a shared Rive player is already available, and the new animation still needs downloading.

| Scene | HivePack on disk | Hive JS on disk | Rive file on disk | Hive JS gzip | Rive file gzip |
| --- | ---: | ---: | ---: | ---: | ---: |
| Midnight Sprint | 67,264 | 293,974 | 175,065 | 45,864 | 57,518 |
| Pip | 7,682 | 102,394 | 17,512 | 13,429 | 7,489 |

For a new visitor, add 511,422 bytes for Rive Canvas Lite or 1,352,276 for Rive WebGL2 once per site bundle. For repeat visits with the same animation cached too, neither player needs a new copy of that animation. The report's cached scenario always assumes new artwork.

Each file uses gzip level 9 separately. The comparison uses the published packages without bundler optimizations. It counts the main JS and WebAssembly files and excludes fallback builds, host HTML, HTTP headers and app integration code. Chrome's encoded response sizes were checked for the three chase players. Pip's totals and cached scenarios use the file sizes directly. [Rive's runtime guide](https://rive.app/docs/runtimes/web/web-js) describes the different capabilities of its packages.

Each standalone Hive module embeds its player and one SVG per timeline. A shared player and reuse of artwork across clips are worth testing for multi-animation sites. Pip is the example where Rive's smaller incremental download matters.

## Midnight Sprint results

The table shows medians across six fresh launches per player on an Apple M4 with 16 GiB of memory, macOS 26.5.1 and Chrome 159.0.8154.113. Both Rive browser packages were version 2.61.0.

| Player | First update | Clock updates/s | Chrome CPU time per second | Renderer RSS increase |
| --- | ---: | ---: | ---: | ---: |
| Hive SVG | 14.6 ms | 60.0 | 329 ms | 39.9 MiB |
| Rive Canvas Lite | 77.9 ms | 60.0 | 330 ms | 106.0 MiB |
| Rive WebGL2 | 102.3 ms | 60.0 | 332 ms | 77.8 MiB |

None of the 6,930 observed intervals exceeded 25 ms. CPU ranges overlapped substantially. The spread within each player was much larger than the differences between their medians. The material differences in this test were download size, local startup and renderer memory.

The separate pixel comparison covered 99,532,800 pairs. Mean absolute error across RGB channels was 0.491 on a 0–255 scale. In 99.42% of pixel pairs, all three channels differed by at most 10.

## Playback method

- Each of six rounds starts a fresh headless Chrome process per player, with a separate temporary profile. The rounds cover all six possible player orders. Each process renders one animation in a 960 × 540 browser viewport at device scale 1. The results include the browser version and GPU configuration.
- First update measures elapsed time from initiating the local requests to observing the first positive playback advance. The Rive script, WASM and animation load concurrently. Startup excludes opening Chrome, page navigation and real network latency. OS disk and driver caches may persist.
- After 800 ms of warm-up, each trial measures at least 6.4 seconds of autoplay. An observer checks Hive's playback time or Rive's advance events on each animation callback. Clock changes measure update cadence. The browser can interpolate beyond the 30 fps source rate. A clock update does not guarantee a presented frame.
- CPU is cumulative Chrome process CPU time divided by wall time, including the host-side work of Chrome's GPU process. Device GPU time and power consumption were not measured. RSS is the change in summed Chrome renderer resident memory between the blank page and the end of playback. Shared pages, caches and allocator behavior affect this estimate. It excludes the browser and GPU processes. Each run checks that the renderer process set stays stable.
- The independent pixel test renders every exact frame from the editable HivePack with native Hive and from the corresponding Rive file using Canvas Advanced under Node. It compares all three RGB channels at every opaque pixel. The browser SVG and WebGL2 paths are outside that pixel test.

The [feature inventory](Coverage.md) separately tracks grouped workflows. Counts are internal labels. This animation has one timeline and cannot test complex state machines, network collaboration or arbitrary Rive files.

## Repeat the measurements

On macOS with Swift, Chrome, Python 3 and Node.js installed, run the following from the repository root. Test packages are installed under the ignored build directory. The visual test writes 192 PNGs there. Close heavy applications before timing.

```sh
mkdir -p .build/web-bench
npm install --prefix .build/web-bench --no-fund --no-audit --ignore-scripts --save-exact \
  playwright-core@1.65.2 @rive-app/canvas-lite@2.61.0 @rive-app/webgl2@2.61.0 \
  @rive-app/canvas-advanced@2.61.0 @napi-rs/canvas@1.2.1
Scripts/check-chase-fidelity.sh .build/web-bench
node Scripts/benchmark-web.mjs
python3 Scripts/build-benchmarks.py
```

Use `node Scripts/benchmark-web.mjs --smoke` for one short trial per player. This writes a separate smoke result. The full run records per-trial data in `.build/web-bench/results.json`. The Python command updates the portable HTML and JSON snapshots in Docs. Check the prose and static size table if you change the artwork or runtimes.
