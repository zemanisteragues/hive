#if os(macOS)
import Foundation
import Testing
import WebKit

@testable import Hive

struct GameTests {
    @MainActor @Test func editAndPreview() {
        let editor = Editor(project: GraveyardDash.project())
        editor.recoveryEnabled = false
        editor.mutateBoard { $0.game?.levels[0].speed = 420 }
        #expect(editor.board.game?.levels[0].speed == 420)
        editor.undo()
        #expect(editor.board.game == RunnerGame())
        editor.previewScene()
        #expect(editor.showGame && !editor.preview && !editor.playing)
        editor.stop()
        #expect(!editor.showGame)
    }

    @Test func roundTripAndEdit() throws {
        let project = GraveyardDash.project()
        let pack = try ProjectArchive.encode(project)
        #expect(try ProjectArchive.encode(GraveyardDash.project()) == pack)
        var copy = try ProjectArchive.decode(pack)
        #expect(copy.boards[0].game == RunnerGame())
        #expect(copy.boards[0].clips.map(\.id) == ["run", "jump", "slide", "fall"])
        copy.boards[0].game?.lives = 1
        copy.boards[0].game?.levels[0].beats = [.rest, .slide]
        let board = try ProjectArchive.decode(ProjectArchive.encode(copy)).boards[0]
        #expect(board.game?.levels[0].beats == [.rest, .slide])
        #expect(board.game?.lives == 1)
        #expect(try RivCodec.encode(project).warnings.contains(where: { $0.contains("gameplay") }))
    }

    @Test func invalidCourse() throws {
        var project = GraveyardDash.project()
        func reject(_ change: (inout RunnerGame) -> Void) {
            var rules = RunnerGame()
            change(&rules)
            project.boards[0].game = rules
            #expect(throws: (any Error).self) { try project.validate() }
        }
        reject { $0.levels = [] }
        reject { $0.levels[0].beats = [] }
        reject { $0.levels[0].speed = 441 }
        reject { $0.levels[0].name = "  " }
        reject { $0.lives = 0 }
        reject { $0.levels[1].beats = Array(repeating: .star, count: 41) }
    }

    @Test func protectPlayer() throws {
        var board = GraveyardDash.project().boards[0]
        func page(_ board: Artboard) throws -> String {
            String(decoding: try WebExport.data(board, clip: board.clips[0]), as: UTF8.self)
        }
        board.name = "</script><script>bad()</script>"
        board.game?.levels[0].name = board.name
        let html = try page(board)
        #expect(html.components(separatedBy: "</script>").count == 2)
        #expect(html.contains("\\u003c/script>"))
        var wrongSize = board
        wrongSize.width = 100
        #expect(throws: GameExport.Failure.self) { try page(wrongSize) }
        var missingClip = board
        missingClip.clips.removeLast()
        #expect(throws: GameExport.Failure.self) { try page(missingClip) }
        let bat = Scene(board.layers, solve: false).subtree(["bat"])
        board.layers.removeAll { bat.contains($0.id) }
        #expect(throws: GameExport.Failure.self) { try page(board) }
    }

    @Test func exportedPosesPreserveEverySample() throws {
        struct Motion: Decodable {
            let count: Int
            let ids: [ID]
            let channels: [[Double]]
            let indices: [[Int]]
        }
        struct Payload: Decodable {
            let motions: [ID: Motion]
            let svg: String
            let ids: [ID]
        }
        let board = GraveyardDash.project().boards[0]
        let module = try WebExport.data(board, clip: board.clips[0], format: .module)
        let source = String(decoding: module, as: UTF8.self)
        let start = try #require(source.range(of: "\nconst gameData = ")?.upperBound)
        let line = try #require(source[start...].split(separator: "\n").first)
        let payload = try JSONDecoder().decode(Payload.self, from: Data(line.dropLast().utf8))
        #expect(payload.ids.count < board.layers.count)
        #expect(payload.svg.components(separatedBy: " data-i=").count == payload.ids.count + 1)
        let sampler = PoseSampler()
        let slots = Dictionary(uniqueKeysWithValues: board.layers.enumerated().map { ($1.id, $0) })
        for clip in board.clips {
            let motion = try #require(payload.motions[clip.id])
            let frames = clip.tracks.allSatisfy { $0.keys.count <= 1 } ? 1 : min(120, clip.duration)
            try #require(motion.count == frames)
            try #require(motion.indices.count == motion.ids.count)
            #expect(Set(motion.ids).isSubset(of: payload.ids))
            #expect(motion.channels.count == Set(motion.channels).count)
            for frame in 0..<frames {
                let layers = sampler.pose(board, clip: clip, frame: Double(frame * clip.duration) / Double(frames))
                for (id, refs) in zip(motion.ids, motion.indices) {
                    let layer = layers[try #require(slots[id])]
                    let m = layer.transform
                    let expected = [m.a, m.b, m.c, m.d, m.tx, m.ty, layer.opacity].map {
                        (Double($0) * 10_000).rounded() / 10_000
                    }
                    let actual = try refs.map { index -> Double in
                        try #require(motion.channels.indices.contains(index))
                        let column = motion.channels[index]
                        try #require(column.count == 1 || column.count == frames)
                        return column[column.count == 1 ? 0 : frame]
                    }
                    #expect(actual == expected)
                }
            }
        }
    }

    @MainActor @Test(.enabled(if: ProcessInfo.processInfo.environment["HIVE_DASH_DIR"] != nil))
    func webKitPreview() async throws {
        var board = GraveyardDash.project().boards[0]
        board.game?.levels = [.init(name: "Test <b>me</b>", speed: 440, beats: [.jump, .slide])]
        let data = try WebExport.data(board, clip: board.clips[0])
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        let view = WKWebView(frame: CGRect(x: 0, y: 0, width: 960, height: 540), configuration: config)
        view.loadHTMLString(String(decoding: data, as: UTF8.self), baseURL: nil)
        for _ in 0..<100 {
            try await Task.sleep(for: .milliseconds(50))
            if !view.isLoading { break }
        }
        let result = try await view.evaluateJavaScript(
            """
            (() => {
                hive.action("play")
                const root = document.querySelector("main > div").shadowRoot
                if (root.querySelector(".course b b")) return "HTML injection"
                // At 440 px/s one simulation step is shorter than the first
                // authored run frame. No actor transform should be rewritten.
                const observer = new MutationObserver(()=>{})
                for (const id of gameData.motions.run.ids) {
                    const part = root.querySelector('[data-i="'+gameData.ids.indexOf(id)+'"]')
                    observer.observe(part, {attributes:true, attributeFilter:["transform","opacity"]})
                }
                hive.advance(1/120)
                if (observer.takeRecords().length) return "Redundant pose update"
                observer.disconnect()
                for (let i=0; i<300 && hive.state.phase === "running"; i++) {
                    const s = hive.state
                    if (s.ahead/s.speed <= .38 && s.ahead/s.speed > .36) hive.action(s.next)
                    hive.advance(1/60)
                }
                const {phase,stars,lives} = hive.state
                hive.destroy()
                return [phase,stars,lives].join("-")
            })()
            """)
        #expect(result as? String == "won-2-3")
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["HIVE_DASH_DIR"] != nil)) func exportGame() throws {
        let root = try #require(ProcessInfo.processInfo.environment["HIVE_DASH_DIR"])
        let directory = URL(fileURLWithPath: root)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let pack = try ProjectArchive.encode(GraveyardDash.project())
        try pack.write(to: directory.appending(path: "Dash.hivepack"), options: .atomic)
        let board = try ProjectArchive.decode(pack).boards[0]
        for (ext, format) in [("html", WebExport.Format.page), ("js", .module)] {
            let data = try WebExport.data(board, clip: board.clips[0], format: format)
            try data.write(to: directory.appending(path: "Dash.\(ext)"), options: .atomic)
        }
    }
}
#endif
