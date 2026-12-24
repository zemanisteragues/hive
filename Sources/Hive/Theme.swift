#if os(macOS)
import SwiftUI

extension NSColor {
    convenience init(hex: String) {
        let s = hex.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        let n = UInt64(s, radix: 16) ?? 0
        let rgb = s.count == 8 ? n >> 8 : n
        self.init(
            srgbRed: CGFloat((rgb >> 16) & 255) / 255,
            green: CGFloat((rgb >> 8) & 255) / 255, blue: CGFloat(rgb & 255) / 255,
            alpha: hex == "none" ? 0 : s.count == 8 ? CGFloat(n & 255) / 255 : 1)
    }
}
extension Color {
    init(hex: String) { self.init(nsColor: NSColor(hex: hex)) }
    var hexString: String {
        let c = NSColor(self).usingColorSpace(.sRGB) ?? .white
        return String(
            format: "#%02X%02X%02X", Int(round(c.redComponent * 255)),
            Int(round(c.greenComponent * 255)), Int(round(c.blueComponent * 255)))
    }
}
enum UI {
    static let panel = Color(hex: "1C1C20")
    static let header = Color(hex: "202024")
    static let stage = Color(hex: "141416")
    static let field = Color(hex: "28282E")
    static let line = Color(hex: "303036")
    static let accent = Color(hex: "A78BFA")
    static let text = Color(hex: "E4E4E9")
    static let muted = Color(hex: "9999A5")
    static let selected = Color(hex: "39314E")
    static let left = 230.0
    static let right = 250.0
}
#endif
