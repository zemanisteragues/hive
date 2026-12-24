# Hive performance update

[Latest web results](WebSpeed.html) · [Open this report](Performance.html) · [Inspect all trials](Performance.json) · [Earlier game lab](GameLab.md)

This report preserves the first optimization pass. The newer [browser comparison](WebSpeed.md) uses the end of this pass as its baseline.

The largest improvements were in native mesh rendering and repeated character poses across a web page. Fully synchronized playback used slightly more CPU. Measurements below use paired builds on the same 16 GB Apple M4 Mac running macOS 26.5.1.

## What changed

- **Native drawing** now evaluates a shared bone's transform once per pose. The renderer reuses grid crossings and interpolation weights when the source outline and mesh dimensions match. At 100 flags, median frame time fell from 4.740 to 1.325 ms. [Four paired runs](NativePerformance.md) verified exact rendered pixels for all four fixture sizes. This is an offscreen Core Graphics test.
- **Repeated web characters** can copy a matching pose from a live canvas drawn earlier in the same clip. A player with a unique pose draws directly into its own surface. Matching requires the same time and both pixel dimensions. Each source is removed from the index before a repaint, resize or unmount. This replaces a separate shared bitmap that held only the last pose.
- **Graveyard Dash** shares repeated matrix values across parts, exports only the layer identifiers the controller needs, and reuses scenery through SVG references. The player skips unchanged transforms and stops requesting animation frames on paused and settled screens. Its JS module shrank from 203,157 to 168,289 bytes, a 17.2% reduction. Gzip size fell from 51,425 to 47,337 bytes. The optimized Pip player added 241 bytes after gzip.

## Web measurements

Each entry is the median of three fresh browser runs per build. CPU time sums the Chrome processes for that trial. Values above 1,000 ms per second are possible when several cores are active. Memory is the increase in resident memory of the renderer processes over a blank tab and excludes GPU process memory.

| Workload | Earlier CPU ms/s | Current CPU ms/s | Earlier MiB | Current MiB |
| --- | ---: | ---: | ---: | ---: |
| Pip Patrol | 758 | 669 | 117.0 | 113.6 |
| 100 characters with ten interleaved phases | 2,042 | 691 | 151.0 | 100.8 |
| 100 synchronized characters | 643 | 668 | 102.8 | 101.8 |

Both grids stayed at about 60 clock updates per second, with motion confirmed in every tile. The mixed grid repeats ten distinct times in row order, 125 ms apart. It stresses the case where a matching frame has been drawn, but other frames were drawn more recently. The previously published staggered test resumed in groups of ten, which could also group browser callbacks. Neither scenario represents 100 unique rigs. The synchronized grid used **4% more CPU** in this run. Small changes deserve repeat measurements.

All twelve complete Pip Patrol rounds scored 2,400 points, with all 144 jump responses confirmed. The current Hive CPU result ranged from 539 to 749 ms/s. Rive Canvas Lite used a median 541 ms/s and Rive WebGL2 used 610 ms/s on the same game. Both used the same Hive-exported Pip.riv in the official 2.61.0 web runtimes. Hive's median was about 12% lower than the earlier Hive build. The range and sample size limit how far that result generalizes.

Graveyard Dash finished both full keyboard-driven runs in 48.35 seconds with 36 stars, three lives and 9,150 points. Both averaged 59.96 clock updates per second with no gaps above 25 ms. Browser CPU time increased from 264 to 444 ms/s in this single run per version. Renderer memory increased from 379.7 to 381.2 MiB.

A second test compared two pairs per stage, alternating the build order. Each trial used a fresh page in the same Chrome process. After 45 warm-up steps, the driver advanced the simulation by 1/60 second for each of 300 display callbacks. All six pairs reached identical game states. Median browser CPU time fell from 412.6 to 399.4 ms/s, with the newer build using less CPU in four of six pairs. The full-game and short tests disagree, so the CPU effect remains inconclusive. The smaller export and 32.6% reduction in SVG attribute writes were reproducible. Screenshots matched exactly at all 34 checkpoints.

Clock rates cannot establish actual display refresh, power draw, or performance on a physical phone.

## Reproduce

Install the [existing benchmark dependencies](Benchmarks.md#repeat-the-measurements) and use Chrome, Swift 6.2 and Python 3. Keep other workloads light. The performance ZIP includes the reference exports and original native source files for these measurements. Unzip it into a scratch folder such as `.build/reference`. Start with a fresh `.build/speed` directory to keep earlier measurements separate.

```sh
mkdir -p .build/speed
cp -R .build/reference/baseline .build/speed/
export HIVE_RIG_NATIVE_ONLY=1
HIVE_RIG_REFERENCE_SOURCE="$PWD/.build/reference/original-native" \
  HIVE_RIG_OUTPUT="$PWD/.build/speed/native/before" Scripts/benchmark-rig.sh
HIVE_RIG_OUTPUT="$PWD/.build/speed/native/after" Scripts/benchmark-rig.sh
python3 Scripts/compare-native.py
Scripts/benchmark-speed.sh compare
```

For future web work, `Scripts/benchmark-speed.sh capture` saves the current exported modules before changing them. Regenerate the exports after edits with `HIVE_WEB_EXAMPLES="$PWD/Examples" swift test --filter CrowdTests`, `Scripts/export-dash.sh` and `python3 Scripts/build-patrol.py`. The compare command needs no simulator or network access once its dependencies are present. Without a new native run, the builder includes the archived native measurements and marks their source in the JSON.

The [playback regression test](../Scripts/check-playback.mjs) compares Pip, Chase and Kite, including 120 Hz advances and independent half-step clocks. The [runner comparison](../Scripts/check-dash-render.mjs) checks game state and actual pixels across the three stages. The [crowd tests](../Scripts/check-crowd.mjs) cover high-DPI rendering, resizing, pointer targets, frame reuse, independent clocks and cleanup.
