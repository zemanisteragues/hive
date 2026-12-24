# Hive for iOS

The Swift package includes a SwiftUI player for iOS 17 and later. Add the repository as a local package in Xcode, link the **HiveKit** library product to an app target, and use `import Hive`. Copy [Pip.hivepack](../Examples/Pip/Pip.hivepack) into the target's bundle resources. The macOS app handles authoring.

## Embed the player

The [Pip example](../Examples/iOS/Sources/PipDemo/PipDemo.swift) loads the bundled character, shows the current state and provides Listen, Jump and Pause controls. Keep one player instance per view. This minimal version starts the default state machine when the view appears.

```swift
import Hive
import SwiftUI

struct CharacterView: View {
    @State private var player: HivePlayer?
    @State private var failure: String?

    var body: some View {
        VStack {
            if let player {
                HiveView(player: player).aspectRatio(1, contentMode: .fit)
                Button("Jump") { player.fire("Jump") }
            } else if let failure {
                Text(failure)
            }
        }
        .task {
            guard player == nil else { return }
            do {
                guard let file = Bundle.main.url(forResource: "Pip", withExtension: "hivepack") else {
                    throw CocoaError(.fileNoSuchFile)
                }
                player = try HivePlayer(data: Data(contentsOf: file))
            } catch {
                failure = error.localizedDescription
            }
        }
    }
}
```

`HivePlayer` is main-actor isolated. It accepts a Hive project or HivePack. Pass an artboard name with `artboard:` or select a single timeline with `animation:`. `HiveView` drives playback while visible. For deterministic tests, advance a separate player with `advance(seconds:)`.

Set the Boolean input with `player.set("Hover", to: 1)` to enter Listen and send 0 to leave it. The example includes this control so a touch screen can exercise pointer behavior. `player.fire("Jump")` triggers Hop. Both calls return a Boolean indicating whether the player accepted the input.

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
