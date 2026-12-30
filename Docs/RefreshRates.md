# Playback at up to 120 Hz

A timeline describes poses in frames. A clock decides when to sample those poses. The display decides when a result appears. A 60 fps timeline running on a 120 Hz screen can show half-frame poses between its authored frames. A 120 fps timeline running at 60 Hz finishes in the same amount of time.

## Try it

1. Run `npm ci` and `npm run dev` in `Examples/Piplo` with Node 24.
2. Open [Hive live](http://127.0.0.1:5211/?live). Select **60 Hz** and hover over Pip on desktop. Hold the pointer there for two seconds, then repeat with **120 Hz**. The active state is **Listen**. On a touch device, use the longer tour actions below.
3. In the [guidebook](http://127.0.0.1:5211/?tour#guidebook), turn a page to send the mailbird flying. In [treasure](http://127.0.0.1:5211/?tour#treasure), try opening the chest. The tour’s rate selector shares the saved preference with **Settings** and **Hive live**. The learning path also uses the bird when opening the guidebook and the gem shower when collecting a reward.
4. Check **Pause animations**, leave a scene and return, and repeat with the system’s reduced-motion preference enabled in a fresh browser profile. The tour demonstration never awards currency. The real reward can be claimed once per language.

The **Browser callbacks** number comes from `requestAnimationFrame`. **Upd/s** counts changes in each player’s `updates` counter over the sample window. A partially idle window can give an intermediate result. The inspector continues measuring browser callbacks while actors are paused. Neither metric counts physical presentations.

## Playback policy

| Surface | Policy | What happens on slower hardware |
| --- | --- | --- |
| macOS editor and preview | A display link on the workspace’s view advances the timeline or state machine. It requests up to 120 Hz. | Timestamps drive the pose. There is no fixed 16 ms sleep. |
| SwiftUI `HiveView` | Defaults to 120. Pass `preferredFramesPerSecond: 60` for a lower preference. The requested value is clamped to 10–120. | The system schedules callbacks. Pause, disappearance and backgrounding remove the clock. |
| Current web exports | Use `player.setFrameRates(30, 120)` to set idle and active targets. Zero removes a cap. | The shared callback skips redundant slots. Each player advances using its own elapsed time. |
| Piplo | Visible idle targets 30. Input, transitions and non-entry states use the 60 or 120 limit. | Changing the preference updates mounted actors in place. Distant actors pick up the latest value when mounted. |

For iPhone apps, enable `CADisableMinimumFrameDurationOnPhone` in the **host app’s** Info.plist as in [PipDemo](../Examples/iOS/Info.plist). Apple describes the conditions for [ProMotion frame rate requests](https://developer.apple.com/documentation/quartzcore/optimizing-iphone-and-ipad-apps-to-support-promotion-displays) and [view-linked callbacks on macOS](https://developer.apple.com/documentation/appkit/nsview/displaylink(target:selector:)). The OS, power settings, browser and workload can all affect actual timing.

Clock ownership matters. Let `HiveView` advance its own player. For manual driving, use a separate `HivePlayer` and supply seconds to `advance(seconds:)`. Explicit web `advance` calls also bypass scheduling. After a long interruption, native playback discards deltas over 250 ms and starts a fresh baseline. The web scheduler counts at most 250 ms between browser callbacks. A player configured for a low rate can skip many callbacks and still advance by their combined elapsed time. Resuming a paused web player starts a new clock.

The editor still accepts 1–240 authored fps. GIF export has a separate ceiling of 25 fps, MP4 uses the clip rate, and the runner’s fixed simulation step is independent of presentation.

## Measured browser run

[Recorded samples](PiploRefresh.json) from 24 December 2026 used Chrome 159 in a visible window on an Apple M4. Each row below is one steady-state window of about one second per state, with one 480 × 420 CSS pixel Canvas actor. These are short functional checks with no public website involved.

| Artboard | Active limit | Idle updates/s | Action updates/s | Browser callbacks/s during action | p95 gap during action |
| --- | ---: | ---: | ---: | ---: | ---: |
| Library | 60 | 30.0 | 60.0 | 75.0 | 13.5 ms |
| Library | 120 | 30.0 | 74.9 | 74.9 | 13.8 ms |
| Vault | 60 | 30.0 | 59.9 | 74.9 | 14.4 ms |
| Vault | 120 | 30.0 | 74.9 | 74.9 | 14.3 ms |

Both actors exceeded the former 60 update/s interaction limit. This display path delivered about 75 callbacks/s. A headless run delivered about 60. **Sustained physical 120 Hz presentation remains unverified.** At 120 Hz the frame budget is about 8.33 ms for the whole pipeline, including application work, rendering and composition.

## Reproduce and interpret

Run the following from `Examples/Piplo` with Chrome installed. The visible test opens its own browser window. Keep it foregrounded on the display under test.

```sh
npm run test:browser
npm run bench:refresh
npm run bench:refresh -- --headed
```

- [Clock tests](../Examples/Piplo/test/browser.mjs) supply deterministic 60, 90, 120, 144 and 240 Hz callbacks to real exported players. They check 30 idle advances, the old 60 limit and active advances up to 120, clip time, a mid-action limit change, return to idle, pause, resume and destruction. These tests exercise both Canvas and SVG. They simulate timestamps and say nothing about rendering throughput.
- [Refresh probe](../Examples/Piplo/test/refresh.mjs) uses the browser’s own callbacks. It mounts one asset at a time, samples idle, fires `Tap` and waits 180 ms before sampling the action. Each sample runs for at least one second. It writes `.build/piplo-refresh/headless.json` or `headed.json`. This excludes React, scrolling, simultaneous actors and most startup work.
- [Native tests](../Tests/HiveTests/DisplayClockTests.swift) compare fractional poses and duration as cadence changes. [The macOS lifecycle check](../Tests/HiveTests/DisplayLifecycleTests.swift) uses two real views to check pause, visibility and teardown with `HIVE_UI=1 Scripts/check.sh`.

For physical verification, use a display configured for 120 Hz and run the visible probe several times at both limits. Record power mode, OS, browser and display configuration. Confirm about 120 callbacks/s, inspect p95 gaps and player updates, then inspect frame presentation and missed deadlines in the browser or platform performance tools. Repeat in the full tour and native host. A single high callback count cannot establish smooth presentation.

The [scroll report](PiploScroll.html) is a separate, earlier measurement of the four-artboard tour. It used scrolling without input actions. Re-run that protocol before drawing conclusions about the six-artboard build.
