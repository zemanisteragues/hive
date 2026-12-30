import AppKit
import Hive
import SwiftUI

struct StarterApp: App {
    var body: some Scene {
        Window("Hive Starter", id: "pip") {
            StarterView()
                .frame(minWidth: 420, minHeight: 500)
                .onAppear { NSApp.activate(ignoringOtherApps: true) }
        }
        .defaultSize(width: 460, height: 544)
    }
}

struct Diagnostic: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

/// Smoke test from a client package, without @testable or access to the editor.
@MainActor
func verifyPip() throws {
    let player = try HivePlayer(resource: "Pip", bundle: .module)
    guard player.stateName == "Hello", player.fire("Jump") else {
        throw Diagnostic("Expected the Pip sample to start in Hello and accept Jump.")
    }
    player.advance(seconds: 0.03)
    guard player.stateName == "Hop" else { throw Diagnostic("Jump did not enter Hop.") }
    player.advance(seconds: 1.2)
    guard player.stateName == "Hello" else { throw Diagnostic("Hop did not return to Hello.") }
    let clip = try HivePlayer(resource: "Pip", bundle: .module, animation: "Hop")
    clip.paused = true
    let view = HiveView(player: clip, clock: .manual).frame(width: 180, height: 180)
    func pixels() throws -> Data {
        guard let bytes = ImageRenderer(content: view).cgImage?.dataProvider?.data else {
            throw Diagnostic("Could not render the sample. Run the check in a logged-in Mac session.")
        }
        return bytes as Data
    }
    let start = try pixels()
    guard clip.seek(to: 0.45), try pixels() != start else {
        throw Diagnostic("Seeking to 0.45 seconds left the Hop pose unchanged.")
    }
    print("PASS HiveKit loaded Pip, ran Hello → Hop → Hello and rendered two distinct Hop poses.")
}

@MainActor
func inspect(_ path: String, artboard: String?) throws {
    let url = URL(fileURLWithPath: path)
    let info = try url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
    guard info.isRegularFile == true, let size = info.fileSize, size <= 257 * 1024 * 1024 else {
        throw Diagnostic("Choose a local .hive or .hivepack file up to 257 MiB.")
    }
    let data = try Data(contentsOf: url, options: .mappedIfSafe)
    let first = try HivePlayer(data: data)
    let names = first.artboardNames.map { String(reflecting: $0) }.joined(separator: ", ")
    let player: HivePlayer
    if let artboard, artboard != first.artboardName {
        guard first.artboardNames.contains(artboard) else {
            throw Diagnostic("Unknown artboard \(String(reflecting: artboard)). Choose from \(names).")
        }
        player = try HivePlayer(data: data, artboard: artboard)
    } else {
        player = first
    }
    print("Artboards", names)
    print("Selected", String(reflecting: player.artboardName), "·", player.size)
    print("Timelines", player.animationNames.map { String(reflecting: $0) }.joined(separator: ", "))
    if let state = player.stateName { print("Starts in", String(reflecting: state)) }
    if player.inputDescriptors.isEmpty { print("No inputs on this artboard.") }
    for input in player.inputDescriptors {
        let name = String(reflecting: input.name)
        let example = input.type == .trigger ? "player.fire(\(name))" : "player.set(\(name), to: 1)"
        print("\(input.type.rawValue) \(name) · initial \(input.initialValue) · \(example)")
    }
}

let arguments = Array(CommandLine.arguments.dropFirst())
do {
    if arguments.isEmpty {
        NSApplication.shared.setActivationPolicy(.regular)
        StarterApp.main()
    } else if arguments == ["--check"] {
        try verifyPip()
    } else if arguments.first == "--inspect", (2...3).contains(arguments.count) {
        try inspect(arguments[1], artboard: arguments.count == 3 ? arguments[2] : nil)
    } else {
        throw Diagnostic("Use --check or --inspect FILE [ARTBOARD]. Omit all arguments to open Pip.")
    }
} catch {
    let detail = error is DecodingError ? "Expected valid Hive JSON or HivePack data." : error.localizedDescription
    FileHandle.standardError.write(Data("Hive Starter — \(detail)\n".utf8))
    exit(EXIT_FAILURE)
}
