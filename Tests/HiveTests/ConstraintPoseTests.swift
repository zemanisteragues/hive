import CoreGraphics
import Foundation
import Testing

@testable import Hive

struct ConstraintPoseTests {
    struct Chain: Sendable {
        let upper: Double
        let lower: Double
        let scale: Double
        let forearmScale: Double
        let flipped: Bool
    }

    // A reflected forearm changes its local axis, not the distance between its joints.
    static let chains = [(75.0, 30.0), (50.0, 50.0), (30.0, 75.0)].flatMap { first, second in
        [0.5, 1.0, 2.0].flatMap { scale in
            [1.0, -1.0].flatMap { sign in
                [false, true].map {
                    Chain(upper: first, lower: second, scale: scale, forearmScale: sign, flipped: $0)
                }
            }
        }
    }

    @Test(
        "The joint stays connected and the tip reaches the nearest point in the reachable annulus",
        arguments: chains,
        [
            CGPoint(x: 3, y: 4), CGPoint(x: -32, y: 24), CGPoint(x: 0, y: -75),
            CGPoint(x: 100, y: 0), CGPoint(x: -195, y: -260),
        ])
    func solveArm(chain: Chain, delta: CGPoint) throws {
        let base = CGPoint(x: 18, y: -23)
        let upper = Layer(
            id: "shoulder", name: "Shoulder", type: .bone,
            x: base.x + chain.upper / 2, y: base.y, width: chain.upper,
            rotation: -35, scaleX: chain.scale, scaleY: chain.scale, pivotX: -chain.upper / 2)
        let lower = Layer(
            id: "elbow", name: "Elbow", type: .bone, parentId: upper.id,
            x: 25, y: -5, width: chain.lower, rotation: 11, scaleX: chain.forearmScale,
            constraint: LayerConstraint(targetId: "goal", kind: .ik, flip: chain.flipped))
        let target = Layer(
            id: "goal", name: "Wrist", type: .ellipse,
            x: base.x + delta.x, y: base.y + delta.y)
        // The renderer's document order is deliberately different from dependency order.
        var pose = [lower, target, upper]
        try #require(ConstraintSolver.valid(pose))
        ConstraintSolver.solve(&pose)
        let scene = Scene(pose, solve: false)
        let shoulder = CGPoint(x: -chain.upper / 2, y: 0).applying(scene.world(upper.id))
        let elbow = CGPoint(x: chain.upper / 2, y: 0).applying(scene.world(upper.id))
        let joint = CGPoint(x: -chain.lower / 2, y: 0).applying(scene.world(lower.id))
        let tip = CGPoint(x: chain.lower / 2, y: 0).applying(scene.world(lower.id))

        // Geometry alone determines the closest point. No angle solving is needed here.
        let radius = hypot(delta.x, delta.y)
        let inner = abs(chain.upper - chain.lower) * chain.scale
        let outer = (chain.upper + chain.lower) * chain.scale
        let factor = min(outer, max(inner, radius)) / radius
        #expect(hypot(shoulder.x - base.x, shoulder.y - base.y) < 1e-7)
        #expect(hypot(joint.x - elbow.x, joint.y - elbow.y) < 1e-7)
        #expect(abs(hypot(tip.x - joint.x, tip.y - joint.y) - chain.lower * chain.scale) < 1e-7)
        #expect(abs(tip.x - base.x - delta.x * factor) < 1e-7)
        #expect(abs(tip.y - base.y - delta.y * factor) < 1e-7)
        if inner < radius && radius < outer {
            let cross = (elbow.x - base.x) * delta.y - (elbow.y - base.y) * delta.x
            #expect(chain.flipped ? cross < 0 : cross > 0)
        }
        #expect(pose[1] == target)
    }

    @Test(
        "Follow interpolates the two world pivots across independent parent transforms",
        arguments: [-170.0, -90, 0, 32.5, 90, 225], [0.0, 0.125, 0.5, 0.875, 1])
    func follow(rotation: Double, strength: Double) {
        let parent = Layer(
            id: "parent", name: "Parent", type: .group, x: 23, y: -37,
            rotation: rotation, scaleX: -1.5, scaleY: 2, skewX: 18, pivotX: 4)
        let driver = Layer(id: "driver", name: "Driver", type: .group, x: -8, rotation: 60, scaleY: 0.7)
        let target = Layer(
            id: "target", name: "Target", type: .star, parentId: driver.id,
            x: -57, y: 20, rotation: 20, pivotX: -5, pivotY: 6)
        let layer = Layer(
            id: "dot", name: "Dot", type: .ellipse, parentId: parent.id, x: 11, y: -22,
            rotation: 45, pivotX: 3, pivotY: -9,
            constraint: LayerConstraint(targetId: target.id, kind: .follow, strength: strength))
        let start = CGPoint(x: 14, y: -31).applying(parent.transform)
        let goal = CGPoint(x: -62, y: 26).applying(driver.transform)
        var pose = [target, layer, parent, driver]
        ConstraintSolver.solve(&pose)
        let actual = CGPoint(x: 3, y: -9).applying(Scene(pose, solve: false).world(layer.id))
        #expect(abs(actual.x - ((1 - strength) * start.x + strength * goal.x)) < 1e-8)
        #expect(abs(actual.y - ((1 - strength) * start.y + strength * goal.y)) < 1e-8)
        #expect(pose[1].rotation == layer.rotation)
        #expect([pose[0], pose[2], pose[3]] == [target, parent, driver])
    }

    static let turns = [
        (350.0, 10.0, 20.0), (10, 350, -20), (721, 89, 88), (-721, -89, -88),
        (179, -179, 2), (-179, 179, -2), (90, 269.5, 179.5), (0, 180.5, -179.5),
    ]

    @Test(
        "A reflected aim and an ordinary rotation follow the same shortest arc",
        arguments: turns, [0.0, 0.1, 0.5, 0.9, 1])
    func turn(angles: (Double, Double, Double), strength: Double) {
        let (start, goal, delta) = angles
        let radians = goal * .pi / 180
        let target = Layer(
            id: "target", name: "Target", type: .ellipse,
            x: -50 * cos(radians), y: -50 * sin(radians), rotation: goal)
        let aim = Layer(
            id: "aim", name: "Aim", type: .rect, rotation: start, scaleX: -1,
            constraint: LayerConstraint(targetId: target.id, kind: .aim, strength: strength))
        let copy = Layer(
            id: "copy", name: "Copy", type: .rect, rotation: start,
            constraint: LayerConstraint(targetId: target.id, kind: .copyRotation, strength: strength))
        var pose = [aim, copy, target]
        ConstraintSolver.solve(&pose)
        for layer in pose.prefix(2) {
            #expect(abs(layer.rotation - (start + strength * delta)) < 1e-8)
        }
    }
}
