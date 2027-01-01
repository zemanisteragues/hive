# Your first Hive project

Hive lets you draw a scene once and control it from an app or browser. In this guide you’ll use Pip, the bundled red panda. **Jump** is an instruction you send. **Hop** is the animation it starts. You can try either path without creating an account or installing a cloud service.

## Pick one route

| Goal | What you need | First result |
| --- | --- | --- |
| See it working immediately | A modern browser | Open [Pip.html](../Examples/Pip/Pip.html) from disk. Click Pip to jump. |
| Edit a project | macOS 14+, Swift 6.2+ and the macOS SDK | Run `./hive edit`. Open **Help → Getting Started**. |
| Embed in a native app | Same Mac tools, plus Xcode for iOS 17+ | Run `./hive demo` or use [the Xcode guide](iOS.md#embed-the-player). |
| Add animation to a web page | Python 3.7+ and a modern browser | Run `./hive web` and visit [the local starter](http://127.0.0.1:8000/Web/). |

You can also [download the Mac preview](https://hive.vimanyusharma.com/#download) to try the editor on Apple silicon with macOS 14 or later. This test build is unnotarized and macOS may block it. The command-line tools below require a source checkout. Run them in Terminal from the folder containing [Package.swift](../Package.swift), [hive](../hive) and this Docs folder.

## Verify the native setup

Run these commands from the checkout. The first Swift build takes longer because it compiles the player and C++ sampler. Subsequent runs reuse SwiftPM’s build directory.

```sh
./hive doctor
./hive check
./hive inspect Examples/Pip/Pip.hivepack
```

Look for **PASS HiveKit loaded Pip**. The check runs an independent client with the same public API an app uses. It tests Hello → Hop → Hello, then renders two different poses of a paused timeline. The inspector prints the following names for the sample.

| Item | Value | What to try |
| --- | --- | --- |
| Artboard | Pip, 640 × 640 | Give the view a square frame. |
| Timelines | Hello, Hop, Listen | Choose one by name when you need precise time control. |
| Trigger | Jump | Send `player.fire("Jump")` once. |
| Boolean | Hover | Send `player.set("Hover", to: 1)` to enter Listen, then send 0 to leave. |

Run `./hive demo`. Click **Jump** and watch the label change temporarily to **Hop**. Choose **½×** and repeat. If the Mac uses Reduce Motion, the example starts paused. Press **Play** to start. The [starter source](../Examples/Starter/Sources/HiveStarter/StarterView.swift) keeps the player in SwiftUI state so a view update preserves playback.

## Animate a shape

1. Run `./hive edit`. Choose **Help → Getting Started** and press **Preview Pip** to see a finished example. Click Pip, then press Escape to leave preview. If you have unsaved work, save it before switching projects.
2. Choose **File → New project** and **Tools → Focus artboard**. Press **1** for Design, then **R** and Return to insert a rectangle. It should be selected in Layers.
3. Press **2** for Animate. Click the ruler at frame 30. Click the rectangle and drag it to the right. The first edit after frame zero creates a starting key and a destination key. If you see only one position, check that Animate was selected before the drag.
4. Drag the playhead to zero and press Space. The rectangle should travel to its new position. Press Space to stop. Select the keys and try **Easing** to change the feel of the move.
5. Choose **File → Save** and keep this editable `.hive` as your master. Reopen it and scrub between the keys. Use **File → Export → Compact Hive project** for the native player.

For keyboard-only practice, keep focus on the artboard. After step 2 press **2**, step forward with period, then press Shift–Right Arrow. Press Home to return to frame zero. See the [complete keyboard guide](Accessibility.md).

## Choose a delivery format

| What should the recipient do? | Use | Verify before sharing |
| --- | --- | --- |
| Edit the project later | Save a `.hive` file | Reopen it. Confirm layers and keyframes are editable. |
| Respond to a tap or app event in SwiftUI | Export a compact `.hivepack` | Run `./hive inspect "My Scene.hivepack"`. Bundle the file, choose the right artboard and wire a real input. |
| Respond to a browser event | Export a JavaScript module | Serve the page over HTTP. Give the host a size and release the player when the component disappears. |
| Open an offline demonstration | Export an interactive web page | Open the exported HTML and test input without the network. |
| Watch a recording | Export MP4 or GIF | Check the selected timeline. MP4 with audio takes a separate sound file for that export. |
| Use a still image | Export PNG or SVG | Scrub to the desired pose before exporting. |

A rectangle with two keyframes has a timeline. It only responds to an app trigger if you author a matching input and transition. As a first exercise, open **File → Open Pip example**, switch to **State Machine**, and run the graph. Follow the Jump trigger from Hello to Hop. Try the same action from the [native starter](../Examples/Starter/README.md) or [web starter](../Examples/Web/README.md).

## Integrate your own project

1. Run `./hive inspect "/path/to/My Scene.hivepack"`. For another artboard, append its exact name, for example `./hive inspect "Scenes.hive" "Settings icon"`. The inspector reads the file without saving changes.
2. Choose a state machine for interaction history or a specific timeline for seeking. See [playback controls](Playback.md). Use the names printed by the inspector. File, artboard, timeline and trigger names may all differ.
3. Follow the [native integration](iOS.md) or [browser integration](Web.md) instructions. Replace the sample resource and control names together. For web delivery, export a new module whenever you change the master.
4. Test the initial pose, one trigger, pause and resume, leaving the screen and returning. Check the result with reduced motion and with a keyboard. Provide ordinary buttons for actions otherwise available only on the drawing.

## Shortcuts and underlying commands

| Shortcut | Equivalent action |
| --- | --- |
| `./hive help` | Print the available commands without compiling. |
| `./hive doctor`, `./hive doctor ios`, `./hive doctor web` | Check prerequisites for the selected route. No tools are installed. |
| `./hive check` | `swift run --package-path Examples/Starter HiveStarter --check` |
| `./hive demo` | `swift run --package-path Examples/Starter HiveStarter` |
| `./hive inspect Examples/Pip/Pip.hive` | `swift run --package-path Examples/Starter HiveStarter --inspect Examples/Pip/Pip.hive` |
| `./hive lint My.hive` | `swift run Hive lint My.hive`. Reports each problem with its layer or track. See [scripted animations](Agents.md). |
| `./hive render My.hive` | `swift run Hive render My.hive`. Writes a contact sheet or single frames as PNG. |
| `./hive spec` | Print [the project format on one page](Spec.md). |
| `./hive edit` | `swift run Hive` |
| `./hive web` | `python3 -m http.server 8000 --bind 127.0.0.1 --directory Examples` |

The local web command serves the Examples directory on loopback. Press Control-C when done. Node and Chrome are needed for the automated browser tests. The simple web starter uses prebuilt files.

If something fails, find the symptom in [Troubleshooting](Troubleshooting.md). To work on Hive itself, see [Testing](Testing.md), [Architecture](Architecture.md) and [Operations](Operations.md).
