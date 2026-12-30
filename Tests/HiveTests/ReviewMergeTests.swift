import Foundation
import Testing

@testable import Hive

/// Editing two different properties on the same layer, timeline, machine or
/// runner is a conflict. The same edits on separate objects should commute.
struct ReviewMergeTests {
    private static let original: Project = {
        let board = Artboard(
            layers: [Layer(name: "Marker", type: .rect), Layer(name: "Dot", type: .ellipse)],
            clips: [Clip(name: "Idle"), Clip(name: "Bounce")],
            machine: MachineData(inputs: [MachineInput(name: "Level", type: .number)]),
            game: RunnerGame())
        let second = Artboard(
            name: "Second", layers: [Layer(name: "Star", type: .star)], clips: [Clip(name: "Wave")])
        return Project(boards: [board, second])
    }()

    enum Edit: CaseIterable, Sendable {
        case unchanged, projectName, boardName, width, height, background
        case inputName, inputDefault
        case lives, courseName, speed, beat, levelOrder, removeLevel, removeGame
        case markerX, markerFill, dotRadius, layerOrder
        case idleName, idleFPS, bounceDuration, timelineOrder
        case secondBoardName, secondBoardLayer, secondBoardClip, addSecondGame

        func applying(to source: Project) -> Project {
            var copy = source
            switch self {
            case .unchanged: break
            case .projectName: copy.name = "Shared game"
            case .boardName: copy.boards[0].name = "Start"
            case .width: copy.boards[0].width = 800
            case .height: copy.boards[0].height = 320
            case .background: copy.boards[0].background = "#FF00FF"
            case .inputName: copy.boards[0].machine.inputs[0].name = "Course"
            case .inputDefault: copy.boards[0].machine.inputs[0].initial = 2
            case .lives: copy.boards[0].game?.lives = 5
            case .courseName: copy.boards[0].game?.levels[1].name = "Mountain"
            case .speed: copy.boards[0].game?.levels[0].speed = 440
            case .beat: copy.boards[0].game?.levels[0].beats[0] = .rest
            case .levelOrder: copy.boards[0].game?.levels.swapAt(0, 1)
            case .removeLevel: copy.boards[0].game?.levels.removeLast()
            case .removeGame: copy.boards[0].game = nil
            case .markerX: copy.boards[0].layers[0].x = -100
            case .markerFill: copy.boards[0].layers[0].fill = "#00FF00"
            case .dotRadius: copy.boards[0].layers[1].radius = 12
            case .layerOrder: copy.boards[0].layers.swapAt(0, 1)
            case .idleName: copy.boards[0].clips[0].name = "Sleep"
            case .idleFPS: copy.boards[0].clips[0].fps = 30
            case .bounceDuration: copy.boards[0].clips[1].duration = 48
            case .timelineOrder: copy.boards[0].clips.swapAt(0, 1)
            case .secondBoardName: copy.boards[1].name = "Finish"
            case .secondBoardLayer: copy.boards[1].layers[0].rotation = 30
            case .secondBoardClip: copy.boards[1].clips[0].loop = .once
            case .addSecondGame: copy.boards[1].game = RunnerGame()
            }
            return copy
        }

        // Each set describes edits that cannot be applied together. An order
        // change overlaps both siblings, while the siblings remain independent.
        private static let conflicts: [Set<Edit>] = [
            [.inputName, .inputDefault],
            [.lives, .courseName, .speed, .beat, .levelOrder, .removeLevel, .removeGame],
            [.markerX, .markerFill, .layerOrder], [.dotRadius, .layerOrder],
            [.idleName, .idleFPS, .timelineOrder], [.bounceDuration, .timelineOrder],
        ]

        func conflicts(with other: Edit) -> Bool {
            self != other && Self.conflicts.contains { $0.contains(self) && $0.contains(other) }
        }
    }

    @Test(
        "Given two edits from the same base, publishing keeps both or identifies a conflict",
        arguments: Edit.allCases, Edit.allCases)
    func merge(local: Edit, remote: Edit) throws {
        let base = Self.original
        let a = local.applying(to: base)
        let b = remote.applying(to: base)
        if local.conflicts(with: remote) {
            #expect(throws: ReviewIssue.self) { try ReviewStore.merge(base: base, local: a, remote: b) }
        } else {
            // Identical edits must apply exactly once, even for a reorder or deletion.
            let expected = local == remote ? a : remote.applying(to: a)
            let merged = try ReviewStore.merge(base: base, local: a, remote: b)
            #expect(merged == expected)
        }
    }

    @Test("Adding different games to the same empty board requires manual resolution")
    func conflictingAdditions() throws {
        let base = Self.original
        let a = Edit.addSecondGame.applying(to: base)
        var b = a
        b.boards[1].game?.lives = 1
        #expect(throws: ReviewIssue.self) { try ReviewStore.merge(base: base, local: a, remote: b) }
    }
}
