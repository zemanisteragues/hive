# Hive verification

From a logged-in Mac with Xcode 26.3, an iOS runtime, Node 24 and Google Chrome, run `Scripts/check-all.sh`. It runs debug and release tests, offscreen AppKit scenarios, a release performance gate, local packaging, web export comparisons, WebKit, the Piplo demo, Chrome and a temporary simulator. It installs Piplo’s locked packages with npm ci. It never deploys or submits an app. [GitHub Actions](../.github/workflows/verify.yml) runs the same command.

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
| Performance | `HIVE_PERF=1 swift test -c release --filter heavyPreview` | Run alone. The 411-layer offscreen scene must sustain 30 fps, keep the 95th percentile under 33.34 ms and grow by at most 32 MiB after warm-up. Measure actual presentation separately on target hardware. |
| Browser behavior | `node --test Scripts/check-web-runtime.mjs Scripts/check-site.mjs` | After `npm ci --prefix Examples/Piplo`, Chrome exercises pointer release, visibility, timing, desktop and phone layouts, examples, guides and article controls. |
| Generated assets | `Scripts/refresh-web.sh --check` | Compare modules to their masters. Regenerate intentional changes with `--write` and inspect the diff. |

## Baseline provenance

[Project fixtures](../Tests/HiveTests/Fixtures/Projects) contain the original Pip, Kite and Chase packs from commit `198e8c9` and Dash from `a99242d`. All use document and pack version 1. The small Legacy JSON exercises missing bindings and optional fields. It is a synthetic compatibility fixture. Earlier release tags and additional historical schema versions were unavailable. Preserve a real file for each subsequent format change.

[Golden frames](../Tests/HiveTests/Fixtures/Frames) were rendered from these masters using the pre-change renderer at `d427383` on Apple silicon and reviewed visually. The filename specifies the first clip’s frame. Each reference is 320 pixels wide with proportional height. The test checks every RGBA channel, permits up to 0.05% of pixels to differ by more than three levels and caps the maximum difference at 24. A failure attaches the actual image. Compare the images and the underlying motion before explicitly replacing a baseline for an intended visual change. Never auto-accept the current render.

## Optional checks

External Rive fixture tests require the directories described in [Rive verification](Riv.md) and [interchange results](InteropChanges.md). Set `HIVE_RIV_REFERENCE_DIR` and `HIVE_RIV_EXTERNAL_DIR` for these three checks. They skip if the variables are unset, including on the stock CI runner. Benchmarks and example writers have explicit environment switches. The normal test run does not rewrite the tracked examples. Review the [release checklist](Operations.md#prepare-a-release) before distributing a build.
