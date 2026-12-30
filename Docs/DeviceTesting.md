# Installation and display testing

## Test a relocated Mac bundle

Build the local package and run its diagnostic in a logged-in Mac session.

```sh
Scripts/package-app.sh
Scripts/check-installation.sh
```

The [installation script](../Scripts/check-installation.sh) verifies the signature, copies the bundle into a temporary Applications directory and launches its executable twice with a new temporary home and working directory. It verifies the copied bundle again after the runs. The first and second launches share this temporary home. Each invocation creates its own disposable test project. No existing installation, document or preference is needed.

The packaged [diagnostic](../Sources/Hive/InstallationCheck.swift) checks the embedded runtime files directly, so an absent resource bundle cannot be masked by SwiftPM's local build directory. It loads an offscreen editor stage, saves Pip, reopens it in a second editor, compares the model and generates PNG and HTML files. It decodes the PNG and checks the web player. No document picker or foreground app activation is involved. Older builds without the diagnostic are rejected by the script.

To test a different current build, pass its app path to `Scripts/check-installation.sh`. For a downloaded release first run `Scripts/verify-release.sh path/to/archive.zip` and follow [the release checklist](Operations.md#prepare-a-release).

This smoke test uses the developer's existing OS and login. Before release, on clean Macs at the minimum and current supported OS versions, download the candidate with a browser, unpack it and move it to Applications. Launch through Finder with the normal security checks enabled. Open Pip, edit and save, quit, reopen from Finder, verify the edit, then export and open PNG and HTML. Record the OS build, app version, archive digest, first-launch prompts and observed results. Repeat after upgrading from the previous build with copies of older projects.

## Measure display-paced rendering

Run the optimized [benchmark](../Scripts/check-display.sh) on an awake Mac with a display. Avoid running builds and other benchmarks at the same time.

```sh
Scripts/check-display.sh
```

The [shared probe](../Examples/iOS/Sources/PipDemo/DisplayBenchmark.swift) uses the system display link, advances a HivePlayer using the target timestamps and renders a full HiveView to an offscreen image. It checks that rendered pixels change. After a one-second warm-up, each scene is measured for at least five seconds. The local thresholds require at least 30 completed frames per second, a 95th-percentile interval below 40 ms and no individual frame gap over 250 ms. The last limit matches the suspension threshold in the [playback clock](../Sources/Hive/DisplayClock.swift). The independent [heavy-render test](Testing.md) measures unpaced throughput and memory growth. The JSON report at `.build/device-test/display.json` includes the screen's maximum cadence, completed frames, elapsed time, 95th-percentile render time and frame interval, and details for the longest completion gap. In `slowestFrame`, `beforeRenderMs` measures the time from the previous render completing to this callback starting. Adding `renderMs` yields `completionGapMs`. Compare that with the time between callback starts (`callbackGapMs`) and the spacing of OS target timestamps (`targetGapMs`). A long wait followed by a short render calls for investigating scheduling and main-thread work outside the draw. A long render calls for profiling the render itself.

### Mac reference run

On 30 December 2026, Apple M4, 16 GiB, macOS 26.5.1, Xcode 26.3 and a 75 Hz display, both scenes passed.

| Scene | Render size | Frames | Frames/s | p95 render | p95 completion gap | Longest gap |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Pip | 640 × 640 | 375 | 74.89 | 1.72 ms | 15.04 ms | 19.56 ms |
| Chase | 960 × 540 | 375 | 74.86 | 3.18 ms | 16.61 ms | 28.82 ms |

These measurements include main-thread scheduling and offscreen image generation. They exclude screen compositing, physical presentation, input latency, power consumption and sustained thermal behavior. Treat the numbers as a reference for comparable hardware.

## iOS simulator

```sh
HIVE_IOS_DISPLAY=1 Scripts/smoke-ios.sh
```

This opt-in run builds PipDemo in release mode, creates a fresh simulator, installs the demo, runs the [Pip interaction test](iOS.md#reproduce-the-simulator-check) and launches the app with `--measure-display`. It saves `.build/snapshots/Pip-iOS-display.json` and removes only its temporary simulator. Add `HIVE_IOS_DASH=1` to exercise the offline game afterward. Simulated playback tests code paths using host resources. It cannot establish physical iPhone performance or touch behavior.

To let first-boot tasks settle and repeat on the same simulator, use the following command.

```sh
HIVE_IOS_DISPLAY=1 HIVE_IOS_DISPLAY_RUNS=3 HIVE_IOS_WARMUP_SECONDS=30 Scripts/smoke-ios.sh
```

The script leaves Pip playing for the specified number of seconds, then launches a fresh benchmark process for each trial. It saves each trial as a numbered JSON file, completes the requested measurements even when one misses the gate, and reports failure if any trial missed a threshold.

### Fresh simulator reference runs

Two fresh iPhone 15 simulators on iOS 26.3.1 completed the interaction check on 30 December 2026. These measurements used the same render sizes and thresholds as the Mac run.

| Run | Scene | Frames/s | p95 render | p95 completion gap | Longest gap | Current gate |
| --- | --- | ---: | ---: | ---: | ---: | --- |
| First | Pip | 60.00 | 0.90 ms | 17.56 ms | 21.66 ms | Pass |
| First | Chase | 47.23 | 17.76 ms | 55.10 ms | 190.00 ms | Fail |
| Repeat | Pip | 47.80 | 0.92 ms | 17.59 ms | 1,033.49 ms | Fail |
| Repeat | Chase | 59.05 | 2.25 ms | 18.85 ms | 77.11 ms | Pass |

**Simulator timing remains variable.** Other tests overlapped the first run. Both runs began shortly after a simulator boot. The repeat met the original rate and p95 gate, but a one-second interval in Pip escaped those aggregate checks. The new single-gap check catches it. The table applies the new threshold to both recorded runs. The measurements do not identify whether the guest, host or app caused the delay. No physical iPhone was tested.
