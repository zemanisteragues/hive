import SwiftUI

/// A player for a single artboard. Keep one instance per independently controlled view.
@Observable @MainActor
public final class HivePlayer {
    public enum Failure: Error { case unknownArtboard, unknownAnimation }
    let board: Artboard
    /// All artboards in the document, in their original order.
    public let artboardNames: [String]
    private let sampler = PoseSampler()
    private let clip: Clip?
    // Standalone timelines also consume inputs through scripts and bindings.
    private var player: MachinePlayer
    // Phase within a cycle. A ping-pong cycle includes its return trip.
    private var frames = 0.0
    /// Pauses automatic playback and explicit time steps. Seeking still updates the pose.
    public var paused = false
    /// A multiplier for elapsed time. Defaults to 1 and survives reset.
    public private(set) var playbackRate = 1.0

    /// The length in seconds of one forward pass, or nil for a state machine.
    public var duration: Double? {
        clip.map { Double($0.duration) / Double($0.fps) }
    }

    /// The displayed position in seconds, or nil for a state machine.
    /// For a ping-pong timeline this decreases on the return trip.
    public var currentTime: Double? {
        clip.map { displayedFrame($0) / Double($0.fps) }
    }

    private func displayedFrame(_ clip: Clip) -> Double {
        clip.loop == .pingpong ? min(frames, 2 * Double(clip.duration) - frames) : frames
    }

    /// The active state name, or the selected timeline name in standalone mode.
    public var stateName: String? {
        if let clip { return clip.name }
        return board.machine.states.first { $0.id == player.stateId }?.name
    }
    /// Authored artboard dimensions. Pass this to SwiftUI's `aspectRatio(_:contentMode:)`.
    public var size: CGSize { CGSize(width: board.width, height: board.height) }
    /// Input names in document order. See `inputDescriptors` for their types and defaults.
    public var inputs: [String] { board.machine.inputs.map(\.name) }

    /// Accepts an editable .hive document or a compact .hivepack export.
    /// Defaults to the first artboard and its state machine. Supply an animation
    /// name to run a single timeline independently of the graph.
    public init(data: Data, artboard: String? = nil, animation: String? = nil) throws {
        let project = try ProjectArchive.decode(data)
        artboardNames = project.boards.map(\.name)
        guard let board = project.boards.first(where: { artboard == nil || $0.name == artboard }) else {
            throw Failure.unknownArtboard
        }
        self.board = board
        player = startMachine(board.machine)
        if let animation {
            guard let clip = board.clips.first(where: { $0.name == animation }) else {
                throw Failure.unknownAnimation
            }
            self.clip = clip
        } else if board.machine.states.isEmpty {
            clip = board.clips.first
        } else {
            clip = nil
        }
    }

    /// Restores the initial state, inputs and position. Clears pause and preserves playback rate.
    public func reset() {
        player = startMachine(board.machine)
        frames = 0
        paused = false
    }

    /// Changes the speed of timelines, transitions and crossfades. Returns false
    /// without changing the rate for zero, negative or nonfinite values. Use
    /// `paused` to stop time without losing the rate.
    @discardableResult
    public func setPlaybackRate(_ rate: Double) -> Bool {
        guard rate.isFinite, rate > 0 else { return false }
        playbackRate = rate
        return true
    }

    /// Seeks a standalone timeline to an absolute time in seconds, clamped to its
    /// first and last poses. Keeps inputs, playback rate and pause state intact.
    /// A ping-pong timeline resumes from the forward pass. Returns false for a
    /// nonfinite time or an interactive graph, whose pose depends on prior inputs.
    @discardableResult
    public func seek(to seconds: Double) -> Bool {
        guard seconds.isFinite, let clip, let duration else { return false }
        frames = seconds >= duration ? Double(clip.duration) : max(0, seconds) * Double(clip.fps)
        return true
    }

    /// Supplies a finite value to a named input. Returns false for an unknown
    /// input or a nonfinite value. Boolean and trigger inputs use 0 and 1.
    @discardableResult
    public func set(_ input: String, to value: Double) -> Bool {
        guard value.isFinite, let target = board.machine.inputs.first(where: { $0.name == input })
        else { return false }
        self.player = setMachineInput(board.machine, player, target.id, value)
        return true
    }
    /// Queues a trigger for the next step. Returns false for a missing input
    /// or a different input type. Only interactive players transition states.
    @discardableResult
    public func fire(_ trigger: String) -> Bool {
        guard board.machine.inputs.contains(where: { $0.name == trigger && $0.type == .trigger }) else {
            return false
        }
        return set(trigger, to: 1)
    }
    /// Advances by a nonnegative elapsed interval scaled by `playbackRate`.
    /// Each call processes at most one state transition, including a zero-time
    /// step. Paused players ignore steps, as do nonfinite or excessively large
    /// intervals that cannot represent individual milliseconds.
    public func advance(seconds: Double) {
        let elapsed = seconds * playbackRate
        let milliseconds = elapsed * 1000
        guard !paused, seconds >= 0, milliseconds.isFinite, milliseconds.ulp <= 1 else { return }
        if let clip {
            // An explicit seek can hold the last pose even on a looping clip.
            // Only a positive step should wrap it into the next cycle.
            if elapsed > 0 {
                let next = frames + elapsed * Double(clip.fps)
                let end = Double(clip.duration)
                switch clip.loop {
                case .once:
                    frames = end - next <= 4 * end.ulp ? end : next
                    if frames == end { paused = true }
                case .loop:
                    frames = AnimationEngine.playbackFrame(next, clip: clip)
                case .pingpong:
                    frames = next.truncatingRemainder(dividingBy: end * 2)
                }
            }
            for input in board.machine.inputs where input.type == .trigger && player.inputs[input.id] != 0 {
                player.inputs[input.id] = 0
            }
        } else {
            player = stepMachine(board.machine, player, board.clips, milliseconds)
        }
    }
    var scene: Scene {
        guard let clip else { return Scene(sampler.pose(board, player: player), board: board) }
        var layers = sampler.pose(board, clip: clip, frame: displayedFrame(clip), inputs: player.inputs)
        applyBindings(board.machine, player, &layers)
        return Scene(layers, board: board)
    }
    func send(_ event: MachineEvent, ids: [ID]) {
        player = sendMachineEvent(board.machine, player, event, ids)
    }
}

/// Embeds a local .hive or .hivepack project in SwiftUI, with pointer listeners and playback.
public struct HiveView: View {
    /// Selects which clock advances the player. Use at most one automatic view per player.
    public enum Clock: Sendable {
        /// While visible and foregrounded, step the player with the display link.
        case automatic
        /// Render the current pose. The host supplies elapsed intervals or absolute seeks.
        case manual
    }

    private let player: HivePlayer
    private let clock: Clock
    @State private var renderer = Renderer()
    @State private var hovered: [ID] = []
    @State private var inside = false
    @State private var pressed: [ID]?
    @State private var visible = false
    private let preferredFramesPerSecond: Int
    @Environment(\.scenePhase) private var scenePhase

    /// Drives playback automatically with a preferred maximum of 120 Hz.
    public init(player: HivePlayer) {
        self.init(player: player, preferredFramesPerSecond: 120)
    }

    /// A display-link preference in the range 10...120. The OS selects the actual cadence.
    public init(player: HivePlayer, preferredFramesPerSecond: Int) {
        self.init(player: player, clock: .automatic, preferredFramesPerSecond: preferredFramesPerSecond)
    }

    /// Selects the clock without resetting the player. A manual clock installs
    /// no display link and ignores the frame-rate preference.
    public init(player: HivePlayer, clock: Clock, preferredFramesPerSecond: Int = 120) {
        self.player = player
        self.clock = clock
        self.preferredFramesPerSecond = preferredFramesPerSecond
    }
    public var body: some View {
        let scene = player.scene
        let board = player.board
        GeometryReader { geo in
            let scale = min(geo.size.width / board.width, geo.size.height / board.height)
            let origin = CGPoint(
                x: (geo.size.width - board.width * scale) / 2, y: (geo.size.height - board.height * scale) / 2)
            let rect = CGRect(
                origin: origin, size: CGSize(width: board.width * scale, height: board.height * scale))
            let hits: (CGPoint) -> [ID] = { p in
                guard rect.contains(p), scale > 0 else { return [] }
                let q = CGPoint(x: (p.x - origin.x) / scale, y: (p.y - origin.y) / scale)
                return scene.lineage(scene.hit(q, includeLocked: true, bones: false))
            }
            Canvas { context, _ in
                context.withCGContext { cg in
                    cg.translateBy(x: origin.x, y: origin.y)
                    cg.scaleBy(x: scale, y: scale)
                    renderer.draw(cg, board: board, scene: scene)
                }
            }.contentShape(Rectangle())
                .onContinuousHover { phase in
                    let targets: [ID]
                    let active: Bool
                    switch phase {
                    case .active(let p): targets = hits(p); active = rect.contains(p)
                    case .ended: targets = []; active = false
                    }
                    if inside != active {
                        player.send(active ? .pointerEnter : .pointerLeave, ids: []); inside = active
                    }
                    let entering = targets.filter { !hovered.contains($0) }
                    let leaving = hovered.filter { !targets.contains($0) }
                    if !entering.isEmpty { player.send(.pointerEnter, ids: entering) }
                    if !leaving.isEmpty { player.send(.pointerLeave, ids: leaving) }
                    hovered = targets
                }
                .gesture(
                    DragGesture(minimumDistance: 0).onChanged { v in
                        guard pressed == nil, rect.contains(v.startLocation) else { return }
                        let ids = hits(v.startLocation)
                        pressed = ids
                        player.send(.pointerDown, ids: ids)
                    }.onEnded { v in
                        guard let ids = pressed else { return }
                        pressed = nil
                        player.send(.pointerUp, ids: ids)
                        if rect.contains(v.location), hypot(v.translation.width, v.translation.height) < 6 {
                            let target = Set(hits(v.location))
                            player.send(.click, ids: ids.filter { target.contains($0) })
                        }
                    })
        }
        .onAppear { visible = true }
        .onDisappear { visible = false }
        .playbackClock(
            running: clock == .automatic && visible && !player.paused && scenePhase != .background,
            preferredFramesPerSecond: preferredFramesPerSecond,
            advance: player.advance(seconds:))
    }
}
