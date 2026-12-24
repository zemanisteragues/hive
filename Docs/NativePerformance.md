# Native Wind benchmark

Hive's native player rendered animated flags into a 960 × 600 Core Graphics bitmap on an Apple M4, macOS 26.5.1, Swift 6.2.4. Each flag has 16 animated bones and an 8 × 8 mesh with two influences per vertex. The largest run exercised 1,801 layers and 8,100 vertices. The test includes clip sampling, script input, layout, skinning, drawing and flushing. Display presentation, editor UI, web playback and Rive are outside this measurement.

## Frame times in milliseconds

| Flags | Median before | Median after | p95 before | p95 after | Median speedup |
| ---: | ---: | ---: | ---: | ---: | ---: |
| 1 | 0.082 | 0.047 | 0.087 | 0.050 | 1.76× |
| 10 | 0.513 | 0.173 | 0.533 | 0.183 | 2.96× |
| 50 | 2.403 | 0.698 | 2.516 | 0.718 | 3.44× |
| 100 | 4.740 | 1.325 | 4.882 | 1.387 | 3.58× |

[Measured results and frame digests](NativePerformance.json) come from four paired runs alternating which build ran first. The table takes the median of each build's four medians and four 95th percentiles. Each run warms up for 12 frames and measures 180. A separate check compares 60 frames against scalar forward kinematics and hashes the rendered RGBA frames. All four sizes produced identical pixels across builds. The largest vertex deviation after optimization was below 5 × 10⁻¹³ artboard units.

## What changed

The mesh solver reuses the scene's layer index and computes each required world transform once per pose. The renderer reuses the grid crossings and triangle weights for identical source outlines. It still evaluates the current vertices every frame. A change to source geometry or grid dimensions selects a fresh outline. The cache is limited to 256 entries and a 4 MiB budget for command arrays and path strings.

## Repeat

Run from the project root. The native-only mode leaves the original comparison files in place.

```sh
swift test --filter 'MeshCacheTests|MeshTests|LiveRigTests'
HIVE_RIG_NATIVE_ONLY=1 HIVE_RIG_OUTPUT="$PWD/.build/speed/native/after" Scripts/benchmark-rig.sh
python3 Scripts/compare-native.py
```

The first two commands work independently. The last requires a saved `.build/speed/native/before/rig-benchmark` built with the same benchmark script and pre-optimization sources. It writes individual runs and `summary.json` under `.build/speed/native` and fails on a pixel mismatch. Run without other CPU-intensive work.
