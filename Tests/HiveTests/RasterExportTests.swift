import CoreGraphics
import Foundation
import ImageIO
import Testing

@testable import Hive

private func samplePixel(_ image: CGImage, x: Int, y: Int) throws -> [UInt8] {
    let crop = try #require(image.cropping(to: CGRect(x: x, y: y, width: 1, height: 1)))
    let context = try #require(
        CGContext(
            data: nil, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
    context.draw(crop, in: CGRect(x: 0, y: 0, width: 1, height: 1))
    let bytes = try #require(context.data?.assumingMemoryBound(to: UInt8.self))
    return Array(UnsafeBufferPointer(start: bytes, count: 4))
}

private func temporaryImage(_ ext: String) -> URL {
    FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).appendingPathExtension(ext)
}

@Test func pngUsesSuppliedPoseAndTopLeftOrigin() throws {
    let url = temporaryImage("png")
    defer { try? FileManager.default.removeItem(at: url) }
    let board = Artboard(width: 40, height: 24, background: "none")
    let marker = Layer(name: "Marker", type: .rect, x: 8, y: 5, width: 6, height: 6, fill: "#FF0000")
    try Data("old data".utf8).write(to: url)
    try RasterExport.png(board, layers: [marker], to: url)
    let source = try #require(CGImageSourceCreateWithURL(url as CFURL, nil))
    let image = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
    #expect(image.width == 40 && image.height == 24)
    let pixel = try samplePixel(image, x: 8, y: 5)
    #expect(pixel[0] > 240 && pixel[1] < 20 && pixel[3] == 255)
    let opposite = try samplePixel(image, x: 8, y: 19)
    #expect(opposite[3] == 0)
}

@Test(arguments: [Clip.Loop.once, .loop, .pingpong])
func gifSamplingTimingAndPlayback(_ mode: Clip.Loop) throws {
    let url = temporaryImage("gif")
    defer { try? FileManager.default.removeItem(at: url) }
    let marker = Layer(name: "Marker", type: .rect, x: 4, y: 8, width: 4, height: 4, fill: "#FF0000")
    let track = Track(
        layerId: marker.id, prop: .x,
        keys: [
            Keyframe(frame: 0, value: 4, easing: .linear),
            Keyframe(frame: 8, value: 28),
        ])
    let clip = Clip(name: "Move", fps: 50, duration: 8, loop: mode, tracks: [track])
    let board = Artboard(width: 32, height: 16, background: "#000000", layers: [marker], clips: [clip])
    try RasterExport.gif(board, clip: clip, to: url)
    let source = try #require(CGImageSourceCreateWithURL(url as CFURL, nil))
    let count = CGImageSourceGetCount(source)
    #expect(count == (mode == .pingpong ? 8 : 4))
    let metadata = try #require(CGImageSourceCopyProperties(source, nil) as? [String: Any])
    let settings = metadata[kCGImagePropertyGIFDictionary as String] as? [String: Any]
    let loops = settings?[kCGImagePropertyGIFLoopCount as String] as? Int
    #expect(mode == .once ? (loops ?? 1) == 1 : loops == 0)
    for i in 0..<count {
        let info = try #require(CGImageSourceCopyPropertiesAtIndex(source, i, nil) as? [String: Any])
        let gif = try #require(info[kCGImagePropertyGIFDictionary as String] as? [String: Any])
        let delay = try #require(gif[kCGImagePropertyGIFDelayTime as String] as? Double)
        #expect(abs(delay - 0.04) < 0.001)
        let bitmap = try #require(CGImageSourceCreateImageAtIndex(source, i, nil))
        let x = 4 + (mode == .once ? 8 * i : 6 * min(i, 8 - i))
        let pixel = try samplePixel(bitmap, x: x, y: 8)
        #expect(pixel[0] > 225 && pixel[1] < 25)
        if i > 0 {
            let start = try samplePixel(bitmap, x: 4, y: 8)
            #expect(start[0] < 25)
        }
    }
}

@Test func rasterExportFailsBeforeReplacingExistingFileOnInvalidSize() throws {
    let url = temporaryImage("png")
    defer { try? FileManager.default.removeItem(at: url) }
    let original = Data("untouched".utf8)
    try original.write(to: url)
    #expect(throws: (any Error).self) {
        try RasterExport.png(Artboard(width: 1_000_000, height: 1_000_000), layers: [], to: url)
    }
    let restored = try Data(contentsOf: url)
    #expect(restored == original)
}
