import SwiftUI

/// A player for a single artboard. Keep one instance per independently controlled view.
@Observable @MainActor
public final class HivePlayer {
    public enum Failure: Error { case unknownArtboard, unknownAnimation }
    let board: Artboard
    private let sampler = PoseSampler()
    private let clip: Clip?
    // Standalone timelines also consume inputs through scripts and bindings.
    private var player: MachinePlayer
    private var frames = 0.0
    public var paused = false
    public var stateName: String? {
        if let clip { return clip.name }
        return board.machine.states.first { $0.id == player.stateId }?.name
    }
    public var size: CGSize { CGSize(width: board.width, height: board.height) }
    public var inputs: [String] { board.machine.inputs.map(\.name) }

    /// Accepts an editable .hive document or a compact .hivepack export.
    /// Defaults to the first artboard and its state machine. Supply an animation
    /// name to run a single timeline independently of the graph.
    public init(data: Data, artboard: String? = nil, animation: String? = nil) throws {
        let project = try ProjectArchive.decode(data)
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
    public func reset() {
        player = startMachine(board.machine)
        frames = 0
        paused = false
    }
    @discardableResult
    public func set(_ input: String, to value: Double) -> Bool {
        guard value.isFinite, let target = board.machine.inputs.first(where: { $0.name == input })
        else { return false }
        self.player = setMachineInput(board.machine, player, target.id, value)
        return true
    }
    @discardableResult
    public func fire(_ trigger: String) -> Bool {
        guard board.machine.inputs.contains(where: { $0.name == trigger && $0.type == .trigger }) else {
            return false
        }
        return set(trigger, to: 1)
    }
    public func advance(seconds: Double) {
        guard !paused, seconds.isFinite, seconds >= 0 else { return }
        if let clip {
            frames += seconds * Double(clip.fps)
            for input in board.machine.inputs where input.type == .trigger && player.inputs[input.id] != 0 {
                player.inputs[input.id] = 0
            }
            if clip.loop == .once && frames >= Double(clip.duration) { paused = true }
        } else {
            player = stepMachine(board.machine, player, board.clips, seconds * 1000)
        }
    }
    var scene: Scene {
        guard let clip else { return Scene(sampler.pose(board, player: player), board: board) }
        var layers = sampler.pose(
            board, clip: clip, frame: AnimationEngine.playbackFrame(frames, clip: clip), inputs: player.inputs)
        applyBindings(board.machine, player, &layers)
        return Scene(layers, board: board)
    }
    func send(_ event: MachineEvent, ids: [ID]) {
        player = sendMachineEvent(board.machine, player, event, ids)
    }
}

/// Embeds a local .hive or .hivepack project in SwiftUI, with pointer listeners and playback.
public struct HiveView: View {
    private let player: HivePlayer
    @State private var renderer = Renderer()
    @State private var hovered: [ID] = []
    @State private var inside = false
    @State private var pressed: [ID]?
    @State private var visible = false
    private let preferredFramesPerSecond: Int
    @Environment(\.scenePhase) private var scenePhase

    public init(player: HivePlayer) {
        self.init(player: player, preferredFramesPerSecond: 120)
    }

    /// A display-link preference in the range 10...120. The OS selects the actual cadence.
    public init(player: HivePlayer, preferredFramesPerSecond: Int) {
        self.player = player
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
            running: visible && !player.paused && scenePhase != .background,
            preferredFramesPerSecond: preferredFramesPerSecond,
            advance: player.advance(seconds:))
    }
}
