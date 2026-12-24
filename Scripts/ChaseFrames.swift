// Invoked by check-chase-fidelity.sh from the package root.
import Foundation

@testable import Hive

let root = URL(fileURLWithPath: "Examples/Chase/Chase.hivepack")
let directory = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
let project = try ProjectArchive.decode(Data(contentsOf: root))
let board = project.boards[0]
let clip = board.clips[0]
precondition(board.width == 960 && board.height == 540 && clip.duration == 192 && clip.fps == 30)
let sampler = PoseSampler()
for frame in 0..<clip.duration {
    try autoreleasepool {
        let layers = sampler.pose(board, clip: clip, frame: Double(frame))
        try RasterExport.png(board, layers: layers, to: directory.appending(path: "\(frame).png"))
    }
}
