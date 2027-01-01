# Hive verification

From a logged-in Mac with Xcode 26.3, an iOS runtime, Node 24 and Google Chrome, run `Scripts/check-all.sh`. It runs debug and release tests, offscreen AppKit scenarios, a release performance gate, local packaging, web export comparisons, WebKit, the Piplo demo, Chrome and a temporary simulator. It installs Piplo’s locked packages with npm ci. It never deploys or submits an app. [GitHub Actions](../.github/workflows/verify.yml) runs that command with `HIVE_EXTRA_BROWSERS=1` on main, pull requests and branches under `verify/`. This installs the Firefox and WebKit builds matching the locked Playwright version. The rollback rehearsal needs Git history including the previous release.

Push and pull request checks use macOS 26 with Xcode 26.3. The manual workflow also offers macOS 15 with the same toolchain. Neither configuration qualifies the macOS 14 minimum. Three independent jobs cover the editor, browser tests and iOS. The editor job keeps its build products across stages and checks out full history for rollback. The browser job reuses one locked installation for the demo and site checks. To repeat a failed stage locally, run `Scripts/check-all.sh` with its stage name. The browsers stage uses the packages installed in the demo stage.

For quick local feedback run `Scripts/check.sh`. Swift Testing reports parameterized cases by argument. The script totals completed parameterized cases separately from the function count in the xUnit report. Repeated debug and release runs exercise the same cases. See `.build/results/` for logs, xUnit output and images on failure. Search the log for the reported seed to replay a generated scenario. Generated cases use deterministic inputs.

For native line coverage, run `Scripts/check-coverage.sh` in the same GUI session. It instruments Swift and C++ in a separate build directory and includes the AppKit scenarios. Inspect `.build/results/coverage.txt` for the per-file breakdown. This measures the code linked into the macOS test bundle. Browser JavaScript, the desktop launcher, physical displays and device-only paths require separate checks. The branch counts in this report come from C++.

The BDD scenarios use Swift Testing descriptions, explicit setup, actions through the editor and assertions on the resulting project, rendered output or files. For example, `DocumentLifecycleTests.saveOnReopen` opens an edited project again, chooses Save and verifies that a later edit retains the saved change. The UI scenario in `WorkspaceTests.swift` exercises creation through export in a hosted AppKit window.

| Area | Run from the repository root | What failures mean |
| --- | --- | --- |
| Interpolation and springs | `swift test --filter SamplingProperties` | The C++ inverse must reproduce Bézier points constructed from a known parameter. The spring script is compared with an independent numerical integration. Continuity checks exclude intentional hold jumps. |
| Timeline and scene transforms | `swift test --filter EditingProperties` | Frame maps, local point arithmetic and integer half-frame ticks independently check collisions, hierarchy, rotation, scale, skew, pivots and all 240 frame rates. |
| Saving, undo and autosave | `swift test --filter Document` | Save prompts use test destinations. Test sessions each have their own recovery directory. Conflicts must retain the user's data and undo history. |
| Review | `swift test --filter Review` | Ordered edit pairs, real filesystem writes and concurrent clients must preserve independent changes or report a conflict. |
| Malformed data and compatibility | `swift test --filter Archive` | Truncated streams, corrupted bodies and invalid model references must fail safely. A valid round trip preserves the entire decoded project. |
| Rendering | `swift test --filter GoldenFrames` | Nine rendered poses are compared in sRGB against immutable PNGs. See below. |
| Import and export | `swift test --filter 'AssetPipeline|MovieAudio|mp4'` | Assets must survive removal of their source. Decode MP4s to verify timing and poses. Cancelling an in-progress export must preserve the audio source and previous movie and remove the temporary output. Audio marker tests check 44.1 and 48 kHz inputs over two-minute videos, with less than 1 ms of accumulated drift. Exact timestamp tests cover up to two million frames. |
| Editor flow | `HIVE_UI=1 Scripts/check.sh` | AppKit events drive the stage and timeline. The editor must play and export the captured pose even if the user makes another edit immediately. The file panel returns a temporary test path. |
| Keyboard and accessibility | `HIVE_UI=1 Scripts/check.sh` | Verify [keyboard editing, actions and focus](Accessibility.md). Use a Mac with VoiceOver for the spoken walkthrough. |
| Interrupted saves and review | `Scripts/check-storage.sh` | Independent processes exercise shutdown, interrupted writes, restart, stale saves, locking and review restoration. See [network volume procedure](RecoveryTesting.md). |
| Isolated bundle | `Scripts/check-installation.sh` | After packaging, relocate the app and check its resources, editor, save, reopen and export paths twice with a temporary home. See [installation limits](DeviceTesting.md). |
| State machine inspector | `Scripts/check-inspector.sh` | Run separately on a logged-in Mac. Exercise draft validation, rendering and Return and Escape in offscreen sheets. |
| Full destination volume | `Scripts/check-exhaustion.sh` | Optional local check. Create a disposable 128 MiB APFS image and test failed saves, recovery and retries after freeing space. See [storage tests](RecoveryTesting.md). |
| Document rollback | `Scripts/check-project-rollback.sh` | Current and previous codecs exchange JSON and HivePack copies. Check the full models and reject unsupported content cleanly. |
| Local release rollback | `python3 Scripts/check-rollback.py` | After packaging, check a prior site from Git, stage a local replacement ZIP, reject an interrupted copy, restore the prior site and verify every file. See [scope below](#rollback-scope). |
| Display pacing | `Scripts/check-display.sh` | Measure SwiftUI renders paced by an awake Mac display. For a simulated device run `HIVE_IOS_DISPLAY=1 Scripts/smoke-ios.sh` separately from builds. See [device results](DeviceTesting.md). |
| Performance | `HIVE_PERF=1 swift test -c release --filter heavyPreview` | Run alone. The 411-layer offscreen scene must sustain 30 fps, keep the 95th percentile under 33.34 ms and grow by at most 32 MiB after warm-up. Measure actual presentation separately on target hardware. |
| Browser behavior | `node --test Scripts/check-web-runtime.mjs Scripts/check-site.mjs` | After `npm ci --prefix Examples/Piplo`, Chrome exercises pointer release, visibility, timing, desktop and phone layouts, examples, guides and article controls. |
| Scripted projects | `swift test --filter "lint\|render"` and `node --test Scripts/check-scene.mjs` | Lint names the layer, track and frame of each fault and warns about artwork that is never visible. Render writes single frames, folders and contact sheets at the requested frames. The scene module centres paths, orders keys and cuts between shots. |
| Generated assets | `Scripts/refresh-web.sh --check` | Compare modules to their masters. Regenerate intentional changes with `--write` and inspect the diff. |

## Test the first run

- `./hive check` builds a standalone app package, loads the public HiveKit product and checks that a trigger changes state and a seek changes rendered pixels.
- `python3 Scripts/check-developer.py` checks the command-line interface, paths containing spaces, invalid data, unknown artboards and an occupied port. It compiles the Swift code blocks in the README and the [iOS](iOS.md) and [playback](Playback.md) guides separately against the public macOS module. Run `Scripts/check-ios.sh` followed by `python3 Scripts/check-developer.py --ios` for the simulator target.
- After `npm ci --prefix Examples/Piplo`, run `node --test Scripts/check-web-starter.mjs Scripts/check-handbook.mjs` with Chrome installed. This covers starter packaging, documented examples, browser lifecycles, handbook navigation and search. If a chapter changed, [rebuild the handbook](Operations.md#build-the-offline-handbook) first.
- Before shipping onboarding changes, give a new tester the README with a clean checkout and no verbal instructions. Ask them to load Pip, trigger a jump, find a timeline, recover from an intentionally misspelled name and replay their own project. Record where they pause, the first incorrect assumption and any help required. Automated tests verify that these steps work. They cannot measure how easily someone learns them.

## Baseline provenance

[Project fixtures](../Tests/HiveTests/Fixtures/Projects) contain the original Pip, Kite and Chase packs from commit `198e8c9` and Dash from `a99242d`. All use document and pack version 1. The small Legacy JSON exercises missing bindings and optional fields. It is a synthetic compatibility fixture. Earlier release tags and additional historical schema versions were unavailable. Preserve a real file for each subsequent format change.

[Golden frames](../Tests/HiveTests/Fixtures/Frames) were rendered from these masters using the pre-change renderer at `d427383` on Apple silicon and reviewed visually. The filename specifies the first clip’s frame. Each reference is 320 pixels wide with proportional height. The test checks every RGBA channel, permits up to 0.05% of pixels to differ by more than three levels and caps the maximum difference at 24. A failure attaches the actual image. Compare the images and the underlying motion before explicitly replacing a baseline for an intended visual change. Never auto-accept the current render.

## Browser accessibility

The site suite exercises keyboard navigation, the expanded player’s focus loop, Escape, media seeking, gallery actions and reduced-motion playback. It runs axe-core on the homepage, guide index, blog index and two active articles. Automated checks cover only the selected views and rules. Test spoken output, high zoom, keyboard access and touch on real target browsers as well. Playwright WebKit exercises a browser engine. Check shipping Safari separately.

## Rollback scope

Run `Scripts/check-project-rollback.sh` to compile separate readers against the current code and the previous preview source at `d427383`. For each sampled master the current writer creates two copies, JSON and HivePack. The previous reader must load each, change only the project name and write a new copy. The current reader compares the original and the edited models. A separate project uses the new spring function. The older reader must reject that file and the current reader must still open it. Original files stay untouched. The comparison covers document logic. It cannot establish that an older graphical app will launch on a particular system.

Run `python3 Scripts/check-rollback.py --previous <trusted-release-revision>` after packaging. The default baseline is `d427383`, the last 0.3.0 preview before these changes. Keep an intentional baseline in Git for each subsequent version. The rehearsal uses a temporary local directory and an atomic symlink switch. A disposable copy of the candidate site links to the local app ZIP. A corrupted archive must fail its checksum before activation. After switching back, every original path and file digest must match, and both app bundles must pass local signature integrity checks.

The script never publishes, starts the previous editor, changes a project, or replaces the live site. For a real distribution test, use [the release procedure](Operations.md#prepare-a-release), verify the signed ZIP after a browser download, and rehearse rollback in a staging deployment. Use copies of representative projects to test older readers. Preserve the original and verify any supported edits with the current reader after the test.

## Optional checks

External Rive fixture tests require the directories described in [Rive verification](Riv.md) and [interchange results](InteropChanges.md). Set `HIVE_RIV_REFERENCE_DIR` and `HIVE_RIV_EXTERNAL_DIR` for these three checks. They skip if the variables are unset, including on the stock CI runner. Benchmarks and example writers have explicit environment switches. The normal test run does not rewrite the tracked examples. Review the [release checklist](Operations.md#prepare-a-release) before distributing a build.
