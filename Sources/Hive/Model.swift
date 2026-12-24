import Foundation

typealias ID = String
func uid() -> ID { UUID().uuidString }

struct PaintGradient: Codable, Hashable, Sendable {
    enum Kind: String, Codable { case linear, radial }
    struct Stop: Codable, Hashable, Sendable {
        var offset: Double
        var color: String
    }
    var type: Kind = .linear
    var stops: [Stop]
    var x1: Double = 0.5
    var y1: Double = 0
    var x2: Double = 0.5
    var y2: Double = 1
}

struct Layer: Identifiable, Codable, Hashable, Sendable {
    enum Kind: String, Codable, CaseIterable { case rect, ellipse, path, star, polygon, text, image, group, bone }
    var id: ID = uid()
    var name: String
    var type: Kind
    var parentId: ID?
    var x: Double = 0
    var y: Double = 0
    var width: Double = 100
    var height: Double = 100
    var rotation: Double = 0
    var scaleX: Double = 1
    var scaleY: Double = 1
    var opacity: Double = 1
    var hidden: Bool = false
    var locked: Bool = false
    var fill: String = "#A78BFA"
    var gradient: PaintGradient?
    var stroke: String = "none"
    var strokeWidth: Double = 0
    var radius: Double = 0
    var d: String = ""
    var text: String = ""
    var fontSize: Double = 48
    var fontFamily: String = "Helvetica Neue"
    var fontWeight: Double = 500
    var imageData: Data?
    var sides: Int = 5
    var innerRadius: Double = 0.46
    var blur: Double = 0
    var blend: String = "Normal"
    var skewX: Double = 0
    var evenOdd: Bool = false
    var lineCap: String = "round"
    var lineJoin: String = "round"
    var clip: Bool = false
    var pivotX: Double = 0
    var pivotY: Double = 0
    var constraint: LayerConstraint?
    var mesh: MeshDeformation?
    var layout: LayoutContainer?
    var layoutItem: LayoutItem?
    var script: String?
    subscript(prop: AnimProp) -> Double {
        get { self[keyPath: prop.keyPath] }
        set { self[keyPath: prop.keyPath] = newValue }
    }
}
enum AnimProp: String, Codable, CaseIterable, Hashable, Sendable {
    case x, y, width, height, rotation, scaleX, scaleY, opacity, strokeWidth, radius, blur, skewX, pivotX, pivotY
    var keyPath: WritableKeyPath<Layer, Double> {
        switch self {
        case .x: \.x
        case .y: \.y
        case .width: \.width
        case .height: \.height
        case .rotation: \.rotation
        case .scaleX: \.scaleX
        case .scaleY: \.scaleY
        case .opacity: \.opacity
        case .strokeWidth: \.strokeWidth
        case .radius: \.radius
        case .blur: \.blur
        case .skewX: \.skewX
        case .pivotX: \.pivotX
        case .pivotY: \.pivotY
        }
    }
    var label: String {
        switch self {
        case .x: "Position X"
        case .y: "Position Y"
        case .scaleX: "Scale X"
        case .scaleY: "Scale Y"
        case .strokeWidth: "Stroke width"
        case .skewX: "Skew X"
        case .pivotX: "Origin X"
        case .pivotY: "Origin Y"
        default: rawValue.capitalized
        }
    }
}
enum Easing: Codable, Hashable, Sendable {
    case linear, hold, ease, easeIn, easeOut, easeInOut, cubic(Double, Double, Double, Double)
}
struct Keyframe: Identifiable, Codable, Hashable, Sendable {
    var id: ID = uid()
    var frame: Int
    var value: Double
    var easing: Easing = .easeInOut
}
struct Track: Identifiable, Codable, Hashable, Sendable {
    var id: ID = uid()
    var layerId: ID
    var prop: AnimProp
    var keys: [Keyframe]
}
struct Clip: Identifiable, Codable, Hashable, Sendable {
    enum Loop: String, Codable, CaseIterable { case loop, once, pingpong }
    var id: ID = uid()
    var name: String
    var fps: Int = 60
    var duration: Int = 120
    var loop: Loop = .loop
    var tracks: [Track] = []
}
struct Artboard: Identifiable, Codable, Hashable, Sendable {
    var id: ID = uid()
    var name: String = "Artboard 1"
    var width: Double = 960
    var height: Double = 600
    var background: String = "#FFFFFF"
    var layers: [Layer] = []
    var clips: [Clip] = [Clip(name: "Timeline 1")]
    var machine: MachineData = MachineData()
    var game: RunnerGame?
}
struct Project: Codable, Hashable, Sendable {
    var version: Int = 1
    var name: String = "Untitled"
    var boards: [Artboard] = [Artboard()]
}
