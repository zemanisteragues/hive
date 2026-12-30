import Foundation

/// A straight-line numeric language. Only compiled operations can run during
/// playback. Source text never reaches a system scripting or expression API.
struct MotionScript: Sendable {
    struct Issue: LocalizedError {
        var message: String
        var errorDescription: String? { message }
    }

    private enum Instruction: Sendable {
        case constant(Double), property(AnimProp), input(String), local(Int)
        case time, frame, progress, operation(Operation)
    }

    private enum Operation: String, Sendable {
        case add = "+", subtract = "-", multiply = "*", divide = "/", remainder = "%"
        case less = "<", greater = ">", equal = "==", atLeast = ">=", atMost = "<=", different = "!="
        case neg, sin, cos, abs, floor, ceil, round, sqrt, min, max, clamp, mix, choose, spring
        var precedence: Int {
            switch self {
            case .less, .greater, .equal, .atLeast, .atMost, .different: 1
            case .add, .subtract: 2
            case .multiply, .divide, .remainder: 3
            default: 0
            }
        }
        var arity: Int {
            switch self {
            case .neg, .sin, .cos, .abs, .floor, .ceil, .round, .sqrt: 1
            case .clamp, .mix, .choose, .spring: 3
            default: 2
            }
        }
        func evaluate(_ a: Double, _ b: Double, _ c: Double) -> Double {
            switch self {
            case .add: a + b
            case .subtract: a - b
            case .multiply: a * b
            case .divide: a / b
            case .remainder: a.truncatingRemainder(dividingBy: b)
            case .less: a < b ? 1 : 0
            case .greater: a > b ? 1 : 0
            case .equal: a == b ? 1 : 0
            case .atLeast: a >= b ? 1 : 0
            case .atMost: a <= b ? 1 : 0
            case .different: a != b ? 1 : 0
            case .neg: -a
            case .sin: Foundation.sin(a)
            case .cos: Foundation.cos(a)
            case .abs: Swift.abs(a)
            case .floor: a.rounded(.down)
            case .ceil: a.rounded(.up)
            case .round: a.rounded()
            case .sqrt: a.squareRoot()
            case .min: Swift.min(a, b)
            case .max: Swift.max(a, b)
            case .clamp: Swift.max(b, Swift.min(a, c))
            case .mix: a + (b - a) * c
            case .choose: a != 0 ? b : c
            case .spring: Spring.displacement(seconds: a, frequency: b, damping: c)
            }
        }
    }

    private struct Parser {
        var tokens: [String] = []
        var cursor = 0
        var locals: [String: Int] = [:]
        var code: [Instruction] = []
        var current: String { cursor < tokens.count ? tokens[cursor] : "" }
        mutating func accept(_ token: String) -> Bool {
            guard current == token else { return false }
            cursor += 1
            return true
        }
        mutating func require(_ token: String) throws {
            if !accept(token) { throw Issue(message: "Expected “\(token)”") }
        }
        mutating func lex(_ line: Substring) throws {
            cursor = 0
            code.removeAll(keepingCapacity: true)
            tokens.removeAll(keepingCapacity: true)
            let normalized = line.replacingOccurrences(of: "“", with: "\"").replacingOccurrences(
                of: "”", with: "\"")
            var rest = normalized[...]
            while let first = rest.first {
                if rest.hasPrefix("//") { break }
                if first.isWhitespace { rest.removeFirst(); continue }
                let word: String
                if first == "\"" {
                    let tail = rest.dropFirst()
                    guard let end = tail.firstIndex(of: "\"") else { throw Issue(message: "Unclosed input name") }
                    word = String(rest[...end])
                } else if first.isNumber || first == "." {
                    word = String(rest.prefix { $0.isNumber || $0 == "." })
                } else if first.isLetter || first == "_" {
                    word = String(rest.prefix { $0.isLetter || $0.isNumber || $0 == "_" })
                } else if ["==", "!=", ">=", "<="].contains(String(rest.prefix(2))) {
                    word = String(rest.prefix(2))
                } else {
                    word = String(first)
                }
                tokens.append(word)
                rest = rest.dropFirst(word.count)
            }
        }
        mutating func expression(_ minimum: Int = 1, depth: Int = 0) throws {
            guard depth < 24 else { throw Issue(message: "Expression is too deeply nested") }
            let token = current
            if accept("-") {
                try expression(4, depth: depth + 1)
                code.append(.operation(.neg))
            } else if accept("(") {
                try expression(depth: depth + 1)
                try require(")")
            } else if accept("input") {
                try require("(")
                guard current.hasPrefix("\"") else { throw Issue(message: "Use input(\"Name\")") }
                code.append(.input(String(current.dropFirst().dropLast())))
                cursor += 1
                try require(")")
            } else if let op = Operation(rawValue: token), op.precedence == 0,
                op != .spring || locals[token] == nil || tokens.dropFirst(cursor + 1).first == "("
            {
                cursor += 1
                try require("(")
                for index in 0..<op.arity {
                    if index > 0 { try require(",") }
                    try expression(depth: depth + 1)
                }
                try require(")")
                code.append(.operation(op))
            } else {
                cursor += 1
                if let number = Double(token), number.isFinite {
                    code.append(.constant(number))
                } else if let prop = AnimProp(rawValue: token) {
                    code.append(.property(prop))
                } else if let i = locals[token] {
                    code.append(.local(i))
                } else {
                    switch token {
                    case "pi": code.append(.constant(.pi))
                    case "tau": code.append(.constant(2 * .pi))
                    case "time": code.append(.time)
                    case "frame": code.append(.frame)
                    case "progress": code.append(.progress)
                    default: throw Issue(message: token.isEmpty ? "Expected a value" : "Unknown value “\(token)”")
                    }
                }
            }
            while let op = Operation(rawValue: current), op.precedence >= minimum {
                cursor += 1
                try expression(op.precedence + 1, depth: depth + 1)
                code.append(.operation(op))
            }
        }
    }
    private var lines: [(AnimProp?, [Instruction])] = []
    private(set) var outputs: Set<AnimProp> = []
    private(set) var inputs: Set<String> = []

    /// Recognize a rotation offset in compiled code, including grouping and comments.
    /// Additional statements or operations require the native interpreter.
    var additiveRotation: (name: String, multiplier: Double)? {
        guard lines.count == 1, lines[0].0 == .rotation else { return nil }
        let code = lines[0].1
        guard code.count == 3 || code.count == 5, case .property(.rotation) = code[0],
            case .operation(let op) = code.last, op == .add || op == .subtract
        else { return nil }
        let sign = op == .add ? 1.0 : -1.0
        if code.count == 3, case .input(let name) = code[1] { return (name, sign) }
        guard code.count == 5, case .operation(.multiply) = code[3] else { return nil }
        switch (code[1], code[2]) {
        case (.input(let name), .constant(let scale)), (.constant(let scale), .input(let name)):
            return (name, scale * sign)
        default: return nil
        }
    }

    init(_ source: String) throws {
        guard source.utf8.count <= 4096 else { throw Issue(message: "Scripts are limited to 4 KiB") }
        var parser = Parser()
        var count = 0
        for (index, line) in source.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)
            .enumerated()
        {
            do {
                try parser.lex(line)
                if parser.tokens.isEmpty { continue }
                count += parser.tokens.count
                guard count <= 512 else { throw Issue(message: "Use at most 512 tokens per script") }
                let local = parser.accept("let")
                let target = parser.current
                let prop = AnimProp(rawValue: target)
                if local {
                    guard target.first?.isLetter == true, parser.locals[target] == nil, prop == nil,
                        !["time", "frame", "progress", "pi", "tau", "let", "input"].contains(target),
                        Operation(rawValue: target) == nil || target == "spring", Double(target) == nil
                    else { throw Issue(message: "Choose a unique variable name") }
                } else if prop == nil {
                    throw Issue(message: "Expected a layer property or let")
                }
                parser.cursor += 1
                try parser.require("=")
                try parser.expression()
                guard parser.current.isEmpty else { throw Issue(message: "Unexpected “\(parser.current)”") }
                if let prop { outputs.insert(prop) } else { parser.locals[target] = parser.locals.count }
                for case .input(let name) in parser.code { inputs.insert(name) }
                lines.append((prop, parser.code))
            } catch {
                throw Issue(message: "Line \(index + 1) · \(error.localizedDescription)")
            }
        }
        guard !outputs.isEmpty else { throw Issue(message: "Assign at least one property") }
    }

    /// A non-finite intermediate discards the whole script for this frame.
    @discardableResult
    func apply(to layer: inout Layer, frame: Double, fps: Int, duration: Int, inputs: [String: Double]) -> Bool {
        var pose = layer
        var locals: [Double] = []
        var stack: [Double] = []
        for (target, instructions) in lines {
            for op in instructions {
                let result: Double
                switch op {
                case .constant(let value): result = value
                case .property(let prop): result = pose[prop]
                case .local(let i): result = locals[i]
                case .input(let name): result = inputs[name] ?? 0
                case .frame: result = frame
                case .time: result = frame / Double(fps)
                case .progress: result = frame / Double(duration)
                case .operation(let operation):
                    let c = operation.arity == 3 ? stack.removeLast() : 0
                    let b = operation.arity >= 2 ? stack.removeLast() : 0
                    result = operation.evaluate(stack.removeLast(), b, c)
                }
                guard result.isFinite else { return false }
                stack.append(result)
            }
            let value = stack.removeLast()
            if let target { pose[target] = target.limited(value) } else { locals.append(value) }
        }
        layer = pose
        return true
    }
}
