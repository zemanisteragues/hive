#if os(macOS)
import Foundation

/// Uses Hive's evaluated transforms for the current artwork and the action
/// clips. The same offline player runs in the editor preview and the exported page.
enum GameExport {
    struct Failure: LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }

    private struct Motion: Encodable {
        let ids: [ID]
        let count: Int
        let channels: [[Double]]
        let indices: [[Int]]
    }
    private struct Payload: Encodable {
        let title: String
        let rules: RunnerGame
        let ids: [ID]
        let motions: [ID: Motion]
        let svg: String
        let style: String
    }

    private static func motion(_ clip: Clip, _ board: Artboard, _ actors: Set<ID>) throws -> Motion {
        let animated = Set(clip.tracks.map(\.layerId))
        let indices = board.layers.indices.filter {
            animated.contains(board.layers[$0].id) && actors.contains(board.layers[$0].id)
        }
        let sampler = PoseSampler()
        let count = clip.tracks.allSatisfy({ $0.keys.count <= 1 }) ? 1 : min(120, clip.duration)
        guard count * indices.count <= 25_000 else {
            throw Failure(message: "This game clip has too many animated parts.")
        }
        let poses = (0..<count).map { frame -> [[Double]] in
            let pose = sampler.pose(board, clip: clip, frame: Double(frame * clip.duration) / Double(count))
            return indices.map { i -> [Double] in
                let m = pose[i].transform
                return [m.a, m.b, m.c, m.d, m.tx, m.ty, pose[i].opacity].map {
                    (Double($0) * 10000).rounded() / 10000
                }
            }
        }
        // Store one copy of each sampled matrix channel. Rigid parts share
        // rotation coefficients and most position and opacity channels are flat.
        var lookup = [[Double]: Int]()
        var channels = [[Double]]()
        let refs = indices.indices.map { part in
            (0..<7).map { column -> Int in
                var values = poses.map { $0[part][column] }
                if values.dropFirst().allSatisfy({ $0 == values[0] }) { values = [values[0]] }
                if let id = lookup[values] { return id }
                let id = channels.count
                channels.append(values)
                lookup[values] = id
                return id
            }
        }
        return Motion(ids: indices.map { board.layers[$0].id }, count: count, channels: channels, indices: refs)
    }

    static func data(_ board: Artboard, format: WebExport.Format, bundle: Bundle) throws -> Data {
        guard let game = board.game, game.isValid, board.width == 960, board.height == 540 else {
            throw Failure(message: "Runner courses need a 960 × 540 artboard and valid level settings.")
        }
        let roots = Set(board.layers.filter { $0.parentId == nil }.map(\.id))
        for id in ["runner", "zombie", "pumpkin", "bat", "token"] where !roots.contains(id) {
            throw Failure(
                message:
                    "The runner template needs its original “\(id)” group at the top level. Undo the layer edit to play."
            )
        }
        let scene = Scene(board.layers, solve: false)
        let runner = scene.subtree(["runner"])
        let zombie = scene.subtree(["zombie"])
        let actors = runner.union(zombie)
        var motions: [ID: Motion] = [:]
        for id in ["run", "jump", "slide", "fall"] {
            guard let clip = board.clips.first(where: { $0.id == id }) else {
                throw Failure(message: "The game needs its “\(id)” timeline. Undo the deletion to play.")
            }
            let targets = id == "run" ? actors : (id == "fall" ? zombie : runner)
            motions[id] = try motion(clip, board, targets)
        }
        func read(_ ext: String) throws -> String {
            guard let url = bundle.url(forResource: "runner", withExtension: ext) else {
                throw CocoaError(.fileNoSuchFile)
            }
            return try String(contentsOf: url, encoding: .utf8)
        }
        var art = board
        art.machine = MachineData()
        // Only the game controller and animated layers need DOM references.
        let referenced: Set<ID> = [
            "runner", "zombie", "r-floor", "z-floor", "bat", "pumpkin", "token", "wing-r", "wing-l",
            "bg-ridge", "bg-downs", "bg-grove", "bg-chapel", "bg-ground",
        ]
        let targets = referenced.union(motions.values.flatMap(\.ids))
        let ids = board.layers.map(\.id).filter { targets.contains($0) }
        let bindings = Dictionary(uniqueKeysWithValues: ids.enumerated().map { ($1, $0) })
        let svg = SVGExporter.animatedData(
            art, clip: Clip(name: "Artwork"), interactive: true, compactIndices: bindings)
        let payload = try Payload(
            title: board.name, rules: game, ids: ids, motions: motions,
            svg: String(decoding: svg, as: UTF8.self), style: read("css"))
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        let json = try String(decoding: encoder.encode(payload), as: UTF8.self)
            .replacingOccurrences(of: "<", with: "\\u003c")
        let source = try read("js") + "\nconst gameData = \(json);\n"
        if format == .module {
            return Data(
                (source + """
                    export default function mount(host, options) {
                        return mountRunner(host, gameData, options);
                    }
                    """).utf8)
        }
        return Data(
            """
            <!doctype html><html lang="en"><head><meta charset="utf-8">
            <meta name="viewport" content="width=device-width, initial-scale=1, viewport-fit=cover">
            <meta http-equiv="Content-Security-Policy" content="default-src 'none'; script-src 'unsafe-inline'; style-src 'unsafe-inline'; img-src data:">
            <title>Hive runner</title>
            <style>*{box-sizing:border-box}body{display:grid;place-items:center;height:100vh;height:100dvh;margin:0;background:#171229}
            main{width:min(100vw,177.77778vh);width:min(100vw,177.77778dvh);aspect-ratio:16/9}</style>
            </head><body><main></main><script>
            \(source)
            document.title = gameData.title;
            window.hive = mountRunner(document.querySelector("main"), gameData, {keyboard:true});
            </script></body></html>
            """.utf8)
    }
}
#endif
