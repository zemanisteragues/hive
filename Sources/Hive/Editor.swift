#if os(macOS)
import SwiftUI

enum EditorMode: String, CaseIterable { case design = "Design", animate = "Animate", interact = "State Machine" }
enum Tool: String, CaseIterable {
    case select, hand, rect, ellipse, polygon, star, pen, pencil, text, bone
    var icon: String {
        switch self {
        case .select: "cursorarrow"
        case .hand: "hand.raised"
        case .rect: "square"
        case .ellipse: "circle"
        case .polygon: "hexagon"
        case .star: "star"
        case .pen: "pencil.tip"
        case .pencil: "pencil"
        case .text: "textformat"
        case .bone: "point.3.connected.trianglepath.dotted"
        }
    }
    var label: String { self == .rect ? "Rectangle" : rawValue.capitalized }
    var shape: Bool { [.rect, .ellipse, .polygon, .star].contains(self) }
    var shortcut: String {
        switch self {
        case .select: "v"
        case .hand: "h"
        case .rect: "r"
        case .ellipse: "o"
        case .polygon: "y"
        case .star: "s"
        case .pen: "p"
        case .pencil: "b"
        case .text: "t"
        case .bone: "j"
        }
    }
}

@Observable @MainActor
final class Editor {
    private(set) var project: Project
    var boardId: ID
    var clipId: ID
    var selection: [ID]
    var expanded: Set<ID> = ["bot"]
    var mode: EditorMode = .animate
    var tool: Tool = .select
    var frame = 0.0
    var playing = false
    var player: MachinePlayer?
    var preview = false
    var zoom = 1.0
    var pan = CGSize.zero
    var grid = false
    var snapping = true
    var onion = false
    var notice: String?
    var problem: String?
    var fileURL: URL? {
        didSet {
            fileRevision = nil
            #if os(macOS)
            recentStore?.last = fileURL
            #endif
        }
    }
    #if os(macOS)
    /// Set by the app. Without a store the editor keeps no recent list.
    @ObservationIgnored var recentStore: RecentDocuments? {
        didSet { recentDocuments = recentStore?.urls ?? [] }
    }
    /// Shown in File → Open Recent, newest first.
    var recentDocuments: [URL] = []
    #endif
    @ObservationIgnored var fileRevision: DocumentStore.Revision?
    @ObservationIgnored var documentPrompts = DocumentPrompts()
    var exporting = false
    var showGettingStarted = false
    var showReview = false
    var showGame = false
    var editingCourse = false
    var review: ReviewSession?
    var modified = false
    var recoveryEnabled = true
    private struct HistoryItem {
        let project: Project
        let reviewID: UUID?
        let base: UUID?
    }
    private var undoStack: [HistoryItem] = []
    private var redoStack: [HistoryItem] = []
    private var gesture: Project?
    @ObservationIgnored private let sampler = PoseSampler()
    let recoveryStore: RecoveryStore
    @ObservationIgnored private(set) var recovery: Task<Void, Never>?
    @ObservationIgnored private(set) var draftURL: URL?
    @ObservationIgnored private var draftCleanup: Task<Void, Never>?
    @ObservationIgnored private var notification: Task<Void, Never>?
    private var forward = true

    init(
        project: Project = Demo.project(),
        recoveryDirectory: URL = URL.applicationSupportDirectory.appending(
            path: "Hive", directoryHint: .isDirectory)
    ) {
        recoveryStore = RecoveryStore(directory: recoveryDirectory)
        self.project = project
        boardId = project.boards[0].id
        clipId = project.boards[0].clips[0].id
        selection = project.boards[0].layers.contains(where: { $0.id == "bot" }) ? ["bot"] : []
    }

    var boardIndex: Int { project.boards.firstIndex { $0.id == boardId } ?? 0 }
    var board: Artboard { project.boards[boardIndex] }
    var clipIndex: Int { board.clips.firstIndex { $0.id == clipId } ?? 0 }
    var clip: Clip { board.clips[clipIndex] }
    var selected: Layer? { board.layers.first { $0.id == selection.last } }
    var canUndo: Bool { !undoStack.isEmpty }
    var canRedo: Bool { !redoStack.isEmpty }
    var machineActive: Bool { player != nil }
    var isAnimating: Bool { mode == .animate && !preview }
    var currentFrame: Int { Int(frame.rounded()) }
    var scene: Scene {
        if let player { return Scene(sampler.pose(board, player: player), board: board) }
        return Scene(mode == .animate || preview ? poseLayers(clip, frame: frame) : board.layers, board: board)
    }
    func poseLayers(_ clip: Clip, frame: Double) -> [Layer] {
        sampler.pose(board, clip: clip, frame: frame)
    }

    func notify(_ text: String) {
        notice = text
        notification?.cancel()
        notification = Task {
            try? await Task.sleep(for: .seconds(2.2))
            if !Task.isCancelled { notice = nil }
        }
    }

    func replace(_ value: Project, url: URL? = nil) {
        stop()
        recovery?.cancel()
        draftURL = nil
        project = value
        review = nil
        sampler.reset()
        fileURL = url
        undoStack.removeAll()
        redoStack.removeAll()
        gesture = nil
        switchBoard(value.boards[0].id)
        let demo = board.layers.contains { $0.id == "bot" }
        mode =
            board.clips.first?.tracks.isEmpty == false || board.layers.contains(where: { $0.script != nil })
            ? .animate : .design
        if board.layers.contains(where: { $0.id == "pip" }) { expanded = ["pip", "body"] }
        if board.id == "sky", board.layers.contains(where: { $0.id == "kite" }) { expanded = ["center", "kite"] }
        if demo { selection = ["bot"]; expanded = ["bot"] }
        modified = false
    }
    func switchBoard(_ id: ID) {
        stop()
        sampler.reset()
        boardId = id
        selection = []
        expanded = []
        setClip(board.clips[0].id)
        tool = .select
        fit()
    }
    func addBoard() {
        var new = Artboard(name: "Artboard \(project.boards.count+1)")
        new.machine = createMachine(new.clips)
        change { $0.boards.append(new) }
        switchBoard(new.id)
    }
    func removeBoard() {
        guard project.boards.count > 1 else { return }
        let index = boardIndex
        change { $0.boards.remove(at: index) }
        switchBoard(project.boards[0].id)
    }
    func fit() { zoom = 1; pan = .zero }
    func changeZoom(_ value: Double) { zoom = min(12, max(0.1, value)) }
    func setMode(_ new: EditorMode) { stop(); mode = new; tool = .select }
    func setClip(_ id: ID) { stop(); clipId = id; frame = 0; forward = true }
    func scrub(_ value: Double) { stop(); frame = min(Double(clip.duration), max(0, value)); forward = true }

    func stop() {
        player = nil
        playing = false
        preview = false
        showGame = false
        editingCourse = false
    }
    func previewScene() {
        stop()
        if board.game != nil {
            showGame = true
            return
        }
        preview = true
        if board.machine.states.isEmpty { play(true) } else { setPlayer(startMachine(board.machine)) }
    }
    func togglePlay() {
        if playing || player != nil { stop(); return }
        if mode == .interact {
            if !board.machine.states.isEmpty { setPlayer(startMachine(board.machine)) }
        } else {
            if mode == .design { mode = .animate }; play(true)
        }
    }
    func play(_ value: Bool) {
        guard value else { stop(); return }
        if clip.loop != .pingpong { forward = true; if frame >= Double(clip.duration) { frame = 0 } }
        playing = true
    }
    func setPlayer(_ value: MachinePlayer?) {
        guard let value else { stop(); return }
        player = value
    }
    func send(_ event: MachineEvent, _ ids: [ID]) {
        if let player { self.player = sendMachineEvent(board.machine, player, event, ids) }
    }
    func tick(_ elapsed: Double) {
        if let player {
            self.player = stepMachine(board.machine, player, board.clips, elapsed * 1000)
        } else if playing {
            let end = Double(clip.duration)
            let time = (forward ? frame : 2 * end - frame) + elapsed * Double(clip.fps)
            frame = AnimationEngine.playbackFrame(time, clip: clip)
            forward = clip.loop != .pingpong || time.truncatingRemainder(dividingBy: end * 2) < end
            if clip.loop == .once && time >= end { stop() }
        }
    }

    func beginGesture() { if gesture == nil { gesture = project } }
    func endGesture() {
        if let gesture, gesture != project { remember(gesture); scheduleRecovery() }
        gesture = nil
    }
    private func snapshot(_ value: Project) -> HistoryItem {
        HistoryItem(project: value, reviewID: review?.log.id, base: review?.base)
    }

    private func restore(_ item: HistoryItem) {
        project = item.project
        if let base = item.base, item.reviewID == review?.log.id { review?.base = base }
        normalize()
        modified = true
        scheduleRecovery()
    }

    private func remember(_ old: Project) {
        undoStack.append(snapshot(old))
        if undoStack.count > 80 { undoStack.removeFirst() }
        redoStack.removeAll()
        modified = true
    }
    private func normalize() {
        sampler.reset()
        if board.id != boardId { boardId = board.id }
        if clip.id != clipId { clipId = clip.id }
        frame = min(frame, Double(clip.duration))
        selection.removeAll { id in !board.layers.contains { $0.id == id } }
    }
    func change(_ body: (inout Project) -> Void) {
        let old = project
        var next = project
        body(&next)
        guard next != old else { return }
        project = next
        normalize()
        if gesture == nil { remember(old); scheduleRecovery() }
    }
    func mutateBoard(_ body: (inout Artboard) -> Void) {
        let i = boardIndex
        var next = board
        body(&next)
        let structural = next.layers.count != board.layers.count
        if structural || next.clips.count != board.clips.count {
            next.machine = reconcileMachine(next.machine, next.clips, next.layers)
        }
        if structural { MeshSolver.reconcile(&next.layers) }
        if next.layers.contains(where: { $0.constraint != nil }) {
            if structural {
                let ids = Set(next.layers.map(\.id))
                for j in next.layers.indices {
                    if let rule = next.layers[j].constraint, !ids.contains(rule.targetId) {
                        next.layers[j].constraint = nil
                    }
                }
            }
            guard ConstraintSolver.valid(next.layers) else {
                notify("This edit would break a constraint or create a dependency cycle")
                return
            }
        }
        change { $0.boards[i] = next }
    }
    func undo() {
        stop()
        guard let old = undoStack.popLast() else { return }
        redoStack.append(snapshot(project))
        restore(old)
    }
    func redo() {
        stop()
        guard let next = redoStack.popLast() else { return }
        undoStack.append(snapshot(project))
        restore(next)
    }

    func clearRecovery() {
        recovery?.cancel()
        guard let url = draftURL else { return }
        draftURL = nil
        // A new edit may replace or cancel the debounce task before the
        // previous session's file has been removed. Keep cleanup independent.
        draftCleanup = Task { [recoveryStore, draftCleanup] in
            await draftCleanup?.value
            await recoveryStore.remove(url)
        }
        recovery = draftCleanup
    }

    func terminationReply(resume: @escaping @MainActor () -> Void) -> NSApplication.TerminateReply {
        guard canReplace() else { return .terminateCancel }
        guard let draftCleanup else { return .terminateNow }
        // AppKit can end the process immediately after a synchronous reply.
        Task {
            await draftCleanup.value
            resume()
        }
        return .terminateLater
    }

    func scheduleRecovery(after delay: Duration = .milliseconds(650)) {
        guard recoveryEnabled else { return }
        recovery?.cancel()
        let snapshot = project
        let url = draftURL ?? recoveryStore.newDraft(for: project.name)
        draftURL = url
        recovery = Task.detached(priority: .utility) { [weak self, recoveryStore] in
            do {
                try await Task.sleep(for: delay)
                try Task.checkCancellation()
                let data = try DocumentStore.encode(snapshot)
                try await recoveryStore.write(data, to: url)
            } catch is CancellationError {
                return
            } catch {
                guard let self else { return }
                await MainActor.run {
                    guard !Task.isCancelled else { return }
                    self.notify("Could not write recovery file")
                }
            }
        }
    }
}
#endif
