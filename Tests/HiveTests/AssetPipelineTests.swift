import AVFoundation
import CoreGraphics
import CoreVideo
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers

@testable import Hive

/// Keep video encoders sequential while the rest of the test suite runs.
@Suite(.serialized)
struct AssetPipelineTests {
    private let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)

    // The top half is red, the bottom blue. Off-center samples distinguish
    // translation, orientation and RGB channel order even after lossy encoding.
    private func artwork(_ type: UTType) throws -> URL {
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let ext = try #require(type.preferredFilenameExtension)
        let file = root.appending(path: "Flag.\(ext)")
        if type == .svg {
            let svg = """
                <svg xmlns="http://www.w3.org/2000/svg" width="32" height="24" viewBox="0 0 16 12">
                    <g>
                        <rect width="16" height="6" fill="#ff0000"/>
                        <rect y="6" width="16" height="6" fill="#0000ff"/>
                    </g>
                </svg>
                """
            try Data(svg.utf8).write(to: file)
        } else {
            let context = try #require(
                CGContext(
                    data: nil, width: 32, height: 24, bitsPerComponent: 8, bytesPerRow: 128,
                    space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
                    bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
            context.setFillColor(red: 1, green: 0, blue: 0, alpha: 1)
            context.fill(CGRect(x: 0, y: 12, width: 32, height: 12))
            context.setFillColor(red: 0, green: 0, blue: 1, alpha: 1)
            context.fill(CGRect(x: 0, y: 0, width: 32, height: 12))
            let image = try #require(context.makeImage())
            let output = try #require(
                CGImageDestinationCreateWithURL(file as CFURL, type.identifier as CFString, 1, nil))
            CGImageDestinationAddImage(output, image, nil)
            try #require(CGImageDestinationFinalize(output))
        }
        return file
    }

    @MainActor private func animatedBoard(_ type: UTType, fps: Int = 24, loop: Clip.Loop = .once) throws
        -> Artboard
    {
        let file = try artwork(type)
        let clip = Clip(name: "Flag", fps: fps, duration: 8, loop: loop)
        let board = Artboard(width: 160, height: 96, background: "none", clips: [clip])
        let editor = Editor(project: Project(boards: [board]))
        editor.recoveryEnabled = false
        editor.importFile(file)
        try #require(editor.problem == nil)
        let flag = try #require(editor.selected)
        #expect(flag.name == "Flag")
        #expect(flag.type == (type == .svg ? .group : .image))
        #expect(flag.width == 32 && flag.height == 24)
        if type != .svg {
            let data = try Data(contentsOf: file)
            #expect(flag.imageData == data)
        }
        try FileManager.default.removeItem(at: file)
        editor.setMode(.animate)
        editor.scrub(8)
        editor.setProperties([flag.id: [.x: 120]])
        try #require(editor.clip.tracks.first?.keys.count == 2)
        editor.mutateBoard { $0.clips[0].tracks[0].keys[0].easing = .linear }
        let packed = try ProjectArchive.encode(editor.project)
        let restored = try ProjectArchive.decode(packed)
        #expect(restored == editor.project)
        return try #require(restored.boards.first)
    }

    @Test(
        "Given imported artwork, a reopened project renders every sampled pose without its source file",
        arguments: [UTType.svg, .png, .jpeg, .gif, .tiff])
    func importedArtwork(_ type: UTType) async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let board = try await animatedBoard(type)
        let sampler = PoseSampler()
        for frame in [0, 4, 8] {
            let pose = sampler.pose(board, clip: board.clips[0], frame: Double(frame))
            let png = root.appending(path: "pose-\(frame).png")
            try RasterExport.png(board, layers: pose, to: png)
            let source = try #require(CGImageSourceCreateWithURL(png as CFURL, nil))
            let image = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
            #expect(image.width == 160 && image.height == 96)
            let context = try #require(
                CGContext(
                    data: nil, width: 160, height: 96, bitsPerComponent: 8, bytesPerRow: 640,
                    space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            context.draw(image, in: CGRect(x: 0, y: 0, width: 160, height: 96))
            let bytes = try #require(context.data?.assumingMemoryBound(to: UInt8.self))
            let x = 80 + 5 * frame
            let top = 42 * 640 + 4 * x
            let bottom = 54 * 640 + 4 * x
            #expect(bytes[top] > 215 && bytes[top + 2] < 40)
            #expect(bytes[bottom + 2] > 215 && bytes[bottom] < 40)
            #expect(bytes[top - 4 * 20 + 3] == 0)
        }
    }

    @MainActor
    @Test(
        "Invalid artwork leaves the document and undo stack unchanged",
        arguments: ["svg", "png", "jpeg", "gif", "tiff"])
    func rejectedArtwork(_ ext: String) throws {
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let file = root.appending(path: "broken.\(ext)")
        try Data("incomplete".utf8).write(to: file)
        let editor = Editor(project: Project())
        editor.recoveryEnabled = false
        let original = editor.project
        editor.importFile(file)
        #expect(editor.problem != nil)
        #expect(editor.project == original)
        #expect(!editor.modified && !editor.canUndo)
    }

    @Test(
        "Exporting an animated SVG preserves frame count, cadence and position in the decoded MP4",
        arguments: [1, 23, 24, 30, 60, 120, 240], Clip.Loop.allCases)
    func movie(fps: Int, loop: Clip.Loop) async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let board = try await animatedBoard(.svg, fps: fps, loop: loop)
        let url = root.appending(path: "movement.mp4")
        try await VideoExport.mp4(board, clip: board.clips[0], to: url)

        let asset = AVURLAsset(url: url)
        let video = try await asset.loadTracks(withMediaType: .video)
        let stream = try #require(video.first)
        let cadence = try await stream.load(.nominalFrameRate)
        #expect(abs(Double(cadence) - Double(fps)) < 0.01)
        let frameCount = loop == .pingpong ? 16 : 8
        let duration = try await asset.load(.duration)
        #expect(abs(duration.seconds - Double(frameCount) / Double(fps)) < 0.0001)

        let reader = try AVAssetReader(asset: asset)
        let output = AVAssetReaderTrackOutput(
            track: stream, outputSettings: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA])
        try #require(reader.canAdd(output))
        reader.add(output)
        try #require(reader.startReading())
        var index = 0
        while let sample = output.copyNextSampleBuffer() {
            try #require(index < frameCount)
            let time = CMSampleBufferGetPresentationTimeStamp(sample)
            #expect(abs(time.seconds - Double(index) / Double(fps)) < 0.0001)
            let image = try #require(CMSampleBufferGetImageBuffer(sample))
            try #require(CVPixelBufferGetWidth(image) == 160 && CVPixelBufferGetHeight(image) == 96)
            try #require(CVPixelBufferLockBaseAddress(image, .readOnly) == kCVReturnSuccess)
            defer { CVPixelBufferUnlockBaseAddress(image, .readOnly) }
            let bytes = try #require(CVPixelBufferGetBaseAddress(image)?.assumingMemoryBound(to: UInt8.self))
            let stride = CVPixelBufferGetBytesPerRow(image)
            // Once includes the final key. Loops omit a duplicated seam frame.
            let x = 80 + (loop == .once ? (40 * index + 3) / 7 : min(index, 16 - index) * 5)
            let top = 42 * stride + x * 4
            let bottom = 54 * stride + x * 4
            #expect(bytes[top + 2] > 210 && bytes[top] < 45)
            #expect(bytes[bottom] > 210 && bytes[bottom + 2] < 45)
            #expect(bytes[top - 4 * 20 + 2] < 45 && bytes[top + 4 * 20 + 2] < 45)
            index += 1
        }
        #expect(reader.status == .completed)
        #expect(index == frameCount)
    }
}
