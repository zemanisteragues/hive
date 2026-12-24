import Foundation

enum MachineEvent: String, Codable, Sendable, CaseIterable {
    case click = "Click"
    case pointerEnter = "Pointer enter"
    case pointerLeave = "Pointer leave"
    case pointerDown = "Pointer down"
    case pointerUp = "Pointer up"
}

struct MachineInput: Codable, Sendable, Hashable, Identifiable {
    enum Kind: String, Codable, Sendable, CaseIterable {
        case trigger = "Trigger"
        case boolean = "Boolean"
        case number = "Number"
    }
    var id = uid()
    var name: String
    var type: Kind
    /// Boolean and trigger inputs use zero and one.
    var initial: Double = 0
}

struct MachineCondition: Codable, Sendable, Hashable, Identifiable {
    enum Comparison: String, Codable, Sendable, CaseIterable {
        case equal = "=", different = "≠", less = "<", greater = ">", atMost = "≤", atLeast = "≥"

        func test(_ a: Double, _ b: Double) -> Bool {
            switch self {
            case .equal: a == b
            case .different: a != b
            case .less: a < b
            case .greater: a > b
            case .atMost: a <= b
            case .atLeast: a >= b
            }
        }
    }
    var id = uid()
    var inputId: ID
    var comparison: Comparison = .equal
    var value: Double = 1
}

struct MachineListener: Codable, Sendable, Hashable, Identifiable {
    var id = uid()
    var event: MachineEvent = .click
    var layerId: ID?
    var inputId: ID
    var value: Double = 1
    var toggle = false
}

struct MachineBinding: Codable, Sendable, Hashable, Identifiable {
    var id = uid()
    var inputId: ID
    var layerId: ID
    var prop: AnimProp
    var multiplier: Double = 1
    var offset: Double = 0

    func output(_ value: Double) -> Double? {
        let result = value * multiplier + offset
        guard result.isFinite else { return nil }
        return prop.limited(result)
    }
}

extension AnimProp {
    func limited(_ result: Double) -> Double {
        // Match document geometry limits even when a listener sets an extreme value.
        let limit = 1_000_000_000.0
        switch self {
        case .opacity: return min(1, max(0, result))
        case .width, .height, .strokeWidth, .radius, .blur: return min(limit, max(0, result))
        default: return min(limit, max(-limit, result))
        }
    }
}

struct MachineState: Codable, Sendable, Hashable, Identifiable {
    var id = uid()
    var name: String
    var clipId: ID
    var x: Double = 0
    var y: Double = 0
}

struct MachineTransition: Codable, Sendable, Hashable, Identifiable {
    var id = uid()
    var from: ID
    var to: ID
    /// All conditions must match. Outgoing transitions are evaluated in list order.
    var conditions: [MachineCondition] = []
    /// Earliest switch point in source clip cycles (1 = end of clip).
    var exit: Double = 1
    /// Crossfade duration in milliseconds.
    var duration: Double = 120
}

struct MachineData: Codable, Sendable, Hashable {
    var states: [MachineState] = []
    var entry: ID = ""
    var inputs: [MachineInput] = []
    var transitions: [MachineTransition] = []
    var listeners: [MachineListener] = []
    var bindings: [MachineBinding] = []
}

extension MachineData {
    init(from decoder: Decoder) throws {
        let fields = try decoder.container(keyedBy: CodingKeys.self)
        states = try fields.decode([MachineState].self, forKey: .states)
        entry = try fields.decode(ID.self, forKey: .entry)
        inputs = try fields.decode([MachineInput].self, forKey: .inputs)
        transitions = try fields.decode([MachineTransition].self, forKey: .transitions)
        listeners = try fields.decode([MachineListener].self, forKey: .listeners)
        bindings = try fields.decodeIfPresent([MachineBinding].self, forKey: .bindings) ?? []
    }
}

struct MachinePlayer: Hashable, Sendable {
    struct Blend: Hashable, Sendable {
        var stateId: ID
        var transitionId: ID
        var elapsedMs: Double
        var duration: Double
    }
    var stateId: ID
    var elapsedMs: Double = 0
    var inputs: [ID: Double]
    var blend: Blend?
}

struct MachinePose: Sendable {
    var clip: Clip
    var frame: Double
    var previous: (clip: Clip, frame: Double)?
    var mix: Double
}

func createMachine(_ clips: [Clip]) -> MachineData {
    guard let clip = clips.first else { return MachineData() }
    let entry = MachineState(name: clip.name, clipId: clip.id)
    return MachineData(states: [entry], entry: entry.id)
}

func sampleMachine(_ clips: [Clip], _ layerId: ID) -> MachineData {
    var data = createMachine(clips)
    guard clips.count > 1 else { return data }
    let wave = MachineState(name: clips[1].name, clipId: clips[1].id, x: 328)
    let click = MachineInput(name: "Wave", type: .trigger)
    let trigger = MachineCondition(inputId: click.id)
    data.states.append(wave)
    data.inputs.append(click)
    data.listeners = [MachineListener(layerId: layerId, inputId: click.id)]
    data.transitions = [
        MachineTransition(from: data.entry, to: wave.id, conditions: [trigger], exit: 0),
        MachineTransition(from: wave.id, to: data.entry),
    ]
    if clips.count > 2 {
        let hover = MachineState(name: clips[2].name, clipId: clips[2].id, x: -328)
        let hovering = MachineInput(name: "Hovering", type: .boolean)
        data.states.append(hover)
        data.inputs.append(hovering)
        data.listeners += [
            MachineListener(event: .pointerEnter, layerId: layerId, inputId: hovering.id),
            MachineListener(event: .pointerLeave, layerId: layerId, inputId: hovering.id, value: 0),
        ]
        // Prefer the hover pose over idle when the pointer stays on the robot.
        data.transitions.insert(
            MachineTransition(
                from: wave.id, to: hover.id,
                conditions: [MachineCondition(inputId: hovering.id)]), at: 1)
        data.transitions += [
            MachineTransition(
                from: hover.id, to: wave.id,
                conditions: [MachineCondition(inputId: click.id)], exit: 0),
            MachineTransition(
                from: data.entry, to: hover.id,
                conditions: [MachineCondition(inputId: hovering.id)], exit: 0),
            MachineTransition(
                from: hover.id, to: data.entry,
                conditions: [MachineCondition(inputId: hovering.id, value: 0)], exit: 0),
        ]
    }
    return data
}

/// Prune stale references after editing. Removing an input removes the edges
/// that required it, so a guarded edge never becomes unconditional by accident.
func reconcileMachine(_ data: MachineData, _ clips: [Clip], _ layers: [Layer]) -> MachineData {
    var result = data
    let clipIds = Set(clips.map(\.id))
    result.states.removeAll { !clipIds.contains($0.clipId) }
    let stateIds = Set(result.states.map(\.id))
    let inputIds = Set(result.inputs.map(\.id))
    let layerIds = Set(layers.map(\.id))
    if !stateIds.contains(data.entry) { result.entry = result.states.first?.id ?? "" }
    result.transitions.removeAll { edge in
        !stateIds.contains(edge.from) || !stateIds.contains(edge.to)
            || edge.conditions.contains { !inputIds.contains($0.inputId) }
    }
    result.listeners.removeAll { listener in
        !inputIds.contains(listener.inputId) || listener.layerId.map { !layerIds.contains($0) } == true
    }
    result.bindings.removeAll { !inputIds.contains($0.inputId) || !layerIds.contains($0.layerId) }
    return result
}

/// Bindings override the blended pose for this frame. The original design and
/// its keyframes are unchanged when the preview stops.
func applyBindings(_ data: MachineData, _ player: MachinePlayer, _ layers: inout [Layer]) {
    guard !data.bindings.isEmpty else { return }
    let indices = Dictionary(layers.indices.map { (layers[$0].id, $0) }, uniquingKeysWith: { a, _ in a })
    for binding in data.bindings {
        guard let index = indices[binding.layerId], let input = player.inputs[binding.inputId],
            let value = binding.output(input)
        else { continue }
        layers[index][binding.prop] = value
    }
}

func startMachine(_ data: MachineData) -> MachinePlayer {
    var values: [ID: Double] = [:]
    for input in data.inputs { values[input.id] = input.type == .trigger ? 0 : input.initial }
    let entry = data.states.contains { $0.id == data.entry } ? data.entry : (data.states.first?.id ?? "")
    return MachinePlayer(stateId: entry, inputs: values)
}

func setMachineInput(_ data: MachineData, _ player: MachinePlayer, _ id: ID, _ value: Double) -> MachinePlayer {
    guard value.isFinite, let input = data.inputs.first(where: { $0.id == id }) else { return player }
    var result = player
    result.inputs[id] = input.type == .number ? value : (value == 0 ? 0 : 1)
    return result
}

/// Click/down/up use the target layer and its ancestors. For enter/leave pass
/// only the layers whose boundary was crossed, or [] for the whole artboard.
func sendMachineEvent(
    _ data: MachineData, _ player: MachinePlayer, _ event: MachineEvent,
    _ layerIds: [ID] = []
) -> MachinePlayer {
    var result = player
    for listener in data.listeners where event == listener.event {
        if let layerId = listener.layerId {
            guard layerIds.contains(layerId) else { continue }
        } else if (event == .pointerEnter || event == .pointerLeave) && !layerIds.isEmpty {
            continue
        }
        let value = listener.toggle ? (result.inputs[listener.inputId] == 0 ? 1.0 : 0.0) : listener.value
        result = setMachineInput(data, result, listener.inputId, value)
    }
    return result
}

private func clipForState(_ data: MachineData, _ stateId: ID, _ clips: [Clip]) -> Clip? {
    let clipId = data.states.first { $0.id == stateId }?.clipId
    return clips.first { $0.id == clipId }
}

func stepMachine(_ data: MachineData, _ player: MachinePlayer, _ clips: [Clip], _ dtMs: Double) -> MachinePlayer {
    guard let clip = clipForState(data, player.stateId, clips) else { return startMachine(data) }
    let dt = dtMs.isFinite ? max(0, dtMs) : 0
    let elapsed = player.elapsedMs + dt
    let cycles = elapsed * Double(clip.fps) / (1000 * Double(max(1, clip.duration)))
    // One edge per tick bounds the work even if two immediate edges form a cycle.
    let edge = data.transitions.first { transition in
        transition.from == player.stateId && cycles + 1e-9 >= transition.exit
            && transition.conditions.allSatisfy { test in
                guard let value = player.inputs[test.inputId] else { return false }
                return test.comparison.test(value, test.value)
            }
    }
    var result = player
    for input in data.inputs where input.type == .trigger && player.inputs[input.id] != 0 {
        result.inputs[input.id] = 0
    }
    if let edge {
        result.blend =
            edge.duration > 0
            ? .init(stateId: player.stateId, transitionId: edge.id, elapsedMs: elapsed, duration: edge.duration)
            : nil
        result.stateId = edge.to
        result.elapsedMs = 0
    } else {
        result.elapsedMs = elapsed
        if let blend = player.blend, elapsed < blend.duration {
            result.blend?.elapsedMs += dt
        } else {
            result.blend = nil
        }
    }
    return result
}

private func clipFrame(_ clip: Clip, _ elapsedMs: Double) -> Double {
    let f = elapsedMs * Double(clip.fps) / 1000
    let d = Double(clip.duration)
    guard d > 0 else { return 0 }
    switch clip.loop {
    case .once: return min(d, f)
    case .pingpong: return d - abs(f.truncatingRemainder(dividingBy: 2 * d) - d)
    case .loop: return f.truncatingRemainder(dividingBy: d)
    }
}

func machinePose(_ data: MachineData, _ player: MachinePlayer, _ clips: [Clip]) -> MachinePose? {
    guard let clip = clipForState(data, player.stateId, clips) else { return nil }
    var pose = MachinePose(clip: clip, frame: clipFrame(clip, player.elapsedMs), mix: 1)
    if let blend = player.blend, let previous = clipForState(data, blend.stateId, clips) {
        pose.previous = (previous, clipFrame(previous, blend.elapsedMs))
        pose.mix = min(1, player.elapsedMs / blend.duration)
    }
    return pose
}
