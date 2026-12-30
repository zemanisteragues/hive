# Hive for iOS

Embed a local Hive project in an iOS 17+ or macOS 14+ SwiftUI app. The editor runs on macOS. Start with [Pip.hivepack](../Examples/Pip/Pip.hivepack), a character with three timelines and two inputs.

## Embed the player

1. In Xcode, add this checkout as a local Swift package. Choose the folder containing [Package.swift](../Package.swift) and link the **HiveKit** library product to your app target. The Swift module is named **Hive**.
2. Drag `Examples/Pip/Pip.hivepack` into the app project. Select the app target in Target Membership. Check **Build Phases → Copy Bundle Resources** for one copy of the file.
3. Add the code below in a new Swift file. Display `CharacterView()` in your existing screen and run it. No separate editor process, npm installation or web server is needed.

```swift
import Hive
import SwiftUI

@MainActor
struct CharacterView: View {
    @State private var player: HivePlayer?
    @State private var failure: String?

    var body: some View {
        VStack {
            if let player {
                HiveView(player: player)
                    .aspectRatio(1, contentMode: .fit)
                    .frame(maxWidth: 320)
                    .accessibilityHidden(true)
                Text(player.stateName ?? "Ready")
                Button("Jump") { player.fire("Jump") }
            } else if let failure {
                Text(failure)
            } else {
                ProgressView()
            }
        }
        .task {
            guard player == nil else { return }
            do {
                player = try HivePlayer(resource: "Pip")
            } catch {
                failure = error.localizedDescription
            }
        }
    }
}
```

The initial label reads **Hello**. Tap **Jump** to see **Hop** for 1.1 seconds, then **Hello** again when no hover input is active. The native button and state label make the interaction available independently of the artwork. This example hides the decorative drawing from assistive technology. Supply equivalent named controls for every essential action when adapting the sample.

Keep one player in `@State` per independently controlled view. Recreating it inside `body` can restart the animation when unrelated UI changes. The [Pip demo](../Examples/iOS/Sources/PipDemo/PipDemo.swift) adds Listen and Pause. To embed this same SwiftUI view in UIKit, present a `UIHostingController(rootView: CharacterView())` from a view controller. In AppKit, use an `NSHostingView(rootView: CharacterView())` with a nonzero frame or layout constraints.

## Choose the right bundle

| How the file is included | Construction |
| --- | --- |
| App target resources | `try HivePlayer(resource: "Pip")` |
| Both formats in the same bundle | `try HivePlayer(resource: "Pip.hive")` explicitly selects JSON. The bare name prefers `.hivepack`. |
| Calling Swift package target declares `resources: [.copy("Pip.hivepack")]` | `try HivePlayer(resource: "Pip", bundle: .module)` |
| Calling Swift package target preserves a folder with `.copy("Characters")` | `try HivePlayer(resource: "Characters/Pip", bundle: .module)` |
| File URL, downloaded bytes or a document picker | Read the data in the host, then use `try HivePlayer(data: data)`. Avoid blocking the UI on file or network I/O. |

The resource initializer reads synchronously from the chosen bundle. Use it for small shipped assets. Supply a relative resource name, including any preserved folders. A damaged pack raises an error even if a JSON copy exists, so a broken release asset is visible. SwiftPM generates `Bundle.module` only in targets with resources. Pass it from the target that owns the file.

## Discover timelines and inputs

First load the project without specifying an artboard or animation. Inspect the following properties in the debugger before wiring controls.

| Expression | Result with Pip | Use |
| --- | --- | --- |
| `player.artboardNames` | `["Pip"]` | Select a different board at initialization with `artboard:`. The first board is the default. |
| `player.artboardName` | `"Pip"` | Confirm which artboard loaded. |
| `player.animationNames` | `["Hello", "Hop", "Listen"]` | Pass an exact timeline name to `animation:` for standalone playback. |
| `player.inputs` | `["Jump", "Hover"]` | Check the spelling used by host controls. |
| `player.inputDescriptors` | Jump is a trigger. Hover is a Boolean. Both start at 0. | Each descriptor has `name`, `type` and `initialValue`. The type is `.trigger`, `.boolean` or `.number`. |
| `player.stateName` | `"Hello"` at startup | Observe the current machine state or standalone timeline name. |

Use `player.fire("Jump")` for a trigger. Use `player.set("Hover", to: 1)` for Listen and send 0 to leave it. A number input accepts a finite `Double`. Each call returns whether the input was accepted. Transitions run on the next time step when their conditions are satisfied. A trigger is consumed on that step even if no transition matched.

`HivePlayer` is main-actor isolated. `HiveView` supplies its own clock by default. For deterministic tests, load a separate player, call `fire("Jump")`, then `advance(seconds: 0.03)` and check that `stateName` is `"Hop"`. See [Playback](Playback.md) for timeline seeking, speed changes and using a host clock.

## Troubleshoot native integration

| Symptom | Check and fix |
| --- | --- |
| No such module HiveKit | Link the HiveKit product and write `import Hive`. Ensure the dependency is attached to the target compiling this file. |
| Resource lookup fails | Read the bundle name in the error. Check target membership, exact filename, case and folder layout. SwiftPM callers usually need `bundle: .module`. |
| Unknown artboard or animation | Omit both arguments, inspect `artboardNames`, then load the desired board and inspect its `animationNames`. Names are case-sensitive. |
| Jump returns false | Check `inputDescriptors`. `Jump` is the trigger and `Hop` is a timeline. Calling `fire("Hover")` also returns false because Hover is a Boolean. |
| Jump is accepted but nothing changes | Omit `animation:` to play the state machine. Check `paused`, scene visibility, the clock and outgoing transitions on the active state. |
| Blank or cropped artwork | Give the host a visible, nonzero frame. Match the aspect ratio to `player.size.width / player.size.height` for other artboards. |
| Playback runs too quickly | Give each independent view a separate player. Use a single clock per player. |
| Main actor isolation error | Create and mutate the player on the main actor. Move file fetching to a separate task or service and hand the bytes to the view. |
| An older runtime rejects the project | Check that the project opens in the matching editor revision. Upgrade the linked package for newer features and copy a fresh export into the host. |

## Display cadence

`HiveView(player: player)` requests up to 120 Hz from the display link. To favor a lower rate use `HiveView(player: player, preferredFramesPerSecond: 60)`. The preference is clamped to 10–120. Changing it leaves the player’s timeline intact. The clock stops while paused, when the view disappears or when the app enters the background.

For a high-refresh iPhone host, add the following entry inside the app’s Info.plist dictionary. [PipDemo](../Examples/iOS/Info.plist) includes it. Apple explains [how ProMotion rate requests work](https://developer.apple.com/documentation/quartzcore/optimizing-iphone-and-ipad-apps-to-support-promotion-displays). Device support and system policy determine actual cadence. See [playback verification](RefreshRates.md).

```xml
<key>CADisableMinimumFrameDurationOnPhone</key>
<true/>
```

## Play Graveyard Dash offline

Add [Dash.html](../Examples/Dash/Dash.html) to the app target's bundle resources alongside Pip. A game controller button appears at the top of the sample screen. Tap it to open [the SwiftUI game view](../Examples/iOS/Sources/PipDemo/DashGameView.swift), then turn the phone sideways for larger controls. Tap the close button to return to Pip.

Pip renders natively through HiveKit. Graveyard Dash runs its exported JavaScript in an embedded `WKWebView`. The sample opens the local HTML with read access limited to that file. The artwork, rules and controls travel inside the page. No server or network connection is needed.

## Reproduce the simulator check

Run these commands from the repository root with Xcode, Swift 6.2 and a compatible iOS Simulator runtime installed.

```sh
Scripts/check-ios.sh
Scripts/smoke-ios.sh
```

The first command builds the shared library for the simulator. The second builds [a separate package](../Examples/iOS/Package.swift) against its public API and installs the app on a temporary iPhone 15 simulator. It loads the delivered archive, checks **Hello → Listen → Hop → Listen → Hello**, and compares rendered frames of Hello and Hop. It saves the app screenshot to `.build/snapshots/Pip-iOS.png`, then shuts down and deletes only the device it created.

To run the same native test followed by the offline game in WebKit on that simulator, use the combined check.

```sh
HIVE_IOS_DASH=1 Scripts/smoke-ios.sh
```

The app requests landscape, loads the bundled export, sends synthetic pointer events to Jump and Slide, clicks Pause and Resume, loses a run and retries. The test steps the public game clock between inputs. It saves a WebKit snapshot and the observed stage data to `.build/snapshots/Dash-iOS.png` and `.build/snapshots/Dash-iOS.json`. Set `HIVE_DASH_IOS_SCREENSHOT` to change the output path.

The [winning screen](../Examples/iOS/Dash-iOS.png) and [stage report](../Examples/iOS/Dash-iOS.json) came from an iPhone 15 simulator running iOS 26.3.1. These checks use the default exported courses.

| Stage | Outcome | Stars so far | Score so far | Lives |
| --- | --- | ---: | ---: | ---: |
| 1 | Clear | 10 | 2,500 | 3 |
| 2 | Clear | 22 | 5,550 | 3 |
| 3 | Won | 36 | 9,150 | 3 |

The [captured app screen](../Examples/iOS/Pip-iOS.png) shows Pip in the Hello state on an iPhone 15 simulator running iOS 26.3.1. Set `HIVE_IOS_DEVICE` to another installed device type identifier or `HIVE_IOS_SCREENSHOT` to another destination. The test uses a simulated device and programmatically generated inputs. Physical device deployment, App Store signing, real touch gestures and performance profiling need separate verification.
