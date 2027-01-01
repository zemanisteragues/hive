#if os(macOS)
import CoreGraphics
import CoreText
import Foundation

/// The headless commands behind `./hive render` and `./hive lint`. Both read a
/// .hive or .hivepack file and never open a window.
package enum HiveCommandLine {
    package static let commands: Set<String> = ["render", "lint"]

    private struct Failure: LocalizedError {
        let message: String
        let usage: Bool
        var errorDescription: String? { message }
    }

    /// Runs one command and returns the process exit status: 0 for success,
    /// 1 for a failed check or render and 2 for a mistake in the arguments.
    package static func run(_ arguments: [String]) -> Int32 {
        var output = ""
        let status = run(arguments, output: &output)
        if !output.isEmpty {
            let stream = status == 0 || arguments.first == "lint" ? FileHandle.standardOutput : .standardError
            stream.write(Data(output.utf8))
        }
        return status
    }

    static func run(_ arguments: [String], output: inout String) -> Int32 {
        do {
            switch arguments.first {
            case "render": output = try render(Array(arguments.dropFirst()))
            case "lint":
                let report = try lint(Array(arguments.dropFirst()))
                output = report.text
                return report.failed ? 1 : 0
            default: throw Failure(message: "Choose render or lint.", usage: true)
            }
            return 0
        } catch let failure as Failure {
            output = "Hive — \(failure.message)\n"
            return failure.usage ? 2 : 1
        } catch {
            output = "Hive — \(error.localizedDescription)\n"
            return 1
        }
    }

    // MARK: Arguments

    private static func parse(
        _ arguments: [String], values: Set<String>, switches: Set<String> = []
    ) throws -> (file: URL, options: [String: String]) {
        var options: [String: String] = [:]
        var files: [String] = []
        var index = 0
        while index < arguments.count {
            let word = arguments[index]
            index += 1
            if switches.contains(word) {
                options[word] = ""
            } else if values.contains(word) {
                guard index < arguments.count else {
                    throw Failure(message: "\(word) needs a value.", usage: true)
                }
                options[word] = arguments[index]
                index += 1
            } else if word.hasPrefix("--") {
                let known = (values.union(switches)).sorted().joined(separator: ", ")
                throw Failure(message: "Unknown option \(word). Options: \(known).", usage: true)
            } else {
                files.append(word)
            }
        }
        guard files.count == 1 else {
            throw Failure(message: "Name one .hive or .hivepack file.", usage: true)
        }
        return (URL(fileURLWithPath: files[0]), options)
    }

    private static func whole(_ options: [String: String], _ name: String, in range: ClosedRange<Int>) throws
        -> Int?
    {
        guard let text = options[name] else { return nil }
        guard let value = Int(text), range.contains(value) else {
            throw Failure(
                message: "\(name) \(text) must be a whole number from \(range.lowerBound) to \(range.upperBound).",
                usage: true)
        }
        return value
    }

    private static func read(_ file: URL) throws -> Data {
        do {
            return try DocumentStore.read(file, limit: ProjectArchive.maximumFileSize)
        } catch {
            throw Failure(message: "Could not read \(file.path). \(error.localizedDescription)", usage: false)
        }
    }

    // MARK: Lint

    static func lint(_ arguments: [String]) throws -> (text: String, failed: Bool) {
        let (file, options) = try parse(arguments, values: [], switches: ["--strict"])
        let data = try read(file)
        let project: Project
        do {
            project = try JSONDecoder().decode(Project.self, from: ProjectArchive.json(data))
        } catch let error as DecodingError {
            return ("\(file.lastPathComponent)\nerror    \(describe(error))\n1 error\n", true)
        } catch {
            return ("\(file.lastPathComponent)\nerror    \(error.localizedDescription)\n1 error\n", true)
        }
        let found = ProjectLint.findings(in: project, bytes: data.count)
        let errors = found.filter { $0.severity == .error }.count
        let warnings = found.filter { $0.severity == .warning }.count
        var lines = ["\(file.lastPathComponent) · \(project.name)"]
        for board in project.boards { lines += summary(board) }
        lines += found.map(\.line)
        let notes = found.count - errors - warnings
        var totals = [
            "\(errors) error\(errors == 1 ? "" : "s")", "\(warnings) warning\(warnings == 1 ? "" : "s")",
        ]
        if notes > 0 { totals.append("\(notes) note\(notes == 1 ? "" : "s")") }
        lines.append(totals.joined(separator: ", "))
        return (lines.joined(separator: "\n") + "\n", errors > 0 || (options["--strict"] != nil && warnings > 0))
    }

    private static func summary(_ board: Artboard) -> [String] {
        let size = "\(ProjectLint.number(board.width)) × \(ProjectLint.number(board.height))"
        return ["\(board.name) · \(size) · \(board.layers.count) layer\(board.layers.count == 1 ? "" : "s")"]
            + board.clips.map {
                "  \(timing($0)) · \($0.tracks.count) tracks · \(keys($0)) keys · \($0.loop.rawValue)"
            }
    }

    private static func timing(_ clip: Clip) -> String {
        let seconds = String(format: "%.2f", Double(clip.duration) / Double(max(1, clip.fps)))
        return "\(clip.name) · \(clip.duration) frames at \(clip.fps) fps (\(seconds) s)"
    }

    private static func keys(_ clip: Clip) -> Int { clip.tracks.reduce(0) { $0 + $1.keys.count } }

    /// Turns a JSON decoding error into the field it happened at.
    private static func describe(_ error: DecodingError) -> String {
        func place(_ path: [any CodingKey]) -> String {
            let text = path.reduce(into: "") { result, key in
                if let index = key.intValue {
                    result += "[\(index)]"
                } else {
                    result += (result.isEmpty ? "" : ".") + key.stringValue
                }
            }
            return text.isEmpty ? "the project" : text
        }
        switch error {
        case .keyNotFound(let key, let context):
            return "\(place(context.codingPath)): the required field “\(key.stringValue)” is missing."
        case .typeMismatch(let type, let context):
            return "\(place(context.codingPath)): expected \(kind(type)). \(context.debugDescription)"
        case .valueNotFound(let type, let context):
            return "\(place(context.codingPath)): expected \(kind(type)) but found null."
        case .dataCorrupted(let context):
            let detail =
                context.codingPath.isEmpty ? "The file is not valid project JSON." : context.debugDescription
            return "\(place(context.codingPath)): \(detail)"
        @unknown default:
            return error.localizedDescription
        }
    }

    private static func kind(_ type: Any.Type) -> String {
        switch type {
        case is String.Type: "text"
        case is Bool.Type: "true or false"
        case is Double.Type, is Int.Type: "a number"
        default: "a value of type \(type)"
        }
    }

    // MARK: Render

    static func render(_ arguments: [String]) throws -> String {
        let (file, options) = try parse(
            arguments,
            values: [
                "--artboard", "--timeline", "--frames", "--every", "--count", "--width", "--columns", "--out",
            ])
        let project: Project
        do {
            project = try ProjectArchive.decode(try read(file))
        } catch let failure as Failure {
            throw failure
        } catch {
            let detail = (error as? LocalizedError)?.errorDescription ?? "The file is not a valid Hive project."
            throw Failure(
                message: "\(detail) Run ./hive lint \(file.lastPathComponent) for details.", usage: false)
        }
        let board = try pick(project.boards, options["--artboard"], "artboard", \.name)
        let clip = try pick(board.clips, options["--timeline"], "timeline", \.name)
        let frames = try chosenFrames(options, clip: clip)
        let columns = try whole(options, "--columns", in: 1...24) ?? min(4, frames.count)
        let stem = file.deletingPathExtension().lastPathComponent
        let out = URL(fileURLWithPath: options["--out"] ?? "\(stem)-sheet.png")
        let single = out.pathExtension.lowercased() == "png"
        // A lone frame is written as it is. Several frames share a contact sheet.
        let sheet = single && frames.count > 1
        let width =
            try whole(options, "--width", in: 16...16_384)
            ?? (sheet ? min(480, Int(board.width.rounded(.up))) : nil)
        let scale = width.map { Double($0) / board.width } ?? 1
        var lines = [
            "\(project.name) · \(board.name) \(ProjectLint.number(board.width)) × \(ProjectLint.number(board.height)) · \(timing(clip))"
        ]
        var cells: [(label: String, image: CGImage)] = []
        if !single { try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true) }
        do {
            try RasterExport.frames(board, clip: clip, at: frames.map(Double.init), scale: scale) { frame, image in
                let number = Int(frame)
                if sheet {
                    let seconds = String(format: "%.2f", frame / Double(clip.fps))
                    cells.append(("frame \(number) · \(seconds) s", image))
                } else {
                    let name = String(format: "%@-%0\(String(clip.duration).count)d.png", stem, number)
                    let target = single ? out : out.appendingPathComponent(name)
                    try RasterExport.png(image, to: target)
                    lines.append("Wrote \(target.path) · frame \(number) · \(image.width) × \(image.height)")
                }
            }
            if sheet {
                let image = try contactSheet(cells, columns: columns)
                try RasterExport.png(image, to: out)
                lines.append(
                    "Wrote \(out.path) · \(frames.count) frames (\(frames.map(String.init).joined(separator: ", "))) · \(image.width) × \(image.height)"
                )
            }
        } catch let failure as Failure {
            throw failure
        } catch {
            throw Failure(
                message: "Could not render \(file.lastPathComponent). \(error.localizedDescription)", usage: false)
        }
        return lines.joined(separator: "\n") + "\n"
    }

    private static func pick<T>(_ items: [T], _ name: String?, _ kind: String, _ label: KeyPath<T, String>) throws
        -> T
    {
        guard let name else { return items[0] }
        if let match = items.first(where: { $0[keyPath: label] == name }) { return match }
        let known = items.map { "“\($0[keyPath: label])”" }.joined(separator: ", ")
        throw Failure(message: "There is no \(kind) named “\(name)”. Choose from \(known).", usage: true)
    }

    private static func chosenFrames(_ options: [String: String], clip: Clip) throws -> [Int] {
        guard [options["--frames"], options["--every"], options["--count"]].compactMap({ $0 }).count <= 1 else {
            throw Failure(message: "Use only one of --frames, --every and --count.", usage: true)
        }
        if let list = options["--frames"] {
            let frames = try list.split(separator: ",").map { item -> Int in
                guard let frame = Int(item.trimmingCharacters(in: .whitespaces)),
                    (0...clip.duration).contains(frame)
                else {
                    throw Failure(
                        message:
                            "Frame “\(item)” is outside “\(clip.name)”, which runs from 0 to \(clip.duration).",
                        usage: true)
                }
                return frame
            }
            guard !frames.isEmpty, frames.count <= 400 else {
                throw Failure(message: "List 1 to 400 frames, for example --frames 0,60,120.", usage: true)
            }
            return frames
        }
        if let step = try whole(options, "--every", in: 1...1_000_000) {
            let frames = Array(stride(from: 0, through: clip.duration, by: step))
            guard frames.count <= 400 else {
                throw Failure(
                    message: "--every \(step) gives \(frames.count) frames. Choose 400 or fewer.", usage: true)
            }
            return frames
        }
        let count = try whole(options, "--count", in: 1...400) ?? 12
        guard count > 1 else { return [0] }
        var frames: [Int] = []
        for index in 0..<count {
            let frame = Int((Double(index) * Double(clip.duration) / Double(count - 1)).rounded())
            if frames.last != frame { frames.append(frame) }
        }
        return frames
    }

    /// Lays frames out in rows under a label, on a dark ground.
    private static func contactSheet(_ cells: [(label: String, image: CGImage)], columns: Int) throws -> CGImage {
        let width = cells[0].image.width
        let height = cells[0].image.height
        let gap = 8
        let label = 26
        let rows = (cells.count + columns - 1) / columns
        let sheetWidth = columns * width + (columns + 1) * gap
        let sheetHeight = rows * (height + label) + (rows + 1) * gap
        guard sheetWidth <= 32_768, sheetHeight <= 32_768, sheetWidth * sheetHeight <= 134_217_728,
            let space = CGColorSpace(name: CGColorSpace.sRGB),
            let context = CGContext(
                data: nil, width: sheetWidth, height: sheetHeight, bitsPerComponent: 8, bytesPerRow: 0,
                space: space,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else {
            throw Failure(
                message: "The contact sheet is too large. Use a smaller --width or fewer frames.", usage: false)
        }
        context.setFillColor(CGColor(srgbRed: 0.06, green: 0.07, blue: 0.09, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: sheetWidth, height: sheetHeight))
        let attributes: [NSAttributedString.Key: Any] = [
            NSAttributedString.Key(kCTFontAttributeName as String): CTFontCreateWithName(
                "Menlo-Regular" as CFString, 14, nil),
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): CGColor(
                srgbRed: 0.86, green: 0.89, blue: 0.93, alpha: 1),
        ]
        for (index, cell) in cells.enumerated() {
            let x = gap + (index % columns) * (width + gap)
            let top = gap + (index / columns) * (height + label + gap)
            context.draw(
                cell.image, in: CGRect(x: x, y: sheetHeight - top - label - height, width: width, height: height))
            context.textPosition = CGPoint(x: x + 2, y: sheetHeight - top - label + 8)
            CTLineDraw(
                CTLineCreateWithAttributedString(NSAttributedString(string: cell.label, attributes: attributes)),
                context)
        }
        guard let image = context.makeImage() else {
            throw Failure(message: "There was not enough memory for the contact sheet.", usage: false)
        }
        return image
    }
}
#endif
