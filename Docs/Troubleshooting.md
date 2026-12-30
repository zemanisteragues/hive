# Troubleshooting

Start with the smallest example that should work. This narrows down whether to check the environment, the project or the host app. Keep a copy of any unsaved work before changing a project, checkout or installed build.

| What failed? | First test | Where to continue |
| --- | --- | --- |
| Terminal command or build | `./hive help`, then `./hive doctor` | [Setup](#setup-and-builds) |
| Editor or export | Preview the built-in Pip from **Help → Getting Started** | [Editing](#editing-and-export) |
| App cannot load an asset | `./hive inspect Examples/Pip/Pip.hivepack`, then inspect your file | [Native loading](#native-loading) |
| Asset loads but won’t move | `./hive check`, then `./hive demo` | [Playback](#inputs-timing-and-visibility) |
| Browser is blank | Open the local [Pip HTML](../Examples/Pip/Pip.html), then try `./hive web` | [Web](#web-and-react) |
| Project changed or a save failed | Preserve the open copy with **File → Save As** to a different local path | [Recovery](#saves-and-recovery) |
| A test fails only on another machine | Check the exact stage and installed tools | [Verification](#simulators-and-verification) |

## Setup and builds

Run commands at the repository root. The editor, native starter and web starter have separate requirements. You can work on one without setting up the others.

| Symptom | Check | Fix and verify |
| --- | --- | --- |
| `./hive` is missing | Run `pwd`, `ls Package.swift hive` and `git status -sb`. | Open the checkout containing both files. The standalone app ZIP doesn’t include developer commands. Try `./hive help`. |
| Permission denied | Check `ls -l hive`. ZIP extraction can lose executable permissions. | Run `bash ./hive help` from a trusted checkout. Use Git to obtain executable scripts or restore the execute bit on the specific trusted file. |
| Package needs a newer Swift tools version | Compare `swift --version` with `xcrun swift --version`. Check `xcode-select -p`. | Select a toolchain with Swift 6.2 or later. If multiple Xcodes are installed, run `DEVELOPER_DIR="/Applications/Xcode.app/Contents/Developer" ./hive doctor` with your actual path. This setting applies only to that command. |
| Missing SDK or toolchain components | Run `xcrun --sdk macosx --show-sdk-path`. | Finish the selected Xcode’s first-launch setup. Reopen Terminal and retry `./hive doctor`. |
| `No such module 'HiveKit'` | Check the product linked to the target containing the Swift file. | Select **HiveKit** in the target, then use `import Hive`. The executable product named Hive launches the editor. |
| SwiftPM cannot find the package | Look for `../..` in the starter manifest. | Keep [Examples/Starter](../Examples/Starter/README.md) in this checkout or point its dependency at the directory containing the root manifest. Run `swift package --package-path Examples/Starter describe`. |
| SwiftPM is waiting for another process | Check for another build, dependency resolution or an active test in the same scratch path. | Let it finish. For parallel changes, choose a separate scratch path such as `swift test --scratch-path .build/isolated --filter HivePlaybackTests`. |
| Input file was modified during the build | Check whether another tool regenerated source or formatted a file. | Finish editing, then rebuild. Keep generated output away from a concurrently compiling target. |
| Old behavior after an update | Check the Xcode package resolution, `git rev-parse --short HEAD`, and which app launched. | Exit the existing editor after saving. Run `./hive edit` from the intended checkout. For an embedding app, rebuild both the dependency and the copied asset. |

## Editing and export

| Symptom | What to do |
| --- | --- |
| Shortcuts type into a field or move the timeline | Finish editing the text field. Choose **Tools → Focus artboard** with Shift–Command–F. Press 1 for Design, 2 for Animate or 3 for State Machine. See [keyboard controls](Accessibility.md). |
| Dragging changes the entire animation | Undo. Select **Animate**, move to a nonzero frame and change a supported numeric property. Compare the frame-zero key with the destination key. Design changes the base artwork. |
| I see keys but the resulting pose differs | Check the selected clip, then scripts, bindings, group layout, constraints and mesh. A binding can override a scripted value. Test on a project copy before disabling anything. See [script evaluation](Scripting.md#evaluation). |
| Space plays one clip but clicking does nothing | Enter **Preview** to run the state machine. Check that the target is visible and the current state has an outgoing transition. A GIF, MP4 or static image cannot carry input logic. |
| Imported SVG looks different | Open a simple path first. Check masks, external images, CSS, text fonts and filters. Convert critical text to paths in the source artwork and compare the imported result before animating. |
| The web export and native preview differ | Confirm the selected artboard and re-export the module. Some layout, mesh and script motion is sampled. See [web limitations](Web.md#differences-from-native-playback). |
| GIF or MP4 has the wrong timing | Check clip duration in frames and its fps. Duration in seconds equals frames divided by fps. GIF is capped at 25 fps. MP4 uses clip fps. Export the selected timeline and compare its first and last poses. |
| MP4 is silent or audio ends early | Select **MP4 video with audio** and choose a local WAV, AIFF, MP3 or M4A. Audio starts at zero, ends with the supplied recording or is trimmed to the movie. It is separate from the saved master. |
| MP4 has a black background | The H.264 export uses an opaque black matte. Choose PNG for a still with transparency or use the player to composite animated artwork over your app. |
| A Rive file imports only partly | Preserve the original. Review [the supported subset](Riv.md) and compare hierarchy and timing. Hive does not execute third-party scripts. |

## Native loading

1. Inspect the exact file you intend to copy. Quote paths with spaces. `./hive inspect "Demo Scenes.hivepack"` lists artboards. Add the artboard name as the last argument to inspect a different board.
2. Run the sample with [Pip.hivepack](../Examples/Pip/Pip.hivepack) from this checkout. If Pip works, replace just the asset and its names. If both fail, check the bundle and target.
3. Log `error.localizedDescription` in a debug build. Keep file contents and private local paths out of shared reports.

| Symptom | Check and fix |
| --- | --- |
| Could not find the resource | Read the bundle named in the error. Check spelling, letter case, extension and target membership. Add one copy to **Copy Bundle Resources**. Run again and inspect the built bundle. |
| `Bundle` has no member `module` | SwiftPM synthesizes this property in a target declaring resources. For a file in the app target use `.main`. For a Swift package see [the starter manifest](../Examples/Starter/Package.swift). |
| File sits inside a folder | A SwiftPM `.copy("Characters")` rule preserves that folder. Use `HivePlayer(resource: "Characters/Pip", bundle: .module)` with `try`. If the file was flattened during build, use its bare name. |
| Edits to the JSON are ignored | A bare name prefers the packed file. Request `"Pip.hive"` explicitly or refresh the pack. A corrupt pack fails visibly even when a JSON copy exists. |
| Unknown artboard or timeline | Use the exact names reported by the inspector. Check `player.artboardNames` first, then `animationNames` on the chosen board. Names are case-sensitive. A timeline called Hop uses the trigger Jump in Pip. |
| Invalid, incomplete or unsupported project | Reopen a trusted copy with the originating editor version. Check that a download contains the project bytes and completed successfully. Re-export and compare sizes. Hive accepts version 1 projects up to 256 MiB decoded. JavaScript, SVG and Rive files need their own import path. |
| Main actor isolation error | Create and mutate the player on the main actor. Load large files away from view rendering and pass the resulting `Data` to the main actor. Keep the synchronous bundle convenience initializer for small local resources. |
| SDK method missing | Check whether the app resolved a version predating these APIs. Inspect the linked package source. Compare with [the current sample](../Examples/Starter/Sources/HiveStarter/StarterView.swift). |

## Inputs, timing and visibility

| Observed behavior | Diagnosis and fix |
| --- | --- |
| `fire` returns false | Check `inputDescriptors`. Use `fire` for triggers and `set` for numbers or Booleans. A misspelling or using `fire("Hover")` fails. |
| `fire` returns true but the state stays the same | Acceptance means the trigger was queued. Check the current state, conditions and next time step. A trigger is consumed on that step. For the sample start in Hello, fire Jump and advance by 0.03 seconds. |
| `seek` returns false or the slider has no duration | Load a standalone timeline with `animation: "Hop"`. Supply finite seconds. An interactive graph needs a history of inputs. See [the scrubber](Playback.md#scrub-a-single-timeline). |
| Ended clip won’t replay | For a one-shot timeline, seek to zero and clear `paused`, or call `reset()`. Reset keeps playback speed. |
| Playback speed doubled | Use exactly one automatic view per player. If your app supplies time, use `HiveView(player: player, clock: .manual)`. Feed elapsed seconds once per step. |
| Speed differs from refresh rate | `setPlaybackRate(0.5)` halves animation speed. `preferredFramesPerSecond: 60` requests a draw rate. Display and app conditions determine actual cadence. |
| View is blank or flickers on updates | Give the view a nonzero frame, then match `player.size`. Store the player in `@State` and avoid constructing it inside `body`. Check the selected board, visibility, opacity and background. |
| Playback stops when navigating | The automatic clock stops when the view disappears or the scene goes into the background. Keep the player in a longer-lived owner if it must preserve progress. |
| My clip jumps after resuming | With a manual clock, reset the previous timestamp after suspension. For a media scrubber, use absolute seeks instead of accumulating time deltas. |

## Web and React

| Symptom | Action |
| --- | --- |
| Port 8000 is in use | Run `./hive web 8100` and open [the matching URL](http://127.0.0.1:8100/Web/). Stop only your own server with Control-C. |
| Blank stage, blocked module or a 404 | Serve the whole Examples tree with `./hive web` and keep the capital W and trailing slash in `/Web/`. In Network, inspect the failed URL, status and content type. A server returning HTML at a JS URL usually needs a routing fix. |
| Opening from Finder fails | Open the standalone HTML export or `Playground.html`. ES-module examples need HTTP. Keep sibling folders together when extracting `Hive-Web.zip`. |
| UI buttons work but nothing moves | Give the host width and height, check reduced-motion settings and click Play. Log `player.state`, `player.inputs` and `player.paused`. Confirm the module matches your export. |
| Duplicate or stale animation after navigation | Mount after the DOM node exists and call `destroy()` during cleanup. Test mount, unmount and remount in development. See [the React example](../Examples/Web/README.md#add-pip-to-a-react-screen). |
| Server rendering fails with a DOM error | Mount inside the client lifecycle. For a native Apple view use the [SwiftUI player](iOS.md). |
| Browser tests cannot import Playwright or axe-core | Run `npm ci --prefix Examples/Piplo` from the checkout with Node 24 and npm. Allow it to recreate that sample's dependencies. Check that Chrome is installed. See [browser verification](Web.md#verify-locally). |

## Saves and recovery

| Symptom | Preserve the work first |
| --- | --- |
| The file changed outside Hive | Use **Save As** to a new local filename. Compare with the other version before deciding which edits to keep. |
| The app quit unexpectedly | Choose **File → Open recovery draft**. Save the recovered copy separately. The last completed draft may precede the final edit. |
| Disk full or save failed | Keep the document open. Save to a writable volume with space. Reopen that copy and confirm the latest edits before closing or discarding anything. |
| Shared review is busy, disconnected or replaced | Preserve a local copy. Wait for the writer to finish, confirm the same folder and server are available, then reopen the review before retrying. Keep the manifest and all referenced packs together. Read [review storage](Review.md#storage-and-limits). |
| Reopening a pack asks for a filename | A compact export opens as an editable copy. Save it as a separate `.hive` master. Keep the original export intact. |

## Simulators and verification

| Symptom | Check and retry |
| --- | --- |
| Missing iOS SDK or runtime | Run `./hive doctor ios`. Confirm `xcrun simctl list runtimes` includes an available iOS 17+ runtime. Install the needed component in the selected Xcode. |
| The smoke device type is unavailable | Inspect `xcrun simctl list devicetypes`. Override the default with `HIVE_IOS_DEVICE` using an installed, compatible device type identifier. Run `Scripts/smoke-ios.sh`. |
| No display-link callbacks | Work in a logged-in session with an awake display. Wake the screen before running `HIVE_UI=1 Scripts/check.sh`. For long sessions run `HIVE_UI=1 caffeinate -d Scripts/check.sh` after waking the display. |
| Tests skip optional fixtures or performance checks | Check [which suites are opt-in](Testing.md#optional-checks). Run the heavy preview check separately without competing workloads or instrumentation. |
| A hosted job timed out before a runner started | Inspect the job annotations for runner availability and the first executed step. Retry the same revision when capacity returns. A canceled job gives no pass result. |
| The downloaded app fails macOS assessment | Use the [release verification procedure](Operations.md#prepare-a-release) on the exact ZIP and checksum. For development, build your trusted checkout locally. Keep Gatekeeper enabled. |

## Report an unresolved issue

Include the source revision, host OS, selected tool versions, target and exact command. List the smallest reproduction, expected and actual behavior, whether the bundled example works, and the first actionable error. For timing issues include dimensions, display refresh, clip fps, measured frame time and whether the app was visible. Remove private paths and personal or project data. Attach a synthetic sample only when it is safe to share.
