import Foundation
import Testing

@testable import Hive

private func board(_ layers: [Layer], tracks: [Track] = [], duration: Int = 60) -> Project {
    let clip = Clip(id: "clip", name: "Loop", fps: 30, duration: duration, tracks: tracks)
    return Project(
        name: "Lint",
        boards: [Artboard(id: "board", name: "Stage", width: 200, height: 100, layers: layers, clips: [clip])])
}

private func box(_ id: String, _ name: String, x: Double = 100, y: Double = 50) -> Layer {
    Layer(id: id, name: name, type: .rect, x: x, y: y, width: 20, height: 20, fill: "#336699")
}

private func track(_ layer: String, _ prop: AnimProp, _ keys: [(Int, Double)]) -> Track {
    Track(
        id: layer + "." + prop.rawValue, layerId: layer, prop: prop,
        keys: keys.map { Keyframe(id: "\(layer).\(prop.rawValue).\($0.0)", frame: $0.0, value: $0.1) })
}

private func lines(_ project: Project) -> [String] { ProjectLint.findings(in: project).map(\.line) }

@Test func lintPassesACleanProject() {
    let project = board([box("a", "Box")], tracks: [track("a", .x, [(0, 20), (60, 180)])])
    #expect(ProjectLint.findings(in: project).isEmpty)
}

@Test func lintNamesTheLayerAndFieldOfEachError() {
    var wide = box("a", "Sky")
    wide.opacity = 1.4
    var paint = box("b", "Sun")
    paint.fill = "#GGG"
    var orphan = box("c", "Cloud")
    orphan.parentId = "nobody"
    let found = lines(board([wide, paint, orphan]))
    #expect(
        found == [
            "error    Stage › “Sky”: opacity 1.4 must be from 0 to 1.",
            "error    Stage › “Sun”: fill “#GGG” is not a colour. Use #RRGGBB, #RRGGBBAA or none.",
            "error    Stage › “Cloud”: the parent “nobody” does not exist.",
        ])
}

@Test func lintLocatesKeysAndTracks() {
    let late = track("a", .rotation, [(0, 0), (90, 45)])
    let twice = Track(
        id: "twice", layerId: "a", prop: .x,
        keys: [Keyframe(id: "k1", frame: 10, value: 1), Keyframe(id: "k2", frame: 10, value: 2)])
    let lost = track("ghost", .y, [(0, 0), (30, 9)])
    let found = lines(board([box("a", "Box")], tracks: [late, twice, lost]))
    #expect(
        found == [
            "error    Stage › Loop › “Box” rotation: the key at frame 90 is outside the timeline (0–60).",
            "error    Stage › Loop › “Box” x: two keys sit on frame 10.",
            "error    Stage › Loop › track “ghost.y”: the track animates a missing layer “ghost”.",
        ])
}

@Test func lintAddsTheIdentifierWhenNamesRepeat() {
    var second = box("right", "Eye")
    second.opacity = -1
    let found = lines(board([box("left", "Eye"), second]))
    #expect(found == ["error    Stage › “Eye” (right): opacity -1 must be from 0 to 1."])
}

@Test func lintWarnsAboutMotionAndArtworkThatCannotBeSeen() {
    var dark = box("dark", "Shade")
    dark.opacity = 0
    var blank = box("blank", "Ghost")
    blank.fill = "none"
    let group = Layer(id: "group", name: "Empty", type: .group, fill: "none")
    let project = board(
        [box("still", "Still"), dark, blank, box("far", "Comet", x: 900), group],
        tracks: [track("still", .x, [(0, 100), (30, 100), (60, 100)]), track("far", .y, [(0, 0), (60, 80)])])
    #expect(
        lines(project) == [
            "warning  Stage › Loop › “Still” x: all 3 keys hold 100, so the track never changes.",
            "warning  Stage › “Shade”: opacity stays at 0 in every timeline, so the layer is never visible.",
            "warning  Stage › “Ghost”: the layer has no visible fill or stroke, so it draws nothing.",
            "warning  Stage › “Empty”: the group has no layers.",
            "warning  Stage › “Comet”: the layer never overlaps the artboard (200 × 100) in any timeline.",
        ])
}

@Test func lintFollowsKeysParentsAndHiddenLayers() {
    // A layer that starts off the artboard and slides in is fine.
    let entering = board([box("a", "Slide", x: -400)], tracks: [track("a", .x, [(0, -400), (60, 100)])])
    #expect(ProjectLint.findings(in: entering).isEmpty)

    // A child is placed by its parent, and a keyed opacity counts as visible.
    let parent = Layer(id: "g", name: "Carrier", type: .group, x: 600, fill: "none")
    var child = box("c", "Rider", x: -500)
    child.parentId = "g"
    child.opacity = 0
    let carried = board([parent, child], tracks: [track("c", .opacity, [(0, 0), (60, 1)])])
    #expect(ProjectLint.findings(in: carried).isEmpty)

    // Hidden layers are deliberate.
    var hidden = box("h", "Guide", x: 5000)
    hidden.hidden = true
    #expect(ProjectLint.findings(in: board([box("a", "Box"), hidden])).isEmpty)
}

@Test func lintNotesWhatStudioCannotOpen() {
    var sun = Layer(id: "sun", name: "Sun", type: .ellipse, x: 100, y: 50, width: 40, height: 40, fill: "#FFCC00")
    sun.gradient = PaintGradient(
        type: .radial, stops: [.init(offset: 0, color: "#FFFFFF"), .init(offset: 1, color: "#FFCC00")])
    #expect(
        lines(board([sun])) == [
            "note     Stage: Hive Studio will not open this project: “Sun” uses a radial gradient."
        ])
}
