import Foundation

/// A runner course stores data only. No project-supplied code is executed.
struct RunnerGame: Codable, Hashable, Sendable {
    enum Beat: String, Codable, CaseIterable, Sendable {
        case star, jump, slide, rest
    }

    struct Level: Codable, Hashable, Sendable {
        var name: String
        var speed: Int
        var beats: [Beat]
    }

    var lives = 3
    var levels = [
        Level(
            name: "Moonrise", speed: 270,
            beats: [
                .star, .jump, .star, .jump, .slide, .star, .slide, .jump, .star, .jump,
            ]),
        Level(
            name: "Crooked Grove", speed: 332,
            beats: [
                .star, .slide, .jump, .jump, .star, .slide, .slide, .jump, .star, .jump, .slide, .jump,
            ]),
        Level(
            name: "The Last Gate", speed: 400,
            beats: [
                .jump, .slide, .star, .jump, .slide, .slide, .jump, .jump, .slide, .star, .jump, .slide, .jump,
                .jump,
            ]),
    ]

    var isValid: Bool {
        (1...5).contains(lives) && (1...8).contains(levels.count)
            && levels.allSatisfy {
                (200...440).contains($0.speed) && (1...40).contains($0.beats.count)
                    && !$0.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && $0.name.count <= 32
            }
    }
}
