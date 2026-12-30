import Hive
import SwiftUI

/// The same view works in an iOS app. Use .main for resources in an app target.
struct StarterView: View {
    @State private var player: HivePlayer?
    @State private var failure: String?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 16) {
            if let player {
                HiveView(player: player)
                    .aspectRatio(player.size, contentMode: .fit)
                    .clipShape(RoundedRectangle(cornerRadius: 20))
                    .accessibilityHidden(true)
                Text("Pip · " + (player.stateName ?? "Ready"))
                    .font(.title2.weight(.semibold))
                HStack {
                    Button("Jump") {
                        if player.fire("Jump") { player.paused = false }
                    }
                    .buttonStyle(.borderedProminent)
                    Button(player.paused ? "Play" : "Pause") { player.paused.toggle() }
                    Picker(
                        "Speed",
                        selection: Binding(
                            get: { player.playbackRate },
                            set: { player.setPlaybackRate($0) })
                    ) {
                        Text("½×").tag(0.5)
                        Text("1×").tag(1.0)
                        Text("2×").tag(2.0)
                    }.fixedSize()
                }
                .controlSize(.large)
                .onChange(of: reduceMotion) { _, reduced in
                    if reduced { player.paused = true }
                }
            } else if let failure {
                ContentUnavailableView(
                    "Couldn’t load Pip", systemImage: "exclamationmark.triangle", description: Text(failure))
            } else {
                ProgressView("Loading Pip")
            }
        }
        .padding(24)
        .task {
            guard player == nil else { return }
            do {
                let pip = try HivePlayer(resource: "Pip", bundle: .module)
                pip.paused = reduceMotion
                player = pip
            } catch {
                failure = error.localizedDescription
            }
        }
    }
}
