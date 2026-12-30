import Hive
import SwiftUI

@main
struct PipDemo: App {
    var body: some Scene {
        WindowGroup { DemoScreen() }
    }
}

private struct DemoScreen: View {
    @State private var player: HivePlayer?
    @State private var message: String?
    @State private var listening = false
    @State private var showDash = ProcessInfo.processInfo.arguments.contains("--dash-smoke")
    private let dash = Bundle.main.url(forResource: "Dash", withExtension: "html")
    private let ink = Color(red: 0.08, green: 0.24, blue: 0.23)
    private let leaf = Color(red: 0.10, green: 0.44, blue: 0.31)

    var body: some View {
        ZStack {
            Color(red: 226 / 255, green: 246 / 255, blue: 237 / 255).ignoresSafeArea()
            if let message {
                ContentUnavailableView(
                    "Couldn’t open Pip", systemImage: "exclamationmark.triangle",
                    description: Text(message))
            } else if let player {
                content(player)
            } else {
                ProgressView()
            }
        }
        .preferredColorScheme(.light)
        .fullScreenCover(isPresented: $showDash) {
            if let dash { DashGameView(url: dash) }
        }
        .task {
            do {
                guard player == nil else { return }
                let pip = try HivePlayer(resource: "Pip")
                if ProcessInfo.processInfo.arguments.contains("--measure-display") {
                    guard let url = Bundle.main.url(forResource: "Pip", withExtension: "hivepack") else {
                        throw CocoaError(.fileNoSuchFile)
                    }
                    try await SmokeTest.measureDisplay(Data(contentsOf: url))
                }
                if ProcessInfo.processInfo.arguments.contains("--smoke") {
                    try SmokeTest.run()
                    try SmokeTest.report("PASS")
                }
                player = pip
            } catch {
                message = error.localizedDescription
                if ProcessInfo.processInfo.arguments.contains("--smoke") {
                    try? SmokeTest.report("FAIL \(error.localizedDescription)")
                }
                if ProcessInfo.processInfo.arguments.contains("--measure-display") {
                    try? SmokeTest.report("FAIL \(error.localizedDescription)", name: "display.txt")
                }
            }
        }
    }

    private func content(_ player: HivePlayer) -> some View {
        VStack(spacing: 0) {
            HStack {
                Label("Hive Player", systemImage: "hexagon.fill").font(.headline)
                Spacer()
                if dash != nil {
                    Button {
                        showDash = true
                    } label: {
                        Image(systemName: "gamecontroller.fill")
                            .frame(width: 44, height: 44)
                            .background(.white.opacity(0.8), in: Circle())
                    }
                    .accessibilityLabel("Play Graveyard Dash")
                }
                Button {
                    player.paused.toggle()
                } label: {
                    Image(systemName: player.paused ? "play.fill" : "pause.fill")
                        .frame(width: 44, height: 44)
                        .background(.white.opacity(0.8), in: Circle())
                }
                .accessibilityLabel(player.paused ? "Play" : "Pause")
            }.padding(.horizontal, 26).padding(.vertical, 12)
            HiveView(player: player)
                .accessibilityLabel("Pip the red panda")
                .accessibilityHint("Tap Pip to jump")
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            VStack(spacing: 20) {
                HStack {
                    Text("Pip").font(.system(.largeTitle, design: .rounded, weight: .bold))
                    Spacer()
                    HStack(spacing: 6) {
                        Circle().fill(leaf).frame(width: 7, height: 7)
                        Text(player.paused ? "Paused" : (player.stateName ?? "Ready"))
                            .font(.subheadline.weight(.medium))
                    }.padding(.horizontal, 12).padding(.vertical, 7)
                        .background(leaf.opacity(0.09), in: Capsule())
                }
                HStack(spacing: 12) {
                    Button {
                        listening.toggle()
                        player.set("Hover", to: listening ? 1 : 0)
                        player.paused = false
                    } label: {
                        Label(listening ? "Wave" : "Listen", systemImage: listening ? "hand.wave" : "ear")
                            .frame(maxWidth: .infinity).frame(height: 48)
                            .background(leaf.opacity(0.11), in: Capsule())
                    }
                    Button {
                        player.fire("Jump")
                        player.paused = false
                    } label: {
                        Label("Jump", systemImage: "arrow.up")
                            .frame(maxWidth: .infinity).frame(height: 48)
                            .background(leaf, in: Capsule()).foregroundStyle(.white)
                    }
                }.font(.headline)
            }.padding(24).background(.white, in: RoundedRectangle(cornerRadius: 30))
                .padding(.horizontal, 20).padding(.bottom, 18)
        }.frame(maxWidth: 600).foregroundStyle(ink)
    }
}
