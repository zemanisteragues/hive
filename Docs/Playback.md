# Control native playback

Use this guide when a SwiftUI app needs a scrubber, slow motion, or synchronization with its own clock. It covers HiveKit on macOS and iOS. For setup and bundle placement, follow the [native integration guide](iOS.md). Browser modules have a [separate API](Web.md).

## Choose a timeline or a state machine

Both examples use [Pip.hivepack](../Examples/Pip/Pip.hivepack) from the app's resources. Call player APIs on the main actor.

| Goal | Create the player | Control it with |
| --- | --- | --- |
| Make Pip react to an event | `try HivePlayer(resource: "Pip")` | `fire("Jump")`, `set("Hover", to: 1)`, `stateName` |
| Scrub Pip's jump | `try HivePlayer(resource: "Pip", animation: "Hop")` | `seek(to:)`, `currentTime`, `duration` |
| Try another timeline | Read `animationNames` on a loaded player and pass a name to a new player's `animation:` parameter | Names are case-sensitive. A state name can differ from a timeline name. |

Omitting `animation:` starts the selected artboard's state machine when it has states. Otherwise it runs the first timeline. A standalone timeline continues to use scripts and input bindings. A trigger cannot change its selected timeline.

## Scrub a single timeline

Add this view to your app and present `JumpScrubber()`. It opens paused at the peak of Pip's jump. The slider moves through the full 1.1-second timeline. Dragging holds the selected pose until you resume playback.

```swift
import Hive
import SwiftUI

struct JumpScrubber: View {
    @State private var player: HivePlayer?
    @State private var failure: String?

    var body: some View {
        VStack {
            if let player, let duration = player.duration {
                HiveView(player: player)
                    .aspectRatio(player.size, contentMode: .fit)
                    .accessibilityHidden(true)
                Slider(
                    value: Binding(
                        get: { player.currentTime ?? 0 },
                        set: { seconds in
                            player.paused = true
                            player.seek(to: seconds)
                        }
                    ),
                    in: 0...duration
                ) {
                    Text("Jump position in seconds")
                }
                Button(player.paused ? "Play" : "Pause") {
                    if player.paused, player.currentTime == duration {
                        player.seek(to: 0)
                    }
                    player.paused.toggle()
                }
                Button("Half speed") { player.setPlaybackRate(0.5) }
                Button("Normal speed") { player.setPlaybackRate(1) }
            } else if let failure {
                Text(failure)
            } else {
                ProgressView()
            }
        }
        .task {
            guard player == nil else { return }
            do {
                let hop = try HivePlayer(resource: "Pip", animation: "Hop")
                hop.paused = true
                hop.seek(to: 0.5)
                player = hop
            } catch {
                failure = error.localizedDescription
            }
        }
    }
}
```

The view stores the player in `@State` so a SwiftUI body update does not restart the animation. The slider and buttons provide accessible control of the decorative preview. In a host where the artwork communicates information, expose the corresponding status as accessible text.

### Time, speed and endpoints

- `duration` is one forward pass in seconds. `currentTime` is the displayed position, including fractional frames. Both return `nil` on a state machine because input history and transitions determine its pose.
- `seek(to:)` accepts seconds. For frame 30 at 60 fps, use `player.seek(to: 30.0 / 60.0)`. Finite times clamp to the start or end. Seeking preserves inputs, speed and pause state. A nonfinite time or a state-machine player returns `false` without changing the pose.
- `setPlaybackRate(_:)` multiplies future elapsed time, including transition timing and crossfades. The default is 1. At 0.5, one real second advances half a second. Zero, negative and nonfinite rates return `false` and leave the prior rate intact. Pause with `player.paused = true`. For a reverse scrub, send decreasing absolute times.
- `reset()` restores the initial state, input values and time zero, unpauses playback and **keeps the chosen rate**. To restore normal speed too, call `setPlaybackRate(1)`.

| Timeline behavior | Seek to the exact end | Next positive time step while unpaused |
| --- | --- | --- |
| Once | Shows the last pose | Holds the last pose and pauses. Seek back and clear `paused` to replay. |
| Loop | Shows the last pose | Wraps into the next cycle. Ordinary playback wraps when it reaches the boundary. |
| Ping-pong | Shows the turnaround pose | Travels backward. Seeking to an interior point starts on the forward pass. |

## Let your app supply time

The default `HiveView(player:)` uses a display link. A custom display-rate preference changes how often the app can draw, while playback rate changes how fast the animation runs. Use one automatic clock per player.

Choose `.manual` when a game loop, video scrubber or test supplies time. The view still observes the player and accepts pointer events, but it never steps the player itself. The following view advances an interactive Pip player only when you press a button. Construct the player once in the parent and pass it in.

```swift
import Hive
import SwiftUI

struct StepperPreview: View {
    let player: HivePlayer

    var body: some View {
        VStack {
            HiveView(player: player, clock: .manual)
                .aspectRatio(player.size, contentMode: .fit)
            Text(player.stateName ?? "Ready")
            Button("Jump") {
                if player.fire("Jump") {
                    player.advance(seconds: 0)
                }
            }
            Button("Step 1/60 second") {
                player.advance(seconds: 1.0 / 60.0)
            }
        }
    }
}
```

Starting from **Hello**, press **Jump** to enter **Hop**. The zero-time update consumes the trigger and starts the crossfade. At normal speed, 30 steps reach the peak and 66 steps complete the hop. A step evaluates at most one state transition. A single large step cannot reproduce a history of timed input events. For deterministic replay, record input changes and elapsed intervals in order, then replay the same sequence from reset.

| Source of time | Call | Check |
| --- | --- | --- |
| Absolute playhead such as a video timestamp | `player.seek(to: playheadSeconds)` on a standalone timeline | A seek ignores playback rate. Use the media clock's current position. |
| Game loop or test fixture | `player.advance(seconds: delta)` with elapsed time **since the previous step** | A step applies playback rate once. Keep `paused` false when driving this way. |
| Secondary view of the same player | `HiveView(player: player, clock: .manual)` | Let the primary view own automatic playback. No second clock is needed. |

## Troubleshoot playback

| Symptom | What to check |
| --- | --- |
| Slider is empty or `seek` returns false | Inspect `animationNames` and select a timeline with `animation:`. Verify that the supplied time is finite. |
| Trigger is accepted but the pose stays still | An accepted trigger is queued. In manual mode, advance the unpaused player. Check `stateName`, the active state's transition conditions and whether you selected a standalone clip. |
| Playback appears too fast | Keep one clock per player. Check that your update passes a delta in seconds, and that you have not already multiplied by `playbackRate`. |
| An update has no effect | Look for `paused == true`, a completed one-shot, negative or nonfinite steps, or scaled intervals so large they cannot represent individual milliseconds. |
| App returns from the background without catching up | The automatic clock discards display gaps over 250 ms. Use manual seeking to follow an external playhead across interruptions. |
| Display-link test reports no automatic playback | Run in a logged-in Mac session with the display awake. An asleep screen can stop display callbacks even when the app's test window exists. |

From the repository root, run `swift test --filter HivePlaybackTests` for [playhead and state-machine tests](../Tests/HiveTests/HivePlaybackTests.swift). Run `HIVE_UI=1 Scripts/check.sh` on an awake Mac for the [automatic and manual clock lifecycle test](../Tests/HiveTests/DisplayLifecycleTests.swift). See [display cadence](iOS.md#display-cadence) and [test coverage](Testing.md) for more detail.
