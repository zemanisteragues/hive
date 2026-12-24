import CoreGraphics
import Foundation

/// The same number syntax is used by path data, transforms, points and viewBox.
/// Separators are optional before a sign, the second decimal point or an arc flag.
struct SVGNumbers {
    private let bytes: [UInt8]
    private var index = 0

    init(_ string: String) { bytes = Array(string.utf8) }

    private var next: UInt8 { index < bytes.count ? bytes[index] : 0 }
    private var isDigit: Bool { (48...57).contains(next) }

    private mutating func skipSpace() {
        while next == 32 || next == 44 || next == 9 || next == 10 || next == 13 { index += 1 }
    }

    mutating func command() -> Character? {
        skipSpace()
        guard (65...90).contains(next) || (97...122).contains(next) else { return nil }
        defer { index += 1 }
        return Character(UnicodeScalar(next))
    }

    mutating func flag() -> Bool? {
        skipSpace()
        guard next == 48 || next == 49 else { return nil }
        defer { index += 1 }
        return next == 49
    }

    mutating func number() -> CGFloat? {
        skipSpace()
        let start = index
        if next == 43 || next == 45 { index += 1 }
        let firstDigit = index
        while isDigit { index += 1 }
        if next == 46 {
            index += 1
            let fraction = index
            while isDigit { index += 1 }
            if firstDigit == fraction - 1 && index == fraction { return nil }
        } else if firstDigit == index {
            return nil
        }
        if next == 69 || next == 101 {
            let exponent = index
            index += 1
            if next == 43 || next == 45 { index += 1 }
            if !isDigit { index = exponent }
            while isDigit { index += 1 }
        }
        guard let value = Double(String(decoding: bytes[start..<index], as: UTF8.self)),
            value.isFinite
        else { return nil }
        return CGFloat(value)
    }

    mutating func point(relativeTo origin: CGPoint = .zero) -> CGPoint? {
        guard let x = number(), let y = number() else { return nil }
        return CGPoint(x: origin.x + x, y: origin.y + y)
    }

    static func list(_ string: String) -> [CGFloat] {
        var reader = SVGNumbers(string)
        var result: [CGFloat] = []
        while let n = reader.number() { result.append(n) }
        return result
    }
}

enum SVGPath {
    /// Parses absolute and relative SVG commands. As in SVG, a malformed suffix
    /// stops drawing at the last complete segment.
    static func parse(_ d: String) -> CGPath {
        let path = CGMutablePath()
        var data = SVGNumbers(d)
        var command: Character = " "
        var current = CGPoint.zero
        var start = CGPoint.zero
        var cubicControl: CGPoint?
        var quadControl: CGPoint?

        func reflect(_ control: CGPoint?) -> CGPoint {
            guard let control else { return current }
            return CGPoint(x: 2 * current.x - control.x, y: 2 * current.y - control.y)
        }

        while true {
            if let letter = data.command() { command = letter }
            let relative = command.isLowercase
            let origin = relative ? current : .zero
            var nextCubic: CGPoint?
            var nextQuad: CGPoint?
            if path.isEmpty && command != "m" && command != "M" { break }
            switch command {
            case "M", "m":
                guard let p = data.point(relativeTo: origin) else { return path }
                path.move(to: p)
                start = p
                command = relative ? "l" : "L"
            case "L", "l":
                guard let p = data.point(relativeTo: origin) else { return path }
                path.addLine(to: p)
            case "H", "h":
                guard let x = data.number() else { return path }
                path.addLine(to: CGPoint(x: x + origin.x, y: current.y))
            case "V", "v":
                guard let y = data.number() else { return path }
                path.addLine(to: CGPoint(x: current.x, y: y + origin.y))
            case "C", "c", "S", "s":
                let smooth = command == "S" || command == "s"
                guard let c1 = smooth ? reflect(cubicControl) : data.point(relativeTo: origin),
                    let c2 = data.point(relativeTo: origin),
                    let p = data.point(relativeTo: origin)
                else { return path }
                path.addCurve(to: p, control1: c1, control2: c2)
                nextCubic = c2
            case "Q", "q", "T", "t":
                let smooth = command == "T" || command == "t"
                guard let c = smooth ? reflect(quadControl) : data.point(relativeTo: origin),
                    let p = data.point(relativeTo: origin)
                else { return path }
                path.addQuadCurve(to: p, control: c)
                nextQuad = c
            case "A", "a":
                guard let rx = data.number(), let ry = data.number(), let rotation = data.number(),
                    let large = data.flag(), let sweep = data.flag(),
                    let end = data.point(relativeTo: origin)
                else { return path }
                addArc(
                    to: path, from: current, end: end, rx: rx, ry: ry,
                    rotation: rotation, large: large, sweep: sweep)
            case "Z", "z":
                path.closeSubpath()
                current = start
                command = " "
                cubicControl = nil
                quadControl = nil
                continue
            default: return path
            }
            current = path.currentPoint
            cubicControl = nextCubic
            quadControl = nextQuad
        }
        return path
    }

    /// Convert endpoint coordinates to the ellipse's local unit circle. Splitting
    /// into sweeps of at most 90° keeps the cubic approximation close to the arc.
    private static func addArc(
        to path: CGMutablePath, from start: CGPoint, end: CGPoint,
        rx: CGFloat, ry: CGFloat, rotation: CGFloat,
        large: Bool, sweep: Bool
    ) {
        if start == end { return }
        guard rx != 0, ry != 0 else { path.addLine(to: end); return }
        let angle = rotation.truncatingRemainder(dividingBy: 360) * .pi / 180
        let c = cos(angle), s = sin(angle)
        let dx = (start.x - end.x) / 2, dy = (start.y - end.y) / 2
        var x = (dx * c + dy * s) / abs(rx), y = (dy * c - dx * s) / abs(ry)
        let scale = max(1, hypot(x, y))
        x /= scale
        y /= scale
        let a = abs(rx) * scale, b = abs(ry) * scale
        let distance2 = x * x + y * y
        let k = (large == sweep ? -1.0 : 1.0) * sqrt(max(0, 1 / distance2 - 1))
        let cx = k * y, cy = -k * x
        var theta = atan2(y - cy, x - cx)
        var span = atan2(-y - cy, -x - cx) - theta
        if !sweep && span > 0 { span -= 2 * .pi }
        if sweep && span < 0 { span += 2 * .pi }
        guard span.isFinite, cx.isFinite, cy.isFinite, a.isFinite, b.isFinite else {
            path.addLine(to: end)
            return
        }
        let count = max(1, Int(ceil(abs(span) / (.pi / 2))))
        let step = span / CGFloat(count)
        let factor = 4 / CGFloat(3) * tan(step / 4)
        func point(_ t: CGFloat, tangent: CGFloat = 0) -> CGPoint {
            let u = a * (cx + cos(t) - tangent * sin(t))
            let v = b * (cy + sin(t) + tangent * cos(t))
            return CGPoint(
                x: (start.x + end.x) / 2 + c * u - s * v,
                y: (start.y + end.y) / 2 + s * u + c * v)
        }
        for i in 0..<count {
            let next = theta + step
            let p = i == count - 1 ? end : point(next)
            path.addCurve(
                to: p, control1: point(theta, tangent: factor),
                control2: point(next, tangent: -factor))
            theta = next
        }
    }

    static func serialize(_ path: CGPath, compact: Bool = false) -> String {
        func number(_ x: CGFloat) -> String {
            // Limit repeated browser mesh samples to about one part per million.
            // Editable paths and native SVG exports retain full precision.
            if compact { return String(format: "%.7g", Double(x)) }
            let text = String(Double(x))
            return text.hasSuffix(".0") ? String(text.dropLast(2)) : text
        }
        func point(_ p: CGPoint) -> String { "\(number(p.x)) \(number(p.y))" }
        var segments: [String] = []
        path.applyWithBlock { element in
            let p = element.pointee.points
            switch element.pointee.type {
            case .moveToPoint: segments.append("M\(point(p[0]))")
            case .addLineToPoint: segments.append("L\(point(p[0]))")
            case .addQuadCurveToPoint: segments.append("Q\(point(p[0])) \(point(p[1]))")
            case .addCurveToPoint:
                segments.append("C\(point(p[0])) \(point(p[1])) \(point(p[2]))")
            case .closeSubpath: segments.append("Z")
            @unknown default: break
            }
        }
        return segments.joined(separator: " ")
    }
}
