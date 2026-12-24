import CoreGraphics
import Testing

@testable import Hive

struct ConstraintTests {
    @Test func followAcrossParentsAndChainedDependencies() {
        var layers = [
            Layer(id: "leaf", name: "Leaf", type: .rect),
            Layer(id: "source", name: "Source", type: .rect, parentId: "parent"),
            Layer(id: "target", name: "Target", type: .ellipse, x: 100, y: 100),
            Layer(id: "parent", name: "Group", type: .group, x: 100, rotation: 90),
        ]
        layers[1].constraint = LayerConstraint(targetId: "target", kind: .follow)
        layers[0].constraint = LayerConstraint(targetId: "source", kind: .follow, strength: 0.5)
        ConstraintSolver.solve(&layers)
        #expect(abs(layers[1].x - 100) < 1e-7)
        #expect(abs(layers[1].y) < 1e-7)
        #expect(abs(layers[0].x - 50) < 1e-7)
        #expect(abs(layers[0].y - 50) < 1e-7)
    }

    @Test func aimAndCopyRotationTakeShortArc() {
        var layers = [
            Layer(id: "a", name: "Arrow", type: .rect, rotation: 350),
            Layer(id: "b", name: "Target", type: .ellipse, y: 100, rotation: 10),
            Layer(id: "c", name: "Rotation", type: .rect, rotation: 350),
        ]
        layers[0].constraint = LayerConstraint(targetId: "b", kind: .aim)
        layers[2].constraint = LayerConstraint(targetId: "b", kind: .copyRotation, strength: 0.5)
        ConstraintSolver.solve(&layers)
        #expect(abs(layers[0].rotation - 450) < 1e-7)
        #expect(abs(layers[2].rotation - 360) < 1e-7)
    }

    @Test func ikReachesAndReversesBend() throws {
        for flip in [false, true] {
            var layers = [
                Layer(id: "a", name: "Upper", type: .bone, x: 50, width: 100, pivotX: -50),
                Layer(id: "b", name: "Lower", type: .bone, parentId: "a", x: 100, width: 100, pivotX: -50),
                Layer(id: "goal", name: "Goal", type: .ellipse, x: 100, y: 100),
            ]
            layers[1].constraint = LayerConstraint(targetId: "goal", kind: .ik, flip: flip)
            try Project(boards: [Artboard(layers: layers)]).validate()
            ConstraintSolver.solve(&layers)
            let transform = layers[1].transform.concatenating(layers[0].transform)
            let tip = CGPoint(x: 50, y: 0).applying(transform)
            #expect(abs(tip.x - 100) < 1e-6 && abs(tip.y - 100) < 1e-6)
            #expect((layers[1].rotation < 0) == flip)
            layers[2].x = 500
            layers[2].y = 0
            ConstraintSolver.solve(&layers)
            let extended = CGPoint(x: 50, y: 0).applying(layers[1].transform.concatenating(layers[0].transform))
            #expect(abs(extended.x - 200) < 1e-6 && abs(extended.y) < 1e-6)
        }
    }

    @Test func rejectsCyclesMissingTargetsAndInvalidChains() {
        var layers = [
            Layer(id: "a", name: "A", type: .bone),
            Layer(id: "b", name: "B", type: .bone, parentId: "a"),
            Layer(id: "c", name: "C", type: .ellipse),
        ]
        layers[0].constraint = LayerConstraint(targetId: "b", kind: .aim)
        #expect(!ConstraintSolver.valid(layers))
        #expect(throws: (any Error).self) { try Project(boards: [Artboard(layers: layers)]).validate() }
        layers[0].constraint = LayerConstraint(targetId: "c", kind: .follow)
        layers[2].constraint = LayerConstraint(targetId: "b", kind: .copyRotation)
        #expect(!ConstraintSolver.valid(layers))
        #expect(ConstraintSolver.targets(layers[0], .follow, layers).isEmpty)
        layers[0].constraint = nil
        layers[1].constraint = LayerConstraint(targetId: "c", kind: .ik)
        #expect(!ConstraintSolver.valid(layers))
        layers[1].constraint = nil
        layers[2].constraint = LayerConstraint(targetId: "missing", kind: .aim)
        #expect(!ConstraintSolver.valid(layers))
        layers[2].constraint = LayerConstraint(targetId: "a", kind: .ik)
        #expect(!ConstraintSolver.valid(layers))
    }
}
