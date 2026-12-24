#if os(macOS)
import Foundation

typealias SVGAttributes = [String: String]

final class SVGElement {
    let tag: String
    let attributes: SVGAttributes
    var children: [SVGElement] = []
    var text = ""

    init(tag: String, attributes: SVGAttributes) {
        self.tag = String(tag.split(separator: ":").last ?? "")
        self.attributes = attributes
    }

    subscript(key: String) -> String? { attributes[key] }

    var href: String? { self["href"] ?? self["xlink:href"] }

    var name: String {
        self["inkscape:label"] ?? self["data-name"] ?? self["id"] ?? children.first(where: { $0.tag == "title" })?
            .text ?? tag.capitalized
    }
}

/// An inert tree. SVG is never handed to a browser, and only fragment identifiers
/// can be dereferenced. The importer interprets a subset of presentation attributes.
final class SVGDocument: NSObject, XMLParserDelegate {
    enum ImportError: LocalizedError {
        case invalid, empty, tooComplex

        var errorDescription: String? {
            switch self {
            case .invalid: "This file does not contain a valid SVG document."
            case .empty: "The SVG has no supported shapes, text, or embedded images."
            case .tooComplex: "The SVG contains too many nested or repeated objects to import."
            }
        }
    }

    private var root: SVGElement?
    private var stack: [SVGElement] = []
    private var identifiers: [String: SVGElement] = [:]
    private var rules: [CSSRule] = []

    func read(_ data: Data) throws -> SVGElement {
        let parser = XMLParser(data: data)
        parser.shouldResolveExternalEntities = false
        parser.externalEntityResolvingPolicy = .never
        parser.delegate = self
        guard parser.parse(), let root, root.tag == "svg" else { throw ImportError.invalid }
        rules.sort { $0.specificity < $1.specificity }
        return root
    }

    func parser(
        _ parser: XMLParser, didStartElement elementName: String,
        namespaceURI: String?, qualifiedName qName: String?,
        attributes attributeDict: [String: String]
    ) {
        let element = SVGElement(tag: elementName, attributes: attributeDict)
        if let parent = stack.last { parent.children.append(element) } else { root = element }
        if let id = element["id"] { identifiers[id] = element }
        stack.append(element)
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        stack.last?.text += string
    }

    func parser(_ parser: XMLParser, foundCDATA CDATABlock: Data) {
        stack.last?.text += String(decoding: CDATABlock, as: UTF8.self)
    }

    func parser(
        _ parser: XMLParser, didEndElement elementName: String,
        namespaceURI: String?, qualifiedName qName: String?
    ) {
        guard let node = stack.popLast() else { return }
        if node.tag == "tspan" { stack.last?.text += node.text }
        if node.tag == "style" {
            let css = node.text.replacingOccurrences(
                of: #"(?s)/\*.*?\*/"#,
                with: "", options: .regularExpression)
            for block in css.split(separator: "}") {
                let pair = block.split(separator: "{", maxSplits: 1)
                guard pair.count == 2 else { continue }
                let declarations = Self.declarations(String(pair[1]))
                for raw in pair[0].split(separator: ",") {
                    let selector = raw.trimmingCharacters(in: .whitespacesAndNewlines)
                    rules.append(CSSRule(selector: selector, style: declarations))
                }
            }
        }
    }

    func resolve(_ href: String?) -> SVGElement? {
        guard let href, href.first == "#" else { return nil }
        return identifiers[String(href.dropFirst())]
    }

    private struct CSSRule {
        let selector: String
        let style: SVGAttributes
        var specificity: Int { selector.hasPrefix("#") ? 100 : selector.contains(".") ? 10 : 1 }

        func matches(_ node: SVGElement) -> Bool {
            if selector.first == "#" { return node["id"] == String(selector.dropFirst()) }
            let keys = selector.split(separator: ".", omittingEmptySubsequences: false)
            guard let first = keys.first, first == "*" || first == "" || first == node.tag else {
                return false
            }
            let classes = (node["class"] ?? "").split(whereSeparator: \.isWhitespace)
            return keys.dropFirst().allSatisfy { classes.contains($0) }
        }
    }

    private static func declarations(_ style: String) -> SVGAttributes {
        var result = SVGAttributes()
        for entry in style.split(separator: ";") {
            let parts = entry.split(separator: ":", maxSplits: 1)
            guard parts.count == 2 else { continue }
            let key = parts[0].trimmingCharacters(in: .whitespacesAndNewlines)
            let value = parts[1].replacingOccurrences(of: "!important", with: "")
            result[key] = value.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return result
    }

    private static let inherited = Set([
        "fill", "fill-rule", "fill-opacity", "stroke", "stroke-width", "stroke-opacity",
        "stroke-linecap", "stroke-linejoin", "color", "visibility", "font-size",
        "font-weight", "font-family", "text-anchor", "dominant-baseline",
    ])

    func style(_ node: SVGElement, parent: SVGAttributes = [:]) -> SVGAttributes {
        var result = parent.filter { Self.inherited.contains($0.key) }
        for (key, value) in node.attributes where value != "inherit" { result[key] = value }
        for rule in rules where rule.matches(node) { result.merge(rule.style) { _, new in new } }
        if let style = node["style"] { result.merge(Self.declarations(style)) { _, new in new } }
        return result
    }
}

func svgLength(_ text: String?, _ fallback: CGFloat = 0, relativeTo size: CGFloat = 1) -> CGFloat {
    guard let text else { return fallback }
    var input = SVGNumbers(text)
    guard let value = input.number() else { return fallback }
    let unit = text.trimmingCharacters(in: .whitespacesAndNewlines).suffix(2)
    if unit.last == "%" { return value * size / 100 }
    let factor: CGFloat =
        switch unit {
        case "in": 96
        case "cm": 96 / 2.54
        case "mm": 96 / 25.4
        case "pt": 96 / 72
        case "pc": 16
        default: 1
        }
    return value * factor
}

func svgAlpha(_ text: String?) -> CGFloat { min(1, max(0, svgLength(text, 1))) }

enum SVGColor {
    private static let names: [String: String] = [
        "black": "000000", "silver": "C0C0C0", "gray": "808080", "grey": "808080",
        "white": "FFFFFF", "maroon": "800000", "red": "FF0000", "purple": "800080",
        "fuchsia": "FF00FF", "magenta": "FF00FF", "green": "008000", "lime": "00FF00",
        "olive": "808000", "yellow": "FFFF00", "navy": "000080", "blue": "0000FF",
        "teal": "008080", "cyan": "00FFFF", "aqua": "00FFFF", "orange": "FFA500",
        "pink": "FFC0CB", "brown": "A52A2A", "gold": "FFD700", "violet": "EE82EE",
        "lightblue": "ADD8E6", "indigo": "4B0082", "coral": "FF7F50", "tomato": "FF6347",
        "rebeccapurple": "663399", "royalblue": "4169E1", "hotpink": "FF69B4",
        "skyblue": "87CEEB", "lightgray": "D3D3D3", "lightgrey": "D3D3D3",
        "darkgray": "A9A9A9", "darkgrey": "A9A9A9", "transparent": "00000000",
    ]

    static func parse(_ source: String?, style: SVGAttributes, alpha: CGFloat = 1) -> String {
        let text = (source ?? "black").lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        if text == "none" { return "none" }
        if text == "currentcolor" {
            return parse(style["color"], style: [:], alpha: alpha)
        }
        var rgb = "000000"
        var opacity = alpha
        func byte(_ n: CGFloat) -> String {
            String(format: "%02X", Int(min(255, max(0, n.rounded()))))
        }
        if text.hasPrefix("rgb") || text.hasPrefix("hsl") {
            let parts = text.drop(while: { $0 != "(" }).split {
                $0.isWhitespace || "(),/".contains($0)
            }.map(String.init)
            if parts.count >= 3 {
                if text.hasPrefix("rgb") {
                    rgb = parts.prefix(3).map { byte(svgLength($0, relativeTo: 255)) }.joined()
                } else {
                    let hue = svgLength(parts[0]).truncatingRemainder(dividingBy: 360) / 30
                    let saturation = svgAlpha(parts[1]), lightness = svgAlpha(parts[2])
                    let chroma = saturation * min(lightness, 1 - lightness)
                    rgb = [0, 8, 4].map { channel in
                        let t = (CGFloat(channel) + hue + 12).truncatingRemainder(dividingBy: 12)
                        return byte(255 * (lightness - chroma * max(-1, min(t - 3, 9 - t, 1))))
                    }.joined()
                }
                if parts.count >= 4 { opacity *= svgAlpha(parts[3]) }
            }
        } else {
            var hex = names[text] ?? String(text.dropFirst())
            if hex.count == 3 || hex.count == 4 { hex = hex.map { "\($0)\($0)" }.joined() }
            if (hex.count == 6 || hex.count == 8) && hex.allSatisfy(\.isHexDigit) {
                rgb = String(hex.prefix(6)).uppercased()
                if hex.count == 8, let a = Int(hex.suffix(2), radix: 16) {
                    opacity *= CGFloat(a) / 255
                }
            }
        }
        return "#" + rgb + (opacity < 1 ? byte(opacity * 255) : "")
    }
}
#endif
