import Foundation
import Testing

@testable import Hive

struct StudioProjectTests {
    // Scripts/check-studio-model.mjs verifies that this fixture is the exact
    // project authored by the web and Windows model, with stable identifiers.
    @Test func browserDocumentOpensAndPlaysInHive() throws {
        let url = try #require(Bundle.module.resourceURL).appending(path: "Fixtures/Studio.hive")
        let project = try ProjectArchive.decode(Data(contentsOf: url))
        #expect(project.name == "Orbit 🪐")
        let board = try #require(project.boards.first)
        let layer = try #require(board.layers.first)
        let clip = try #require(board.clips.first)
        #expect(layer.gradient?.stops.map(\.color) == ["#423A9F", "#F4E5FF"])
        #expect(clip.duration == 90)
        #expect(clip.fps == 30)
        let eased = AnimationEngine.sample(layer, clip: clip, frame: 15)
        let flatTangent = AnimationEngine.sample(layer, clip: clip, frame: 11.25)
        #expect(abs(eased.x - 220.3605081377286) < 1e-9)
        #expect(abs(flatTangent.rotation - 78.75) < 1e-9)
        #expect(AnimationEngine.sample(layer, clip: clip, frame: 89.99).x == 250)
        #expect(AnimationEngine.sample(layer, clip: clip, frame: 90).x == 400)
        #expect(try ProjectArchive.decode(ProjectArchive.encode(project)) == project)
    }
}
