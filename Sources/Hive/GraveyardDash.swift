#if os(macOS)
import Foundation

/// The runner template uses editable artwork and three ordinary Hive timelines.
enum GraveyardDash {
    static func project() -> Project {
        let art = Chase()
        ChaseScenery.draw(&art.board)
        art.oval("Moss · shadow", 106, 441, 114, 14, "#34204464", id: "z-floor")
        art.oval("Nia · shadow", 300, 441, 104, 14, "#34204464", id: "r-floor")
        art.drawZombie()
        art.drawRunner()
        art.drawPumpkin()
        art.bat()
        art.token()
        art.animate()
        var board = art.board
        board.game = RunnerGame()
        board.name = "Graveyard Dash"
        board.id = "dash"
        for i in board.layers.indices {
            let id = board.layers[i].id
            if id == "runner" || id == "zombie" {
                board.layers[i].x = id == "runner" ? 300 : 106
                board.layers[i].y = 375
                board.layers[i].scaleX = 0.58
                board.layers[i].scaleY = 0.58
            } else if id == "pumpkin" {
                board.layers[i].x = 640
                board.layers[i].y = 413
            }
        }
        let sampler = PoseSampler()
        let source = board.clips[0]
        let scene = Scene(board.layers, solve: false)
        let actors = scene.subtree(["runner", "zombie"])
        var run = Clip(id: "run", name: "Run", fps: 30, duration: 18)
        for track in source.tracks where actors.contains(track.layerId) {
            if track.layerId == "runner" || track.layerId == "zombie" {
                guard track.prop == .y else { continue }
            }
            var compact = track
            compact.keys.removeAll { $0.frame > 18 }
            if track.prop == .y && ["runner", "zombie"].contains(track.layerId) {
                for k in compact.keys.indices {
                    compact.keys[k].value = 440 + (compact.keys[k].value - 440) * 0.58
                }
            }
            if let first = compact.keys.first, compact.keys.contains(where: { $0.value != first.value }) {
                run.tracks.append(compact)
            }
        }
        // A held pose can be adjusted directly in the editor at frame zero.
        let airborne = Scene(sampler.pose(board, clip: source, frame: 88), solve: false)
        var jump = Clip(id: "jump", name: "Jump", fps: 30, duration: 18)
        var slide = Clip(id: "slide", name: "Slide", fps: 30, duration: 18)
        let crouch: [String: Double] = [
            "r-chest": 67, "r-back": 67, "r-head": -45, "ponytail": 19,
            "r-n-arm": 30, "r-n-elbow": -15, "r-f-arm": -119, "r-f-elbow": -30,
            "r-n-leg": -87, "r-n-shin": 18, "r-n-shoe": 55,
            "r-f-leg": -116, "r-f-shin": 116, "r-f-shoe": -8,
        ]
        func key(_ id: ID, _ prop: AnimProp, _ value: Double) -> Track {
            let tid = id + "-" + prop.rawValue
            return Track(
                id: tid, layerId: id, prop: prop, keys: [Keyframe(id: tid + "-0", frame: 0, value: value)])
        }
        for t in run.tracks where (t.layerId.hasPrefix("r-") || t.layerId == "ponytail") && t.prop == .rotation {
            if let layer = airborne[t.layerId] {
                jump.tracks.append(key(t.layerId, t.prop, layer.rotation))
            }
            if let v = crouch[t.layerId] { slide.tracks.append(key(t.layerId, t.prop, v)) }
        }
        slide.tracks.append(key("runner", .y, 413))
        // Preserve Moss's impact and rebound from the chase as an editable finish.
        var fall = Clip(id: "fall", name: "Tumble", fps: 30, duration: 36)
        let zombie = scene.subtree(["zombie"])
        let first = Scene(sampler.pose(board, clip: source, frame: 108), solve: false)
        for t in source.tracks where zombie.contains(t.layerId) {
            if t.layerId == "zombie" && t.prop != .y { continue }
            guard let layer = first[t.layerId] else { continue }
            var piece = key(t.layerId, t.prop, layer[t.prop])
            for k in t.keys where (109...144).contains(k.frame) {
                var sample = k
                sample.frame -= 108
                piece.keys.append(sample)
            }
            guard piece.keys.count > 1 else { continue }
            if t.layerId == "zombie" {
                for k in piece.keys.indices {
                    piece.keys[k].value = 440 + (piece.keys[k].value - 440) * 0.58
                }
            }
            fall.tracks.append(piece)
        }
        board.clips = [run, jump, slide, fall]
        return Project(name: board.name, boards: [board])
    }
}

private extension Chase {
    func bat() {
        group("bat", "Swooping bat", 844, 303, 108, 62) {
            for right in [true, false] {
                let id = right ? "wing-r" : "wing-l"
                group(id, "Wing", right ? 12 : -12, 0, 44, 37) {
                    let i = board.layers.count - 1
                    if !right { board.layers[i].scaleX = -1 }
                    path("Membrane", "M-8 4Q6 -32 43 -23Q30 -12 39 2Q22 -3 18 15Q4 4 -5 20Z", "#8E68DB", 3.6)
                    line("Spar", "M0 0Q9 -18 32 -20M11 -10L18 10", 2.7, "#422967")
                    line("Moonlight", "M8 -15Q21 -24 33 -22", 2.4, "#D0ACFF")
                }
            }
            path("Ears", "M-16 -3L-23 -28L-5 -15H4L20 -28L15 -4Z", "#594285", 4)
            oval("Bat", 0, 1, 43, 39, "#584180", 4)
            oval("Fur", 0, 6, 32, 22, "#7A58A2")
            for x in [-9.0, 7.0] {
                oval("Eye", x, -2, 13.5, 15.5, "#FECE6F", 2.4)
                oval("Pupil", x - 2.2, -2, 6, 9, ink)
            }
            path("Fangs", "M-8 8H7L4 14L1 9L-4 15Z", paper, 1.7)
        }
    }

    func token() {
        group("token", "Starlight", 482, 349, 54, 54) {
            oval("Glow", 0, 0, 55, 55, "#FFF89B58")
            oval("Halo", 0, 0, 44, 44, "#FFF7A9")
            oval("Coin", 0, 0, 38, 38, "#FFAC1A", 3.6)
            star("shine", 0, -1, 16.4, "#FFF488", points: 5, edge: 1.9)
            star("twinkle", 15, -16, 8, "#FFFFFF")
        }
    }
}
#endif
