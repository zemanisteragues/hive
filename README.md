# Hive

Hive is a vector animation editor. [Start drawing in your browser](https://hive.vimanyusharma.com/studio) or use [Hive Studio for Windows](https://hive.vimanyusharma.com/#windows). Both run Hive Studio and work with local files. The full Mac editor includes interactive state machines, a Core Graphics renderer, a C++20 keyframe sampler and a Swift package player.

## Start here

[Studio guide](Docs/Studio.md) · [Windows setup](Windows/README.md) · [Supported projects](Docs/Studio.md#project-compatibility)

[Studio 1.0.1 unsigned preview](Docs/Releases/Studio-1.0.1.md) · [Windows device testing](Windows/PhysicalQA.md) · [Packaging and signing](Windows/Distribution.md)

[Hive 0.4.0 Mac preview, web and source](https://github.com/zemanisteragues/hive/releases/tag/v0.4.0) · [Browser benchmarks and live crowd](https://hive.vimanyusharma.com/benchmarks) · [Release notes](Docs/Releases/0.4.0.md)

The [Mac preview](https://hive.vimanyusharma.com/#download) is for testing on Apple silicon with macOS 14 or later. It is signed locally and unnotarized, so macOS may block it.

Choose one path from a checkout. You can try the [interactive Pip example](Examples/Pip/Pip.html) by opening the local file in a browser with no build step.

| I want to… | First action | What to expect |
| --- | --- | --- |
| Edit in a browser locally | `./hive studio` | Open [the editor](http://127.0.0.1:8100/) to animate a scene. Requires Python 3.7+ only. |
| Animate something | `./hive edit`, then **Help → Getting Started** | Preview Pip or [keyframe your first shape](Docs/GettingStarted.md#animate-a-shape). |
| Try the SwiftUI player | `./hive demo` | A [native window](Examples/Starter/README.md) with Jump, Pause and Speed controls. |
| Check my setup | `./hive doctor`, then `./hive check` | A client package loads Pip, triggers a jump and compares two poses. |
| Generate an animation from a script | `./hive spec`, then [write a scene](Docs/Agents.md) | Build a `.hive` file with `lib/scene.mjs`, check it with `./hive lint` and see its frames with `./hive render`. |
| Explore a local project | `./hive inspect Examples/Pip/Pip.hivepack` | Exact artboard, animation and input names, plus Swift calls you can use. |
| Build for iPhone | [Add HiveKit to Xcode](Docs/iOS.md#embed-the-player) | Link the **HiveKit** product and write `import Hive`. |
| Build for the web | `./hive web`, then open [the starter](http://127.0.0.1:8000/Web/) | Three interactive scenes. Press Control-C in Terminal to stop the server. |

Native development requires macOS 14+ and Swift 6.2+. The web starter needs only Python 3.7+ and a modern browser. Run `./hive help` to list the shortcuts.

[First project](Docs/GettingStarted.md) · [Fix a problem](Docs/Troubleshooting.md) · [Playback recipes](Docs/Playback.md) · [Searchable handbook](Docs/Handbook.html) · [All documentation](Docs/README.md)

![Hive editor showing the editable Orbit Buddy example](Docs/Editor.png)

## Try the learning app

[Piplo](Examples/Piplo/README.md) is a responsive React and TypeScript language-learning demo. Six original Hive artboards power the dashboard, the guidebook and rewards, and a ten-scene tour with eleven actor instances. Try a café lesson, switch between Spanish, French and Italian, or open the inspector to see which clip and renderer are active.

```sh
cd Examples/Piplo
npm ci
npm run dev
```

Open [the learning path](http://127.0.0.1:5211/), [Hive live](http://127.0.0.1:5211/?live) or [the scrolling tour](http://127.0.0.1:5211/?tour). To build a single offline file run `npm run offline` from the same directory and open `dist/Piplo.html` in the repository root.

| Try it | What moves | Editable project |
| --- | --- | --- |
| [Turn a phrasebook page](http://127.0.0.1:5211/?tour#guidebook) | A mailbird pushes off the book, spreads its wings, delivers letters and lands. The guidebook on the path uses the same player. | [Library](Examples/Piplo/art/Library.hivepack), 10,318 bytes |
| [Open the treasure chest](http://127.0.0.1:5211/?tour#treasure) | A hinged lid swings back, coins tumble and gems fan out. Complete lesson three to see the same animation when collecting a reward. | [Vault](Examples/Piplo/art/Vault.hivepack), 12,095 bytes |

[![Mailbird and letters taking flight above an open guidebook](Examples/Piplo/Library.png)](http://127.0.0.1:5211/?tour#guidebook)

## High-refresh playback

- The **macOS editor and SwiftUI player** follow the display clock and request up to 120 Hz. `HiveView(player: player, preferredFramesPerSecond: 60)` selects a lower preference. See the [iPhone host setting](Docs/iOS.md#display-cadence).
- **Piplo** targets 30 idle updates/s. Select 60 or 120 Hz for interactions in Settings, Hive live or the tour. Motion preferences, visibility and pause controls still apply. The hosted app loads the new illustrations separately when needed.
- **JavaScript** exports support `player.setFrameRates(30, 120)`. The [web API](Docs/Web.md#control-playback-cost) explains how the shared callback, independent clocks, Canvas reuse and SVG fallback work.
- **Verification** covers simulated clocks through 240 Hz. A visible Chrome run on this Mac reached 74.9 active updates/s on both new scenes with the 120 limit, versus about 60 at the lower setting. Physical 120 Hz presentation still needs device verification. [Read the test method and results](Docs/RefreshRates.md) or run `npm run bench:refresh -- --headed` in `Examples/Piplo`.

The [scroll comparison](Docs/PiploScroll.html) and [raw trials](Docs/PiploScroll.json) measured the earlier four-artboard tour. They compare two Piplo builds and sample the public Duolingo page separately. Those results predate the mailbird, chest and higher interaction cap.

## Play the games

| Game | How to play |
| --- | --- |
| [Graveyard Dash](Examples/Dash/Dash.html) | Jump pumpkins and slide under bats. Choose **File → Open Graveyard Dash game** in Hive to [edit the courses](Examples/Dash/README.md), play the game and export your own version. |
| [Pip Patrol](Examples/PipPatrol/PipPatrol.html) | Find 12 matching badges across nine animated characters. The [web example](Examples/PipPatrol/README.md) uses one shared Hive module. |

Open either HTML file offline. The [game lab](Docs/GameLab.html) compares Hive and two Rive web players in Pip Patrol and four character grids. See [the methods and limitations](Docs/GameLab.md), the [live Wind example](Examples/Wind/Wind.html) and the [updated Rive import results](Docs/InteropChanges.md).

**Horse V2** is a standalone JavaScript game beside Hive in `../horse-v2`. Choose **Settings → Race display → Hive** for the animated starting lights, tachometer and nitro indicators, or **Classic** to compare them with the original display. From Horse V2, run `npm run hive:export` to [export the editable projects](Scripts/export-horse.sh) and `npm run dev` to play. Choose **Settings → Benchmarks** to inspect the full laps, race starts and recorded gauge inputs. Run `npm run benchmark` in Horse V2 to repeat the comparison in the same build. See `horse-v2/docs/hive.md` for the input mapping and test procedure.

To compare the existing production builds in `../redline` and `../horse-v2` on macOS, run the following commands from Hive with Node 24 and Chrome installed. The [benchmark](Scripts/bench-horse.mjs) starts each game server on loopback and runs four short solo races. Results go into a new directory under `.build/horse-compare`.

```sh
npm install --prefix .build/web-bench --no-save playwright-core@1.65.2
node Scripts/bench-horse.mjs
```

## Performance

[Explore web playback results](Docs/WebSpeed.html) or [repeat the tests](Docs/WebSpeed.md). Compare synchronized playback, mixed and independent poses, Pip Patrol, memory use and export sizes. The [earlier performance report](Docs/Performance.html) covers native mesh rendering and Graveyard Dash.

## Editor and runtime features

[Browse the Rive feature inventory](Docs/Parity.html) or [read the Markdown version](Docs/Coverage.md). All six priority areas have initial implementations and remaining gaps. Keep a Hive project as your editable master. Use 0.3 or later for documents with meshes, layouts or scripts. Older versions can discard these features when saving. Projects that use the new `spring()` script function require a build with [spring support](Docs/Scripting.md). The 0.3.0 preview predates this function.

| Workflow | Where to start |
| --- | --- |
| [Mesh deformation](Docs/Mesh.md) | Select a vector or image and choose **Mesh → Add mesh**. Bind bones and set weights by vertex. |
| [Responsive layout](Docs/Layout.md) | On a group, enable **Layout → Arrange children** for a row, column, grid or stack. |
| [Layer scripting](Docs/Scripting.md) | Choose **Script → Add** in the inspector. Use time, keyframes and machine inputs in bounded numeric expressions. |
| [Collaboration](Docs/Review.md) | Open **File → Project review** to share revisions and comments through a mounted folder. |
| [Web](Docs/Web.md) and [iOS](Docs/iOS.md) | Export JavaScript modules or interactive HTML, or use the SwiftUI player on iOS 17+. |
| [Rive interchange](Docs/Riv.md) | Open a supported v7 runtime file as an editable copy or use **Export → Rive runtime file (experimental)**. |

## Run

Open `dist/Hive.app` on the build Mac. The bundle is signed locally for testing. To build from source, use macOS 14 or later and a Swift 6.2 toolchain with the macOS SDK. Development used Xcode 26.3 on Apple silicon. The Swift package has no third-party package dependencies. Piplo has its own npm lockfile.

```sh
swift run Hive
```

For an optimized local application bundle, run the following commands.

```sh
Scripts/package-app.sh
open dist/Hive.app
```

## Use a character in JavaScript

Choose **Export → JavaScript module** to embed an artboard directly in a browser app. Import [Pip.js](Examples/Pip/Pip.js) beside a module script and give the container an explicit size.

```js
import mountPip from "./Pip.js"

const pip = mountPip(document.querySelector("#character"))
document.querySelector("#jump").onclick = () => pip.fire("Jump")
```

The [web starter](Examples/Web/README.md) includes the matching HTML, a React lifecycle example and three playable scenes. Run `python3 Scripts/build-web-demo.py` to generate `dist/Playground.html` and `dist/Hive-Web.zip`.

## Try Midnight Sprint

Choose **File → Open Midnight Sprint example** and press Space. Nia jumps over a pumpkin in the moonlight. Moss, the zombie chasing her, catches a boot on it and goes flying.

[![Nia and Moss on a moonlit road](Examples/Chase/Chase.png)](Examples/Chase/Chase.mp4)

[Open the editable project](Examples/Chase/Chase.hivepack), [play the animation offline](Examples/Chase/Chase.html) or [see the timeline and exports](Examples/Chase/README.md).

The [web benchmark](Docs/Benchmarks.html) compares the same chase in Hive, Rive Canvas Lite and Rive WebGL2. Switch between first visits and cached runtimes to compare download sizes. See the [method and reproduction steps](Docs/Benchmarks.md) for the playback and pixel tests.

The [runtime lab](Docs/Lab.html) extends this comparison to 10, 50 and 100 characters, interactive state machines, animated meshes, live data, phone-sized browser playback, memory stability and independently authored Rive files. [Read the test methods](Docs/Lab.md) or [inspect individual trials](Docs/Lab.json).

## Try Breezy the Kite

Open [Kite.hivepack](Examples/Kite/Kite.hivepack) or choose **File → Open Breezy the Kite example**. Press Space. The turquoise ribbon follows three weighted bones while a script rocks the kite. Widen the artboard to see anchored clouds and a centered kite. The complete project uses **3,859 bytes**. See the [editing walkthrough](Examples/Kite/README.md).

[![Breezy the Kite](Examples/Kite/Kite.png)](Examples/Kite/Kite.gif)

## Try Pip the red panda

Open [Pip.hivepack](Examples/Pip/Pip.hivepack) in Hive or choose **File → Open Pip example**. Press Space for the greeting loop. In **Preview**, hover over Pip to see the ears twitch, click to jump and move away to return to the greeting. The [example folder](Examples/Pip) also contains an editable project, animated SVG and six-second previews.

[![Pip the red panda](Examples/Pip/Pip.gif)](Examples/Pip/Pip.mp4)

Try the [offline interactive page](Examples/Pip/Pip.html) or the [Rive runtime export](Examples/Pip/Pip.riv). The complete compact project is **7,682 bytes**. It contains 97 layers including groups, 48 tracks, 311 keys, three clips and their state machine. There are no bitmap or font assets. The [size report](Examples/Pip/README.md) includes the measured breakdown.

## Try Orbit Buddy

1. Press Space to play Idle. Drag the playhead to inspect a frame. Open the menu beside Idle to switch to Wave or Curious.
2. Choose **Preview**. Hover over the character to tilt its head, then click it to wave. Exit Preview to resume editing.
3. Open **State Machine** and choose **Run**. Use the input controls to test the same transitions. Click a transition label to adjust conditions, timing and crossfade. The Listeners tab maps pointer events to inputs. Bindings maps number and Boolean inputs to layer properties with a multiplier and offset.
4. In **Design**, select the Head group in Layers and change its rotation. In **Animate**, changing a numeric field adds a key at the playhead. A first edit after frame zero also inserts the original value at frame zero. Paint and text edits change the base artwork.
5. Save a copy with Shift-Command-S. Use Command-N for an empty artboard. The project menu also reopens the original example.

## Controls

| Action | Control |
| --- | --- |
| Select, pan, zoom | V, H, trackpad pinch or Command-scroll. Shift-1 resets the view |
| Draw | R rectangle, O ellipse, Y polygon, S star, B pencil, P pen, T text, J bone |
| Finish a pen path | Click the first node to close it. Return or double-click leaves it open. Escape cancels |
| Edit a path | Double-click the path and drag anchors or Bézier handles. Use Layer → Convert to Path for a primitive |
| Select nested artwork | Command-click or double-click. Shift-click adds to or removes from the selection |
| Transform | Drag a corner to resize about the center, Shift-drag for proportional scale. Drag the round handle to rotate |
| Group and reorder | Command-G, Command-[ and Command-]. The Parent control moves a layer into or out of a group or bone |
| Edit geometry | Select static vector siblings and use Layer → Combine Shapes. The backmost item supplies the paint |
| Keyframes | Click a diamond to toggle a key. Drag keys to retime, Option-drag to copy, Shift-drag for a selection box. Double-click or use Easing to edit interpolation |
| Playback | Space, comma and period. Use the sliders button beside the clip name for duration, loop and frame rate |
| Import and save | Command-I, Command-S. Drop artwork or a Hive project onto the editor |
| Undo and redo | Command-Z, Shift-Command-Z |

For a rigid rig, draw two bones and set the lower bone's Parent to the upper bone. Add a separate shape as a target. Set the lower bone's Constraint to Two-bone IK and choose that target. Parent artwork to each bone and move the target in Animate mode. Bone guides disappear during interaction preview and export.

The editor keeps up to 80 in-memory changes. A drag is one undo step. Each editing session writes a recovery draft under `~/Library/Application Support/Hive/` after edits settle. Choose **File → Open recovery draft…** to recover an unsaved copy. Save and Discard clear the current session’s draft. If the project changed on disk, use Save As to keep both versions.

## Outputs

| Format | Contents |
| --- | --- |
| Compact Hive project | Lossless `.hivepack` for the player or editor. Opening creates an editable copy. Use Save to create a regular `.hive` file |
| Hive | All artboards, editable artwork, embedded raster assets, timelines, constraints, meshes, layout, scripts, interactions and bindings |
| JavaScript module | One self-contained browser ES module per artboard, with a separate playback controller per instance |
| Interactive web page | Self-contained HTML for one artboard with SVG timelines, JavaScript controls and pointer interactions. Rig and script motion are sampled. |
| Rive runtime file | Experimental .riv v7 interchange for vector art, standard numeric timelines and simple state machines. Review conversion warnings before sharing. |
| PNG or SVG | Current artboard pose |
| Animated SVG | Selected clip with SMIL timing. Rigged transforms are sampled. Long clips and overshooting curves are approximated |
| GIF | Selected clip, up to 25 fps. Frames stream to a temporary file before replacing the destination |
| MP4 | H.264 at clip frame rate. **MP4 video** is silent. **MP4 video with audio** takes one local WAV, AIFF, MP3 or M4A file and adds AAC audio starting at frame zero. Black behind transparency. Dimensions are rounded up to even pixels in the 16–4096 range |

The audio file is selected only for that export. A shorter track ends early and a longer track is trimmed. The project, live preview and other formats remain silent.

The interactive graph travels in a Hive project. Web and Rive exports support subsets of it. GIF, MP4 and animated SVG play a timeline. Image imports use a single frame. SVG import supports paths, transforms, paint, gradients and common groups. Complex CSS, external resources, some filters and nonrectangular masks have limited or no support. Text uses installed fonts. Convert text to paths for portable artwork.

## Embed in SwiftUI

Add the checkout as a local package in Xcode. Link **HiveKit** and add [Pip.hivepack](Examples/Pip/Pip.hivepack) to the app target’s Copy Bundle Resources. This small view works on macOS 14+ and iOS 17+. Show `PipView()` from your app.

```swift
import Hive
import SwiftUI

struct PipView: View {
    @State private var player: HivePlayer?
    @State private var errorMessage: String?

    var body: some View {
        VStack {
            if let player {
                HiveView(player: player)
                    .aspectRatio(player.size, contentMode: .fit)
                    .accessibilityHidden(true)
                Text(player.stateName ?? "Ready")
                Button("Jump") { player.fire("Jump") }
            } else if let errorMessage {
                Text(errorMessage)
            } else {
                ProgressView()
            }
        }
        .task {
            guard player == nil else { return }
            do { player = try HivePlayer(resource: "Pip") }
            catch { errorMessage = error.localizedDescription }
        }
    }
}
```

Use one player per independent view. For resources owned by a Swift package target use `bundle: .module`. For document data use `try HivePlayer(data: data)`. For a scrubber, load a timeline by name and [seek in seconds](Docs/Playback.md). For interactive controls, keep the state machine and [inspect the available inputs](Docs/iOS.md#discover-timelines-and-inputs).

## Engineering and verification

Run `Scripts/check-all.sh` on a logged-in Mac with Xcode, an iOS simulator runtime, Node 24 and Chrome. It runs the editor, optimized build, performance, browser, demo and iOS checks without publishing anything. [Test strategy and regression fixtures](Docs/Testing.md) · [Local and distribution packaging](Docs/Operations.md#prepare-a-release)

The [handbook](Docs/Handbook.html) brings together the [component architecture](Docs/Architecture.md), [runtime sequence and state diagrams](Docs/RuntimeFlows.md), [entity relationships](Docs/EntityRelationships.md), [field dictionary](Docs/DataDictionary.md), [timing tests](Docs/RefreshRates.md) and [operations guide](Docs/Operations.md). The [documentation index](Docs/README.md) links all example guides, benchmark reports and raw trials.

- `Sources/HiveEngine` contains the C++ sampler and a C-compatible boundary. The caller owns the contiguous key, range and output buffers. Sampling performs binary search and bracketed cubic time inversion without heap allocation in the C++ loop.
- `Sources/Hive` contains the document model, validation, editing transactions, renderer and playback. The editor and public player use the same pose sampler, binding logic and constraint solver.
- `Sources/HiveDesktop` launches the macOS application. `Scripts/package-app.sh` generates the icon, assembles the bundle and verifies its local signature.
- `Scripts/check.sh` runs strict formatting checks and tests with compiler warnings treated as errors. `HIVE_UI=1 Scripts/check.sh` also hosts an offscreen AppKit window, sends mouse events and writes screenshots into `.build/snapshots`. This needs a logged-in macOS GUI session.
- `HIVE_BENCHMARK=1 swift test -c release --filter benchmarkAnimation` measures 360 offscreen frames at 960 × 600, including pose, scene construction, drawing and flush. Peak RSS includes the test host. This benchmark excludes the editor UI and display compositing.

- `Scripts/check-ios.sh` builds the shared target for iOS. `Scripts/smoke-ios.sh` checks the public package from a separate simulator host.
- `xcrun swift Scripts/check-web.swift Examples/Pip/Pip.html` verifies WebKit playback. See the [Rive test instructions](Docs/Riv.md) for independent official runtime checks.
- `python3 Scripts/build-coverage.py` regenerates the searchable HTML report from the Markdown inventory.

Use [the handbook build steps](Docs/Operations.md#build-the-offline-handbook) to refresh the offline reader after documentation changes. See the [coverage notes](Docs/Coverage.md) for limitations and the documented Rive workflows used as references.
