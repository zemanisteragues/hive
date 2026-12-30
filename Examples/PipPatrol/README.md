# Pip Patrol

Open [PipPatrol.html](PipPatrol.html) directly in a browser. The game works offline with no external assets or audio.

Match the badge on the mission card to one of nine red pandas. Tap a tile or use the number keys **1–9** in reading order. **Enter** starts a patrol or replays it. Press **P** or **Escape** to pause and resume. Switching tabs pauses the game.

Each wave has four targets. The first gives you 5 seconds per find, the next 3.5 seconds and the last 2.3 seconds. Hits award 100, 200 and 300 points respectively. Mistakes and timeouts cost one of three lives. Find all twelve for a score of 2,400.

## How the game uses Hive

[game.js](game.js) imports the exported [Pip module](../Pip/Pip.js) once and mounts nine players with `renderer: "canvas"`. They share one animation callback. The host requests a separate callback for the countdown only while playing or giving feedback. Neither loop runs after pause, victory or defeat. Hover and focus drive the Hover input. Successful picks fire Jump on the matching player. Pause and replay control every player. The host manages badges, difficulty, scoring and lives.

Pip Patrol calls `player.setFrameRates(30, 60)` once per character. The idle Hello state targets 30 updates per second. Listen, Hop and crossfades target 60. An input change bypasses the idle limit on the next callback, and picking a correct badge starts the jump immediately. The clock still advances by elapsed time, so the idle limit does not slow down the animation or extend the countdown. These rates are update targets. Actual presentation depends on the browser and device.

The editable page [index.html](index.html) uses ES modules and can run from a local web server. From the repository root, rebuild the portable HTML and test it with Chrome and the [isolated Playwright dependencies](../../Docs/Benchmarks.md#repeat-the-measurements).

```sh
python3 Scripts/build-patrol.py
node Scripts/check-patrol.mjs
```

The browser check uses a controlled clock to exercise idle and active drawing rates, mouse, keyboard and touch input, victory, timeouts, wrong choices, loss and replay. It writes desktop and phone screenshots to the build directory.
