# WebKit playback experiment

These results compare the Hive 0.4.0 release with the WebKit changes on this branch. This follow-up is separate from the [published release measurements](https://hive.vimanyusharma.com/benchmarks).

The test mounted 1,000 individually controllable players in a 960 × 960 viewport. They started the same clip at the same time, with 30 × 30 backing pixels per tile. The optimization shares a CSS canvas only while the poses and backing sizes agree. Other content or start times may see different results.

## Results

| Autoplay | Build | Browser CPU ms/s | Clock updates/s | First callback ms |
| --- | --- | ---: | ---: | ---: |
| Unrestricted | 0.4.0 | 1,175.6 | 16.07 | 6,662 |
| Unrestricted | WebKit branch | 1,061.0 | 74.93 | 401 |
| 10 Hz target | 0.4.0 | 767.1 | 9.98 | 6,661 |
| 10 Hz target | WebKit branch | 637.8 | 9.99 | 401 |

Browser CPU time fell 9.7% during unrestricted playback and 16.9% at the 10 Hz target. Clock changes measure how often playback time advanced. They cannot establish displayed frame rate, battery savings or performance on an iPhone.

Each number is the median of three fresh headless Playwright WebKit 27.2 launches on one Apple M4 Mac with 16 GiB RAM and macOS 26.5.1. The two versions alternated order. Each run used a 500 ms warm-up and three seconds of sampling. macOS process counters cover the browser and its content, networking and GPU services. CPU time excludes work on the GPU hardware and can exceed 1,000 ms/s across CPU cores. The first callback interval includes loading the local module, mounting players and waiting for a browser callback. It does not measure presentation latency.

Every tile had to change between screenshots taken outside the timing window. Separate tests compare composed pixels at 1× and 2×, exercise pointer input and check that pausing one player leaves other clocks independent.

## Repeat the test

Install the [test dependencies](../Benchmarks.md#repeat-the-measurements). Use the [WebKit test commands](../WebChanges.md#repeated-poses-in-webkit) with `git show v0.4.0:Examples/Pip/Pip.js` saved to a file as the baseline. Run the tests separately on an idle Mac.

[Unrestricted trial data](crowd-updates-players-webkit.json) · [Capped autoplay data](crowd-updates-capped-webkit.json)
