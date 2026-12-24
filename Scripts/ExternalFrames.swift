// Render reference poses from imported artboard zero. Called by external-rive.sh.
import Foundation

@testable import Hive

private struct Timeline: Encodable {
    let name: String
    let tracks: Int
    let fps: Int
    let duration: Int
    let sampledFrames: [Int]
}

private struct Attempt: Encodable {
    let file: String
    var error: String?
    var warnings: [String] = []
    var stateCount = 0
    var clips: [Timeline] = []
}

let directory = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
private let attempts = try CommandLine.arguments.dropFirst(2).map { name -> Attempt in
    let data = try Data(contentsOf: directory.appendingPathComponent(name + ".riv"))
    var attempt = Attempt(file: name)
    let result: (project: Project, warnings: [String])
    do {
        result = try RivCodec.decode(data)
    } catch {
        attempt.error = error.localizedDescription
        return attempt
    }
    let board = result.project.boards[0]
    attempt.warnings = result.warnings
    attempt.stateCount = board.machine.states.count
    for (index, clip) in board.clips.enumerated() {
        let sampler = PoseSampler()
        let frames = (0..<16).map { $0 * (clip.duration - 1) / 15 }
        attempt.clips.append(
            Timeline(
                name: clip.name, tracks: clip.tracks.count, fps: clip.fps, duration: clip.duration,
                sampledFrames: frames))
        for frame in frames {
            try autoreleasepool {
                let layers = sampler.pose(board, clip: clip, frame: Double(frame))
                let url = directory.appendingPathComponent("\(name)-\(index)-\(frame).png")
                try RasterExport.png(board, layers: layers, to: url)
            }
        }
    }
    return attempt
}
try JSONEncoder().encode(attempts).write(to: directory.appendingPathComponent("imports.json"), options: .atomic)
