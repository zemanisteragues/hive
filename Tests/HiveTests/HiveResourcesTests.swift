import Foundation
import Testing

@testable import Hive

@MainActor
struct HiveResourcesTests {
    private let pip = "Fixtures/Projects/Pip"

    @Test func packageResourceCanPlayAndInspectPip() throws {
        let character = try HivePlayer(resource: pip, bundle: .module)
        #expect(character.artboardNames == ["Pip"])
        #expect(character.artboardName == "Pip")
        #expect(character.animationNames == ["Hello", "Hop", "Listen"])
        #expect(character.inputDescriptors.map(\.name) == character.inputs)
        #expect(character.inputDescriptors.map(\.type) == [.trigger, .boolean])
        #expect(character.inputDescriptors.map(\.initialValue) == [0, 0])
        #expect(character.stateName == "Hello")
        #expect(character.fire("Jump"))
        character.advance(seconds: 0.03)
        #expect(character.stateName == "Hop")

        let standalone = try HivePlayer(
            resource: pip + ".hivepack", bundle: .module, artboard: "Pip", animation: "Listen")
        #expect(standalone.stateName == "Listen")
        #expect(standalone.animationNames == character.animationNames)
    }

    @Test func bareNameFallsBackToEditableFile() throws {
        let player = try HivePlayer(resource: "Fixtures/Projects/Legacy", bundle: .module)
        #expect(player.artboardName == "First")
        #expect(player.animationNames == ["Idle"])
        #expect(player.inputDescriptors.isEmpty)
    }

    @Test func selectionsPreserveTypedFailuresAndOfferDiscoveryHints() throws {
        #expect(throws: HivePlayer.Failure.unknownArtboard) {
            try HivePlayer(resource: pip, bundle: .module, artboard: "pip")
        }
        #expect(throws: HivePlayer.Failure.unknownAnimation) {
            try HivePlayer(resource: pip, bundle: .module, animation: "Jump")
        }
        #expect(HivePlayer.Failure.unknownArtboard.localizedDescription.contains("artboardNames"))
        #expect(HivePlayer.Failure.unknownAnimation.localizedDescription.contains("animationNames"))
    }

    @Test func missingResourceReportsFileAndBundle() throws {
        let error = try #require(throws: HivePlayer.ResourceError.self) {
            try HivePlayer(resource: "Pipp", bundle: .module)
        }
        #expect(error.localizedDescription.contains("Pipp"))
        #expect(error.localizedDescription.contains(Bundle.module.bundleURL.lastPathComponent))
        #expect(error.localizedDescription.contains("target membership"))
    }

    @Test(arguments: ["", "/", "/Pip", "./Pip", "../Pip", "Roles/../Pip", "Roles//Pip", "Pip/", "Pip\0"])
    func expectsRelativeResourcePath(_ name: String) throws {
        let error = try #require(throws: HivePlayer.ResourceError.self) {
            try HivePlayer(resource: name, bundle: .module)
        }
        guard case .invalidName(let invalid) = error else {
            Issue.record("Expected a bundle-relative resource name error")
            return
        }
        #expect(invalid == name)
    }

    @Test func packTakesPriorityButExplicitExtensionAlwaysWins() throws {
        let files = FileManager.default
        let root = files.temporaryDirectory.appending(path: "\(UUID()).bundle")
        let resources = root.appending(path: "Contents/Resources")
        try files.createDirectory(at: resources, withIntermediateDirectories: true)
        defer { try? files.removeItem(at: root) }

        let editable = Project(boards: [Artboard(name: "Editable")])
        let input = MachineInput(name: "Speed", type: .number, initial: 1.25)
        let trigger = MachineInput(name: "Restart", type: .trigger, initial: 1)
        let animation = Artboard(name: "Detail", machine: MachineData(inputs: [input, trigger]))
        let packed = Project(boards: [Artboard(name: "Default"), animation])
        let json = try JSONEncoder().encode(editable)
        try json.write(to: resources.appending(path: "Demo.v2.hive"))
        try ProjectArchive.encode(packed).write(to: resources.appending(path: "Demo.v2.hivepack"))
        try json.write(to: resources.appending(path: "Broken.hive"))
        try Data("HIVEPK".utf8).write(to: resources.appending(path: "Broken.hivepack"))
        try Data("invalid".utf8).write(to: resources.appending(path: "Bad.hive"))
        let bundle = try #require(Bundle(url: root))

        let detail = try HivePlayer(resource: "Demo.v2", bundle: bundle, artboard: "Detail")
        #expect(detail.artboardNames == ["Default", "Detail"])
        #expect(detail.artboardName == "Detail")
        #expect(detail.inputDescriptors.first?.type == .number)
        #expect(detail.inputDescriptors.map(\.initialValue) == [1.25, 0])
        #expect(detail.set("Speed", to: 3))
        #expect(detail.inputDescriptors.first?.initialValue == 1.25)
        let original = try HivePlayer(resource: "Demo.v2.hive", bundle: bundle)
        #expect(original.artboardName == "Editable")

        // Silently falling back to stale editable artwork would mask a corrupt shipped pack.
        #expect(throws: ProjectArchive.Failure.corrupt) {
            try HivePlayer(resource: "Broken", bundle: bundle)
        }
        #expect(throws: HivePlayer.ResourceError.self) {
            try HivePlayer(resource: "Bad.hive", bundle: bundle)
        }
    }
}
