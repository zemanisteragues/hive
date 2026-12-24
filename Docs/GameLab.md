# Game lab

These results describe the first game release. See [the current performance report](Performance.html) for the latest runtimes, file sizes and side-by-side measurements.

[Open the interactive comparison](GameLab.html) · [Browse measurements](GameLab.json) · [Earlier lab](Lab.md)

**The result depends on the game.** All three players completed the same nine-character game at about 60 clock updates per second. Rive Canvas Lite used the least CPU on that game. Hive and WebGL2 were within 1 MiB of one another on median renderer memory. Hive used the most CPU of the three in this game. On the 100-character grids, Hive used less CPU and renderer memory than either Rive player. These tests cannot establish a general ranking.

## Pip Patrol

[Play offline](../Examples/PipPatrol/PipPatrol.html). Find the matching badge among nine animated red pandas. Four matches complete a wave, with less time allowed at each of three difficulties. The [web host](../Examples/PipPatrol/game.js) owns game rules, lives and score. Each player owns its animation state machine.

| Median of three complete rounds | Slowest clock | Browser CPU ms/s | Extra renderer MiB | Observed memory range |
| --- | ---: | ---: | ---: | ---: |
| Hive | 60.1 Hz | 634 | 116.6 | 116.6–116.8 |
| Rive Canvas Lite | 60.1 Hz | 425 | 176.5 | 175.0–176.7 |
| Rive WebGL2 | 60.1 Hz | 506 | 115.8 | 114.9–116.1 |

All nine rounds scored **2,400**. The benchmark verified movement in every tile before timing. During play it checked 108 successful Hop responses across 108 selections. All rounds finished in about 14.4 seconds because the driver uses the same input timing. The median 95th percentile callback interval was 16.7–16.8 ms. None of the nine rounds had a measured callback gap above 25 ms.

The [driver](../Scripts/benchmark-patrol.mjs) loads the same game logic, nine 185-pixel tiles and a fixed sequence of targets. Each round begins with nine warm Hello animations. Both adapters skip the initial reset. The driver sends the matching number key after 625 ms and observes the selected state on subsequent browser callbacks. The Rive adapter lets the next runtime tick consume the trigger. Hive consumes it with a zero-time advance. The setup excludes file loading and replay. Rive uses its official 2.61.0 web players with one parsed Hive-exported Pip.riv. WebGL2 shares the offscreen renderer. Hive imports one Pip.js module.

The table uses the repeat run with the simulator closed. The [earlier nine trials](PatrolPilot.json) overlapped other work, including simulator activity and a small CSS change to title spacing and short screens. All nine also completed the same 12 matches. In the earlier run Hive used 566 CPU ms/s, Canvas Lite 454 and WebGL2 559. The WebGL2 renderer memory increase ranged from 46.3 to 119.5 MiB. The repeat used the final CSS and added a check for Hello before every selection. Treat small differences with caution.

Separate browser tests exercise pointer input, touch emulation, timeouts, lost lives, pause, restart and rapid repeat selections. They caught a missed jump when the same panda was picked again before its last jump ended. The game now restarts the pose before firing that trigger.

## Graveyard Dash

[Play offline](../Examples/Dash/Dash.html) · [Edit the levels](../Examples/Dash/README.md) · [Simulator result](../Examples/iOS/Dash-iOS.json)

This is a Hive runner template. It uses editable vector artwork and four animation clips with a fixed-step JavaScript simulation. The macOS editor previews the exported game in WebKit. Collision zones, stage progression and controls belong to the template. The web page and module carry gameplay. A .riv export warns that gameplay is omitted.

| Stage | Stars so far | Score so far | Hearts |
| --- | ---: | ---: | ---: |
| Moonrise | 10 | 2,500 | 3 |
| Crooked Grove | 22 | 5,550 | 3 |
| The Last Gate | 36 | 9,150 | 3 |

The [real-time Chrome run](../Scripts/benchmark-game.mjs) used keyboard events and the page's own clock. It took **48.35 seconds** at 59.96 clock updates per second, with a 16.8 ms 95th percentile gap and no gap over 25 ms. No equivalent Rive version of this runner was measured.

The [player checks](../Scripts/check-game.mjs) cover 150 combinations of authored patterns, speeds and update rates, eight incorrect inputs, independent embeds, pause on focus loss, keyboard, simulated touch, losing and replaying. A maximum-size run completed 320 encounters across eight stages with 256 stars. Other checks cover five consecutive collisions, healing and 30 loss/restart cycles. WebKit also completed an edited two-obstacle course at maximum speed. The iPhone 15 simulator ran the three default stages using synthetic inputs and stepped time in WKWebView. Native SwiftUI playback of Pip passed separately. Physical-device battery life and touch latency remain unmeasured.

The editable project is 41,816 bytes. The standalone page is 203,772 bytes and the ES module is 203,157 bytes, or 51,425 bytes after gzip. These sizes include the original vector artwork. The browser files also include the player and game logic.

## Scaling and remaining gaps

The updated 100-character results are medians from three launches per engine and scenario.

| 100 Pips | In sync Hz | Extra MiB | CPU ms/s | Staggered Hz | Extra MiB | CPU ms/s |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Hive | 60.0 | 103.0 | 730 | 60.0 | 101.1 | 715 |
| Rive Canvas Lite | 48.3 | 632.6 | 1,771 | 47.3 | 641.2 | 1,761 |
| Rive WebGL2 | 60.0 | 135.8 | 1,228 | 60.0 | 140.0 | 1,207 |

The [earlier Hive grid](Lab.md) used 440.1 MiB and 1,294 CPU ms/s at 100. [Shared web drawing](WebChanges.md) reduced these by 76.6% and 43.6%. The compressed Pip module grew by 2,207 bytes. For the staggered test each of ten columns resumed 96 ms after the previous column. Screenshots confirmed different poses across columns and movement in all 100 tiles. These ten groups do not simulate 100 unique character rigs. Each player also passed 18/18 input checks while a second instance stayed in its original state.

- [Wind controls](LiveRig.md) matched 240/240 web poses, up from 60/240. The fix covers fully weighted vectors sharing a fixed rotation origin. General live mesh solving and arbitrary web scripts remain open.
- [Rive imports](InteropChanges.md) improved from 4 to 8 of 14 reference-loadable files. One opened cleanly. Seven had warnings and six failed. Stroke trimming remains the largest measured image difference.
- The editor has a configurable runner template. Pip Patrol demonstrates a different game built by a JavaScript host. A general game editor, gameplay export to Rive and native game runtimes are outside these tests.

## Method and reproduction

All web comparisons ran on a 16 GB M4 Mac with macOS 26.5.1 and Chrome 159.0.8154.113. Each trial uses a fresh browser. Engine order rotates across three trials. Renderer memory is the increase in summed resident memory over a blank tab for the same renderer PIDs, excluding GPU process memory. CPU is the sum across the test browser's processes per wall-clock second. It may exceed 1,000 ms/s. Clock changes and occasional screenshots cannot count physical display frames. No power measurements were taken.

Use [the benchmark setup](Benchmarks.md#repeat-the-measurements). These commands rebuild the exports, check both games and collect the report inputs. Run benchmarks one at a time with minimal background activity. The HTML reads its measured tables from the JSON snapshot. Recheck written conclusions when replacing the measurements.

```sh
Scripts/export-dash.sh
python3 Scripts/build-patrol.py
node Scripts/check-game.mjs
node Scripts/check-patrol.mjs
node Scripts/check-crowd.mjs
xcrun swift Scripts/check-modules.swift
export HIVE_LAB_DIR=.build/after
node Scripts/benchmark-grid.mjs
node Scripts/benchmark-grid.mjs --stagger
node Scripts/benchmark-interaction.mjs
node Scripts/benchmark-game.mjs
node Scripts/benchmark-patrol.mjs
python3 Scripts/build-game-lab.py
node Scripts/check-game-lab.mjs
```

For simulator setup see [iOS](iOS.md). The original lab measurements remain separate.
