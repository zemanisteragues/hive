#if os(macOS)
import Foundation

/// One animation layer with legacy Rive inputs, conditions and pointer actions.
/// Dropping just one untranslatable condition would change which edges fire,
/// so reject the graph as a unit while keeping its separate timelines.
enum RivMachine {
    private static let comparisons: [MachineCondition.Comparison] = [
        .equal, .different, .atMost, .atLeast, .less, .greater,
    ]
    private static let events: [Int: MachineEvent] = [
        0: .pointerEnter, 1: .pointerLeave, 2: .pointerDown, 3: .pointerUp, 6: .click,
    ]

    static func encode(_ board: Artboard, targets: [ID: Int], warnings: inout Set<String>) -> [RivObject] {
        let graph = board.machine
        if !graph.bindings.isEmpty { warnings.insert("Input property bindings were omitted.") }
        guard !graph.states.isEmpty else {
            if !graph.inputs.isEmpty || !graph.listeners.isEmpty {
                warnings.insert("Inputs without a state machine were omitted.")
            }
            return []
        }
        do { return try records(graph, clips: board.clips, targets: targets) } catch {
            warnings.insert(error.localizedDescription); return []
        }
    }

    private static func records(_ graph: MachineData, clips: [Clip], targets: [ID: Int]) throws -> [RivObject] {
        let inputs = Dictionary(uniqueKeysWithValues: graph.inputs.enumerated().map { ($1.id, $0) })
        let animations = Dictionary(uniqueKeysWithValues: clips.enumerated().map { ($1.id, $0) })
        // Entry, Any and Exit occupy local indices 0, 1 and 2.
        let states = Dictionary(uniqueKeysWithValues: graph.states.enumerated().map { ($1.id, $0 + 3) })
        let edges = Dictionary(grouping: graph.transitions, by: \.from)
        let unsupported = RivError(
            "The state machine contains unsupported conditions, timing or actions. Its timelines were retained.")
        guard let entry = states[graph.entry] else { throw unsupported }
        var records = [RivObject(.stateMachine, name: "State Machine")]
        for input in graph.inputs {
            switch input.type {
            case .trigger: records.append(RivObject(.trigger, name: input.name))
            case .boolean: records.append(RivObject(.boolInput, [.initialBool: input.initial], name: input.name))
            case .number:
                records.append(RivObject(.numberInput, [.initialNumber: input.initial], name: input.name))
            }
        }
        records.append(RivObject(.stateLayer, name: "Layer 1"))
        records.append(RivObject(.entry))
        records.append(RivObject(.transition, [.destination: Double(entry)]))
        records.append(RivObject(.anyState))
        records.append(RivObject(.exit))
        for state in graph.states {
            guard let clip = animations[state.clipId] else { throw unsupported }
            records.append(RivObject(.animationState, [.animationID: Double(clip)]))
            for edge in edges[state.id] ?? [] {
                guard let to = states[edge.to], UInt32(exactly: edge.duration.rounded()) != nil,
                    UInt32(exactly: (edge.exit * 100).rounded()) != nil
                else { throw unsupported }
                // Hive allows the next transition during a crossfade.
                var fields: [RivField: Double] = [
                    .destination: Double(to), .transitionDuration: edge.duration.rounded(), .flags: 32,
                ]
                if edge.exit > 0 {
                    // EnableEarlyExit | EnableExitTime | ExitTimeIsPercentage.
                    fields[.flags] = 44
                    fields[.exitTime] = (edge.exit * 100).rounded()
                }
                records.append(RivObject(.transition, fields))
                for test in edge.conditions {
                    guard let index = inputs[test.inputId], let op = comparisons.firstIndex(of: test.comparison)
                    else { throw unsupported }
                    let id = Double(index)
                    switch graph.inputs[index].type {
                    case .number:
                        records.append(
                            RivObject(
                                .numberCondition, [.input: id, .condition: Double(op), .threshold: test.value]))
                    case .boolean:
                        guard op <= 1 else { throw unsupported }
                        let truth = (test.value == 1) == (op == 0)
                        records.append(RivObject(.boolCondition, [.input: id, .condition: truth ? 0 : 1]))
                    case .trigger:
                        guard (op == 0 && test.value == 1) || (op == 1 && test.value == 0) else {
                            throw unsupported
                        }
                        records.append(RivObject(.triggerCondition, [.input: id]))
                    }
                }
            }
        }
        for listener in graph.listeners {
            guard let index = inputs[listener.inputId],
                let event = events.first(where: { $0.value == listener.event })?.key
            else {
                throw unsupported
            }
            let target = listener.layerId.flatMap { targets[$0] } ?? 0
            records.append(RivObject(.listener, [.listenerTarget: Double(target), .listenerType: Double(event)]))
            let id = Double(index)
            switch graph.inputs[index].type {
            case .number:
                records.append(RivObject(.changeNumber, [.actionInput: id, .numberAction: listener.value]))
            case .boolean:
                records.append(
                    RivObject(.changeBool, [.actionInput: id, .boolAction: listener.toggle ? 2 : listener.value]))
            case .trigger:
                guard listener.value == 1 else { throw unsupported }
                records.append(RivObject(.fire, [.actionInput: id]))
            }
        }
        return records
    }
}

extension RivMachine {
    static func decode(
        _ records: [RivObject], clips: inout [Clip], targets: [Int: ID], warnings: inout Set<String>
    ) throws -> MachineData {
        let unsupported = RivError(
            "The state machine uses unsupported structure or conditions. Its timelines were retained.")
        guard records.first?.kind == .stateMachine, records.filter({ $0.kind == .stateMachine }).count == 1,
            records.filter({ $0.kind == .stateLayer }).count == 1,
            records.filter({ $0.kind == .entry }).count == 1,
            records.filter({ $0.kind == .anyState }).count <= 1
        else { throw unsupported }
        var graph = MachineData()
        for record in records {
            switch record.kind {
            case .trigger: graph.inputs.append(MachineInput(name: record.name, type: .trigger))
            case .numberInput:
                graph.inputs.append(
                    MachineInput(name: record.name, type: .number, initial: record[.initialNumber]))
            case .boolInput:
                graph.inputs.append(MachineInput(name: record.name, type: .boolean, initial: record[.initialBool]))
            default: break
            }
        }

        // Transition destinations can appear later. Resolve the layer's local
        // state numbering first, including special states with no Hive node.
        var states: [Int: ID] = [:]
        var stateIndex = 0
        for record in records {
            switch record.kind {
            case .entry, .exit, .anyState: stateIndex += 1
            case .animationState:
                let index = Int(record[.animationID, -1])
                guard clips.indices.contains(index), record[.stateFlags] == 0 else { throw unsupported }
                let state = MachineState(
                    name: clips[index].name, clipId: clips[index].id, x: Double(graph.states.count) * 300)
                graph.states.append(state)
                states[stateIndex] = state.id
                stateIndex += 1
            default: break
            }
        }

        var current = -1
        var source: RivKind?
        var entryEdges = [MachineTransition]()
        var anyEdges = [MachineTransition]()
        var importWarnings = Set<String>()
        var edge: MachineTransition?
        var listener: RivObject?
        func finishEdge() {
            if let edge {
                switch source {
                case .entry: entryEdges.append(edge)
                case .anyState: anyEdges.append(edge)
                default: graph.transitions.append(edge)
                }
            }
            edge = nil
        }
        for record in records {
            switch record.kind {
            case .animationState, .entry, .exit, .anyState:
                finishEdge()
                current += 1
                source = record.kind
            case .transition:
                finishEdge()
                let flags = Int(record[.flags])
                let duration = record[.transitionDuration]
                // Pause-on-exit has no effect on a zero-duration transition.
                guard let destination = states[Int(record[.destination, -1])],
                    source == .entry || source == .anyState || states[current] != nil,
                    flags & ~(duration == 0 ? 60 : 44) == 0,
                    flags & 4 == 0 || (flags & 8 != 0 && source == .animationState),
                    record[.transitionType, 1] == 1, record.numbers[.transitionEase] == nil
                else { throw unsupported }
                let exit = flags & 4 == 0 ? 0 : record[.exitTime] / 100
                edge = MachineTransition(
                    from: states[current] ?? "", to: destination, exit: exit, duration: duration)
            case .triggerCondition, .boolCondition, .numberCondition:
                let index = Int(record[.input, -1])
                let op = Int(record[.condition])
                guard edge != nil, graph.inputs.indices.contains(index), comparisons.indices.contains(op) else {
                    throw unsupported
                }
                let input = graph.inputs[index]
                var test = MachineCondition(inputId: input.id)
                switch (record.kind, input.type) {
                case (.triggerCondition, .trigger): break
                case (.boolCondition, .boolean) where op <= 1: test.value = op == 0 ? 1 : 0
                case (.numberCondition, .number):
                    test.comparison = comparisons[op]; test.value = record[.threshold]
                default: throw unsupported
                }
                edge?.conditions.append(test)
            case .listener: listener = record
            case .fire, .changeNumber, .changeBool:
                let index = Int(record[.actionInput, -1])
                guard let listener, let event = events[Int(listener[.listenerType])],
                    graph.inputs.indices.contains(index)
                else {
                    throw unsupported
                }
                let target = Int(listener[.listenerTarget, Double(UInt32.max)])
                if target == Int(UInt32.max) {
                    // An unbound listener is inert, unlike an artboard listener (target 0).
                    importWarnings.insert("A listener without a target was omitted.")
                    continue
                }
                guard target == 0 || targets[target] != nil else { throw unsupported }
                let input = graph.inputs[index]
                var action = MachineListener(event: event, layerId: targets[target], inputId: input.id)
                switch (record.kind, input.type) {
                case (.fire, .trigger): break
                case (.changeNumber, .number): action.value = record[.numberAction]
                case (.changeBool, .boolean):
                    let value = record[.boolAction, 1]
                    action.toggle = value > 1
                    action.value = action.toggle ? 1 : value
                default: throw unsupported
                }
                graph.listeners.append(action)
            default: break
            }
        }
        finishEdge()
        guard !graph.states.isEmpty else { throw unsupported }
        // Hive starts directly in a named state. Resolve guarded entry branches
        // in source order. When no branch matches, retain the base artwork and
        // allow the first event to select an animation.
        let defaults = startMachine(graph).inputs
        let initial = entryEdges.first { edge in
            edge.conditions.allSatisfy { test in
                guard let value = defaults[test.inputId] else { return false }
                return test.comparison.test(value, test.value)
            }
        }
        var idleClip: Clip?
        if let initial, initial.duration == 0 {
            graph.entry = initial.to
            if !initial.conditions.isEmpty || entryEdges.count > 1 {
                importWarnings.insert("Conditional entry was resolved using the original input defaults.")
            }
        } else {
            guard !anyEdges.isEmpty || !entryEdges.isEmpty else { throw unsupported }
            let idle = Clip(name: "Entry", loop: .once)
            let state = MachineState(name: idle.name, clipId: idle.id, x: -300)
            graph.entry = state.id
            graph.states.append(state)
            idleClip = idle
            for var edge in entryEdges {
                edge.from = state.id
                graph.transitions.append(edge)
            }
            importWarnings.insert("An empty Entry timeline preserves the initial pose.")
        }

        if !anyEdges.isEmpty {
            // Rive tests Any State first, skipping transitions back to the
            // current state. Bound expansion of both edges and conditions.
            let cost = anyEdges.reduce(0) { $0 + 1 + $1.conditions.count }
            guard cost <= RivCodec.objectLimit / graph.states.count else { throw unsupported }
            var expanded = [MachineTransition]()
            for state in graph.states {
                for var edge in anyEdges where edge.to != state.id {
                    edge.id = uid()
                    edge.from = state.id
                    expanded.append(edge)
                }
            }
            graph.transitions = expanded + graph.transitions
            importWarnings.insert("Any State transitions were expanded onto the imported states.")
        }
        if let idleClip { clips.append(idleClip) }
        warnings.formUnion(importWarnings)
        return graph
    }
}
#endif
