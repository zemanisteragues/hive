import CoreGraphics
import Foundation
import ImageIO
import Testing

@testable import Hive

enum TestFixture {
    static func url(_ path: String) throws -> URL {
        try #require(Bundle.module.resourceURL).appending(path: "Fixtures").appending(path: path)
    }
    static func project(_ name: String) throws -> Project {
        try ProjectArchive.decode(Data(contentsOf: url("Projects/\(name).hivepack")))
    }
}

struct GoldenFrames {
    private func pixels(_ image: CGImage) throws -> [UInt8] {
        let width = image.width, height = image.height
        let surface = try context(width, height)
        surface.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        let base = try #require(surface.data?.assumingMemoryBound(to: UInt8.self))
        return Array(UnsafeBufferPointer(start: base, count: width * height * 4))
    }

    private func context(_ width: Int, _ height: Int) throws -> CGContext {
        let color = try #require(CGColorSpace(name: CGColorSpace.sRGB))
        return try #require(
            CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8,
                bytesPerRow: width * 4, space: color, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
    }

    @Test(arguments: [
        "Pip-0", "Pip-29", "Pip-69", "Kite-0", "Kite-15", "Kite-58", "Chase-0", "Chase-47", "Chase-85",
    ])
    func renderedRGBA(_ reference: String) throws {
        let parts = reference.split(separator: "-")
        let board = try TestFixture.project(String(parts[0])).boards[0]
        let frame = try #require(Double(parts[1]))
        let file = try TestFixture.url("Frames/\(reference).png")
        let source = try #require(CGImageSourceCreateWithURL(file as CFURL, nil))
        let expected = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
        let width = 320, height = Int((Double(width) * board.height / board.width).rounded())
        try #require(expected.width == width && expected.height == height)
        let layers = PoseSampler().pose(board, clip: board.clips[0], frame: frame)
        let scene = Scene(layers, board: board)
        let renderer = Renderer()
        let baseline = try pixels(expected)
        for pass in 1...3 {
            let surface = try context(width, height)
            surface.translateBy(x: 0, y: CGFloat(height))
            surface.scaleBy(x: Double(width) / board.width, y: Double(-height) / board.height)
            renderer.draw(surface, board: board, scene: scene)
            let actual = try #require(surface.makeImage())
            try compare(actual, to: baseline, reference: "\(reference)-pass-\(pass)")
        }
    }

    private func compare(_ actual: CGImage, to baseline: [UInt8], reference: String) throws {
        let width = actual.width, height = actual.height
        let result = try pixels(actual)
        var mismatches = 0, peak = 0
        for i in stride(from: 0, to: baseline.count, by: 4) {
            var deviation = 0
            for channel in i..<(i + 4) {
                deviation = max(deviation, abs(Int(baseline[channel]) - Int(result[channel])))
            }
            peak = max(peak, deviation)
            if deviation > 3 { mismatches += 1 }
        }
        // Allow tiny color-conversion and anti-alias differences at a few edges.
        // Never replace the checked-in baseline in the test process.
        if mismatches > width * height / 2000 || peak > 24 {
            let data = NSMutableData()
            let dest = try #require(CGImageDestinationCreateWithData(data, "public.png" as CFString, 1, nil))
            CGImageDestinationAddImage(dest, actual, nil)
            if CGImageDestinationFinalize(dest) {
                Attachment.record(data as Data, named: "\(reference)-actual.png")
            }
            Issue.record("\(reference) differs at \(mismatches) pixels, maximum channel error \(peak)")
        }
    }
}
