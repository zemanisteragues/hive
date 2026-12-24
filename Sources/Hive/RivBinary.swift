#if os(macOS)
import Foundation

struct RivError: LocalizedError {
    let errorDescription: String?
    init(_ message: String) { errorDescription = message }
}

// Public v7 runtime wire IDs from rive-runtime/include/rive/generated.
// Keep this allowlist narrow. Guessing whether an unknown object occupies an
// artboard slot could silently retarget every following parent and keyframe.
enum RivKind: Int {
    case artboard = 1, node = 2, shape = 3, ellipse = 4, straight = 5, detached = 6
    case rectangle = 7, legacyShapeSlot = 9, path = 16, radial = 17, color = 18, stop = 19, fill = 20, linear = 22
    case backboard = 23, stroke = 24, keyedObject = 25, keyedProperty = 26, ease = 28
    case key = 30, animation = 31, asymmetric = 34, mirrored = 35, colorKey = 37
    case bone = 40, rootBone = 41, clippingShape = 42, skin = 43, tendon = 44, vertexWeight = 45
    case trim = 47, drawTarget = 48, drawRules = 49
    case idKey = 50, polygon = 51, star = 52
    case stateMachine = 53, numberInput = 56, stateLayer = 57, trigger = 58, boolInput = 59
    case animationState = 61, anyState = 62, entry = 63, exit = 64, transition = 65
    case triggerCondition = 68, numberCondition = 70, boolCondition = 71
    case ikConstraint = 81, listener = 114, fire = 115, changeBool = 117, changeNumber = 118
    case valueCurve = 138, elastic = 174, layoutStyle = 420

    var isStateMachine: Bool {
        (Self.stateMachine.rawValue...Self.boolCondition.rawValue).contains(rawValue)
            || (Self.listener.rawValue...Self.changeNumber.rawValue).contains(rawValue)
    }
    var isBone: Bool { self == .bone || self == .rootBone }
    var isGeometry: Bool { [.ellipse, .rectangle, .path, .polygon, .star].contains(self) }
    var isLayer: Bool { self == .node || self == .shape || isBone }
}

enum RivField: Int {
    case name = 4, parent = 5, boardWidth = 7, boardHeight = 8, boardX = 9, boardY = 10
    case originX = 11, originY = 12, x = 13, y = 14, rotation = 15, scaleX = 16, scaleY = 17, opacity = 18
    case width = 20, height = 21, blend = 23, vertexX = 24, vertexY = 25, vertexRadius = 26, radius = 31
    case closed = 32, startY = 33, endX = 34, endY = 35, color = 37, stopColor = 38, position = 39
    case fillRule = 40, visible = 41, startX = 42, alpha = 46, thickness = 47, cap = 48, join = 49
    case scaleStroke = 50, target = 51, property = 53, clipName = 55, fps = 56, duration = 57
    case speed = 58, loopMode = 59, workStart = 60, workEnd = 61, workArea = 62
    case x1 = 63, y1 = 64, x2 = 65, y2 = 66, frame = 67, interpolation = 68, interpolator = 69, value = 70
    case angle = 79, inLength = 80, outLength = 81, mirrorAngle = 82, mirrorLength = 83
    case inAngle = 84, inDistance = 85, outAngle = 86, outDistance = 87, animatedColor = 88
    case boneLength = 89, rootX = 90, rootY = 91
    case clipSource = 92, clipRule = 93, clipVisible = 94
    case boneID = 95, bindXX = 96, bindYX = 97, bindXY = 98, bindYY = 99, bindTX = 100, bindTY = 101
    case weights = 102, indices = 103, skinXX = 104, skinYX = 105, skinXY = 106, skinYY = 107, skinTX = 108,
        skinTY = 109
    case trimStart = 114, trimEnd = 115, trimOffset = 116, trimMode = 117
    case drawableID = 119, placement = 120, drawTargetID = 121, idKeyValue = 122
    case anchorX = 123, anchorY = 124, sides = 125, rounding = 126, innerRadius = 127
    case pathFlags = 128, drawableFlags = 129, stateName = 138, initialNumber = 140, initialBool = 141
    case animationID = 149, destination = 151, flags = 152, input = 155, condition = 156, threshold = 157
    case transitionDuration = 158, exitTime = 160, cornerTR = 161, cornerBL = 162, cornerBR = 163
    case linked = 164, strength = 172, ikTarget = 173, invertDirection = 174, parentBoneCount = 175
    case clip = 196, listenerTarget = 224, listenerType = 225, actionInput = 227
    case boolAction = 228, numberAction = 229, defaultMachine = 236, transitionType = 349, transitionEase = 350
    case quantize = 376, elasticMode = 405, amplitude = 406, period = 407
    case strokePosition = 470, stateFlags = 536, weight = 537, paintBlend = 747, hole = 770
    case runtimeFlags = 1148

    enum Wire: Int { case uint, string, float, color, bool }

    var wire: Wire {
        switch self {
        case .name, .clipName, .stateName: .string
        case .closed, .visible, .scaleStroke, .workArea, .linked, .initialBool, .clip, .quantize, .hole,
            .clipVisible, .invertDirection:
            .bool
        case .stopColor, .color, .animatedColor: .color
        case .parent, .blend, .fillRule, .cap, .join, .target, .property, .fps, .duration, .loopMode,
            .workStart, .workEnd, .frame, .interpolation, .interpolator, .sides, .pathFlags, .drawableFlags,
            .animationID, .destination, .flags, .input, .condition, .transitionDuration, .exitTime,
            .defaultMachine, .transitionType, .transitionEase, .strokePosition, .stateFlags, .weight,
            .listenerTarget, .listenerType, .actionInput, .boolAction, .paintBlend, .runtimeFlags, .trimMode,
            .clipSource, .clipRule, .ikTarget, .parentBoneCount, .elasticMode, .drawableID, .placement,
            .drawTargetID, .idKeyValue, .boneID, .weights, .indices:
            .uint
        default: .float
        }
    }

    static let animation: [AnimProp: RivField] = [
        .x: .x, .y: .y, .scaleX: .scaleX, .scaleY: .scaleY, .rotation: .rotation, .opacity: .opacity,
        .width: .width, .height: .height, .radius: .radius, .strokeWidth: .thickness,
    ]
}

// All numeric values fit exactly in a Double (uint32, float32 and ARGB32).
struct RivObject {
    var kind: RivKind
    var numbers: [RivField: Double]
    var name: String

    init(_ kind: RivKind, _ numbers: [RivField: Double] = [:], name: String = "") {
        self.kind = kind
        self.numbers = numbers
        self.name = name
    }

    subscript(_ field: RivField, fallback: Double = 0) -> Double { numbers[field] ?? fallback }
    var parent: Int { Int(self[.parent]) }
}

enum RivCodec {
    static let byteLimit = 32 * 1024 * 1024
    static let objectLimit = 200_000
    static let nameLimit = 16_384
    static let caps = ["butt", "round", "square"]
    static let joins = ["miter", "round", "bevel"]
    static let blends = [3: "Normal", 12: "Add", 14: "Screen", 15: "Overlay", 24: "Multiply"]

    static func argb(_ color: String) -> Double {
        let hex = color.hasPrefix("#") ? color.dropFirst() : color[...]
        guard let rgba = UInt32(hex, radix: 16) else { return 0 }
        return Double(hex.count == 8 ? (rgba << 24) | (rgba >> 8) : rgba | 0xFF00_0000)
    }

    static func hex(_ value: Double, alpha: Double = 1) -> String {
        let argb = UInt32(value)
        let a = UInt32((Double(argb >> 24) * min(1, max(0, alpha))).rounded())
        let rgb = argb & 0xFF_FFFF
        return a == 255 ? String(format: "#%06X", rgb) : String(format: "#%08X", (rgb << 8) | a)
    }
}

struct RivWriter {
    // Signature, major, minor, file ID, empty extension table, Backboard.
    private(set) var data = Data([82, 73, 86, 69, 7, 0, 0, 0, 23, 0])
    private var count = 1

    private mutating func uint(_ value: Int) {
        var bits = value
        while bits > 127 {
            data.append(UInt8(bits & 127) | 128)
            bits >>= 7
        }
        data.append(UInt8(bits))
    }

    private mutating func word(_ bits: UInt32) {
        withUnsafeBytes(of: bits.littleEndian) { data.append(contentsOf: $0) }
    }

    mutating func write(_ object: RivObject) throws {
        count += 1
        guard count <= RivCodec.objectLimit, object.name.utf8.count <= RivCodec.nameLimit else {
            throw RivError("This project exceeds the Rive object or name length limit.")
        }
        uint(object.kind.rawValue)
        if !object.name.isEmpty {
            let key: RivField =
                switch object.kind {
                case .animation, .stateMachine: .clipName
                case .stateLayer, .trigger, .boolInput, .numberInput: .stateName
                default: .name
                }
            uint(key.rawValue)
            uint(object.name.utf8.count)
            data.append(contentsOf: object.name.utf8)
        }
        for (key, number) in object.numbers.sorted(by: { $0.key.rawValue < $1.key.rawValue }) {
            uint(key.rawValue)
            switch key.wire {
            case .uint, .bool, .color:
                guard let value = UInt32(exactly: number) else { throw RivError("Invalid Rive integer.") }
                if key.wire == .color { word(value) } else { uint(Int(value)) }
            case .float:
                guard Float(number).isFinite else { throw RivError("Invalid Rive coordinate.") }
                word(Float(number).bitPattern)
            case .string: throw RivError("Invalid numeric field in Rive object.")
            }
        }
        data.append(0)
        guard data.count <= RivCodec.byteLimit else { throw RivError("Rive export exceeds 32 MiB.") }
    }
}

struct RivReader {
    private let data: Data
    private var position: Int
    private var fields: [Int: RivField.Wire] = [:]
    private var count = 0
    private var fieldCount = 0
    private var polygonPoints = 0
    private(set) var ignoredFields = false

    init(_ data: Data) throws {
        guard data.count <= RivCodec.byteLimit else { throw RivError("Rive import exceeds 32 MiB.") }
        self.data = data
        position = data.startIndex
        guard data.starts(with: "RIVE".utf8) else { throw RivError("Missing RIVE file signature.") }
        position += 4
        guard try uint() == 7 else {
            throw RivError("Only Rive runtime files with major version 7 are supported.")
        }
        _ = try uint()  // minor
        _ = try varint()  // 64-bit file identifier
        var ids: [Int] = []
        while true {
            let id = try uint()
            if id == 0 { break }
            guard id <= 65_535, ids.count < 65_535 else { throw RivError("Invalid Rive property table.") }
            ids.append(id)
        }
        // The runtime stores four two-bit entries in each 32-bit word.
        var bits: UInt32 = 0
        for (index, id) in ids.enumerated() {
            if index.isMultiple(of: 4) { bits = try word() }
            fields[id] = RivField.Wire(rawValue: Int(bits & 3))
            bits >>= 2
        }
    }

    private mutating func byte() throws -> UInt8 {
        guard position < data.endIndex else { throw RivError("Truncated Rive data.") }
        defer { position += 1 }
        return data[position]
    }

    private mutating func varint() throws -> UInt64 {
        var value: UInt64 = 0
        for shift in stride(from: 0, through: 63, by: 7) {
            let next = try byte()
            guard shift < 63 || next <= 1 else { throw RivError("Oversized Rive integer.") }
            value |= UInt64(next & 127) << shift
            if next < 128 { return value }
        }
        throw RivError("Invalid Rive integer.")
    }

    private mutating func uint() throws -> Int {
        let n = try varint()
        guard n <= UInt32.max else { throw RivError("Oversized Rive field.") }
        return Int(n)
    }

    private mutating func word() throws -> UInt32 {
        guard data.endIndex - position >= 4 else { throw RivError("Truncated Rive number.") }
        let start = position
        position += 4
        return data[start..<position].withUnsafeBytes { $0.loadUnaligned(as: UInt32.self).littleEndian }
    }

    mutating func next() throws -> RivObject? {
        if position == data.endIndex { return nil }
        count += 1
        guard count <= RivCodec.objectLimit else { throw RivError("Too many Rive objects.") }
        let type = try uint()
        guard let kind = RivKind(rawValue: type) else {
            throw RivError("Unsupported Rive object type \(type). Import requires the vector and timeline subset.")
        }
        var object = RivObject(kind)
        var seen = Set<Int>()
        while true {
            let id = try uint()
            if id == 0 {
                // Compound shapes can expand a compact list of stars into a
                // much larger editable path. Bound that work across the file.
                if kind == .star || kind == .polygon {
                    polygonPoints += Int(object[.sides, 5]) * (kind == .star ? 2 : 1)
                    guard polygonPoints <= 1_000_000 else { throw RivError("Too many Rive polygon vertices.") }
                }
                return object
            }
            fieldCount += 1
            guard fieldCount <= 1_600_000 else { throw RivError("Too many Rive properties.") }
            guard seen.count < 128, seen.insert(id).inserted else { throw RivError("Invalid Rive property list.") }
            let field = RivField(rawValue: id)
            guard let wire = field?.wire ?? fields[id] else {
                throw RivError("Cannot determine the size of Rive property \(id).")
            }
            if field == nil { ignoredFields = true }
            let number: Double
            switch wire {
            case .string:
                let size = try uint()
                guard size <= data.endIndex - position else { throw RivError("Truncated Rive name or asset.") }
                if field != nil {
                    guard size <= RivCodec.nameLimit,
                        let name = String(data: data[position..<(position + size)], encoding: .utf8)
                    else { throw RivError("Invalid Rive name.") }
                    object.name = name
                }
                position += size
                continue
            case .uint:
                if field == nil { _ = try varint(); continue }
                number = Double(try uint())
            case .color: number = Double(try word())
            case .bool:
                number = Double(try byte())
                guard number <= 1 else { throw RivError("Invalid Rive boolean.") }
            case .float:
                number = Double(Float(bitPattern: try word()))
                guard number.isFinite && abs(number) <= 1_000_000_000 else {
                    throw RivError("Invalid Rive coordinate.")
                }
            }
            if let field { object.numbers[field] = number }
        }
    }
}
#endif
