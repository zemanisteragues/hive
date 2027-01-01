#if os(macOS)
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

enum RasterExport {
    static func png(_ board: Artboard, layers: [Layer], to url: URL) throws {
        let surface = try Surface(board)
        try write(to: url) { path in
            guard
                let destination = CGImageDestinationCreateWithURL(
                    path as CFURL,
                    UTType.png.identifier as CFString, 1, nil)
            else { throw Failure.write }
            let image = try surface.render(layers)
            CGImageDestinationAddImage(destination, image, nil)
            guard CGImageDestinationFinalize(destination) else { throw Failure.write }
        }
    }

    static func png(_ image: CGImage, to url: URL) throws {
        try write(to: url) { path in
            guard
                let destination = CGImageDestinationCreateWithURL(
                    path as CFURL,
                    UTType.png.identifier as CFString, 1, nil)
            else { throw Failure.write }
            CGImageDestinationAddImage(destination, image, nil)
            guard CGImageDestinationFinalize(destination) else { throw Failure.write }
        }
    }

    /// Render chosen frames of a timeline at `scale` times the artboard size.
    /// Each image is handed over before the next pose is sampled.
    static func frames(
        _ board: Artboard, clip: Clip, at frames: [Double], scale: Double = 1,
        each: (Double, CGImage) throws -> Void
    ) throws {
        let surface = try Surface(board, scale: scale)
        var engine = AnimationEngine(layers: board.layers, clip: clip, inputs: board.machine.inputs)
        var layers = board.layers
        for frame in frames {
            try autoreleasepool {
                engine.apply(frame: frame, to: &layers)
                try each(frame, surface.render(layers))
            }
        }
    }

    static func gif(_ board: Artboard, clip: Clip, to url: URL) throws {
        guard (1...240).contains(clip.fps), (1...1_000_000).contains(clip.duration) else { throw Failure.timing }
        let surface = try Surface(board)
        let seconds = Double(clip.duration) / Double(clip.fps)
        // GIF time is measured in hundredths of a second. 25 fps divides evenly.
        let steps = max(1, Int((seconds * Double(min(clip.fps, 25))).rounded()))
        let count = clip.loop == .pingpong ? steps * 2 : steps
        let stepDuration = seconds / Double(steps)
        var engine = AnimationEngine(layers: board.layers, clip: clip, inputs: board.machine.inputs)
        var layers = board.layers
        try write(to: url) { path in
            guard FileManager.default.createFile(atPath: path.path, contents: nil) else { throw Failure.write }
            let file = try FileHandle(forWritingTo: path)
            defer { try? file.close() }
            for i in 0..<count {
                try Task.checkCancellation()
                try autoreleasepool {
                    // Loop and ping-pong omit duplicate seam poses. One-shot clips end on the final key.
                    let phase =
                        clip.loop == .once
                        ? (steps == 1 ? 1 : Double(i) / Double(steps - 1))
                        : Double(i <= steps ? i : count - i) / Double(steps)
                    engine.apply(frame: phase * Double(clip.duration), to: &layers)
                    let image = try surface.render(layers)
                    let start = (Double(i) * stepDuration * 100).rounded()
                    let end = (Double(i + 1) * stepDuration * 100).rounded()
                    let delay = max(2, end - start) / 100
                    try appendFrame(image, delay: delay, first: i == 0, loop: clip.loop != .once, file: file)
                }
            }
            try file.write(contentsOf: Data([0x3B]))  // GIF trailer
            try file.synchronize()
        }
    }

    /// A multi-image Image I/O destination retains every bitmap until finalization.
    /// Encode individual frames instead, then stream their GIF89a records with a
    /// local color table per frame. Image I/O handles quantization and compression.
    private static func appendFrame(
        _ image: CGImage, delay: Double, first: Bool,
        loop: Bool, file: FileHandle
    ) throws {
        let buffer = NSMutableData()
        guard
            let encoder = CGImageDestinationCreateWithData(
                buffer as CFMutableData,
                UTType.gif.identifier as CFString, 1, nil)
        else { throw Failure.write }
        let properties = [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFDelayTime: delay]]
        CGImageDestinationAddImage(encoder, image, properties as CFDictionary)
        guard CGImageDestinationFinalize(encoder) else { throw Failure.write }
        let data = buffer as Data
        guard data.count >= 24, data.starts(with: "GIF".utf8), data.last == 0x3B else { throw Failure.write }
        let paletteFlags = data[10]
        let paletteBytes = paletteFlags & 0x80 == 0 ? 0 : 3 << (1 + Int(paletteFlags & 7))
        let start = 13 + paletteBytes
        guard start < data.count else { throw Failure.write }
        if first {
            var header = Data("GIF89a".utf8)
            header.append(data[6..<start])
            if loop {
                header.append(contentsOf: [0x21, 0xFF, 11])
                header.append(contentsOf: "NETSCAPE2.0".utf8)
                header.append(contentsOf: [3, 1, 0, 0, 0])
            }
            try file.write(contentsOf: header)
            try file.write(contentsOf: data[start..<(data.count - 1)])
            return
        }
        // Skip extension records, including the frame delay and transparency block.
        var descriptor = start
        while descriptor + 2 < data.count, data[descriptor] == 0x21 {
            descriptor += 2
            while descriptor < data.count {
                let bytes = Int(data[descriptor])
                descriptor += bytes + 1
                if bytes == 0 { break }
            }
        }
        let flags = descriptor + 9
        guard flags + 1 < data.count, data[descriptor] == 0x2C else { throw Failure.write }
        if data[flags] & 0x80 == 0 {
            guard paletteBytes > 0 else { throw Failure.write }
            var record = Data(data[start..<flags])
            record.append(0x80 | (data[flags] & 0x40) | (paletteFlags & 7))
            record.append(data[13..<start])
            try file.write(contentsOf: record)
            try file.write(contentsOf: data[(flags + 1)..<(data.count - 1)])
        } else {
            try file.write(contentsOf: data[start..<(data.count - 1)])
        }
    }

    /// Stage next to the chosen file so a cancelled or failed encode leaves the old file intact.
    private static func write(to url: URL, encode: (URL) throws -> Void) throws {
        let files = FileManager.default
        let temporary = url.deletingLastPathComponent().appendingPathComponent(".\(UUID().uuidString).tmp")
        defer { try? files.removeItem(at: temporary) }
        try Task.checkCancellation()
        try encode(temporary)
        try Task.checkCancellation()
        if files.fileExists(atPath: url.path) {
            _ = try files.replaceItemAt(url, withItemAt: temporary)
        } else {
            try files.moveItem(at: temporary, to: url)
        }
    }

    /// One bitmap and renderer per export. Submit each image to Image I/O before sampling the next pose.
    private struct Surface {
        let board: Artboard
        let context: CGContext
        let renderer = Renderer()

        init(_ board: Artboard, scale: Double = 1) throws {
            self.board = board
            let width = (board.width * scale).rounded(.up)
            let height = (board.height * scale).rounded(.up)
            // At 4 bytes per pixel, keep the drawing buffer below 256 MiB.
            guard board.width > 0, board.height > 0, width >= 1, height >= 1, width <= 65_535, height <= 65_535,
                width * height <= 67_108_864
            else { throw Failure.size }
            guard let space = CGColorSpace(name: CGColorSpace.sRGB),
                let bitmap = CGContext(
                    data: nil, width: Int(width), height: Int(height),
                    bitsPerComponent: 8, bytesPerRow: 0, space: space,
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            else { throw Failure.memory }
            context = bitmap
            bitmap.translateBy(x: 0, y: height)
            bitmap.scaleBy(x: width / board.width, y: -height / board.height)
            bitmap.interpolationQuality = .high
        }

        func render(_ layers: [Layer]) throws -> CGImage {
            context.clear(CGRect(x: 0, y: 0, width: board.width, height: board.height))
            renderer.draw(context, board: board, scene: Scene(layers, board: board))
            guard let image = context.makeImage() else { throw Failure.memory }
            return image
        }
    }

    private enum Failure: LocalizedError {
        case size, timing, memory, write
        var errorDescription: String? {
            switch self {
            case .size: "Resize the artboard to at most 67 megapixels and 65,535 pixels per side before export."
            case .timing: "Check the animation duration and frame rate."
            case .memory: "There was not enough memory to render the artboard."
            case .write: "The image could not be written. Check disk space and folder permissions."
            }
        }
    }
}
#endif
