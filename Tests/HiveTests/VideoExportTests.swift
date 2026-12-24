import AVFoundation
import CoreVideo
import Foundation
import Testing

@testable import Hive

private func movieURL() -> URL {
    FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).appendingPathExtension("mp4")
}

@Test func mp4PlaybackAndTiming() async throws {
    let marker = Layer(name: "Marker", type: .rect, x: 24, y: 24, width: 16, height: 16, fill: "#FF0000")
    let track = Track(
        layerId: marker.id, prop: .x,
        keys: [
            Keyframe(frame: 0, value: 24, easing: .linear), Keyframe(frame: 4, value: 120),
        ])
    let board = Artboard(width: 160, height: 96, background: "none", layers: [marker])
    let url = movieURL()
    defer { try? FileManager.default.removeItem(at: url) }
    for mode in Clip.Loop.allCases {
        let clip = Clip(name: "Move", fps: 20, duration: 4, loop: mode, tracks: [track])
        try await VideoExport.mp4(board, clip: clip, to: url)
        let asset = AVURLAsset(url: url)
        let video = try await asset.loadTracks(withMediaType: .video)
        let audio = try await asset.loadTracks(withMediaType: .audio)
        #expect(video.count == 1 && audio.isEmpty)
        let stream = try #require(video.first)
        let formats = try await stream.load(.formatDescriptions)
        let format = try #require(formats.first)
        #expect(CMFormatDescriptionGetMediaSubType(format) == kCMVideoCodecType_H264)
        let size = try await stream.load(.naturalSize)
        #expect(size == CGSize(width: 160, height: 96))
        let duration = try await asset.load(.duration)
        let count = mode == .pingpong ? 8 : 4
        #expect(abs(duration.seconds - Double(count) / 20) < 0.001)
        let reader = try AVAssetReader(asset: asset)
        let settings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
        let output = AVAssetReaderTrackOutput(track: stream, outputSettings: settings)
        reader.add(output)
        try #require(reader.startReading())
        var i = 0
        while let sample = output.copyNextSampleBuffer() {
            let timestamp = CMSampleBufferGetPresentationTimeStamp(sample)
            #expect(abs(timestamp.seconds - Double(i) / 20) < 0.001)
            let buffer = try #require(CMSampleBufferGetImageBuffer(sample))
            try #require(CVPixelBufferLockBaseAddress(buffer, .readOnly) == kCVReturnSuccess)
            defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
            let bytes = try #require(CVPixelBufferGetBaseAddress(buffer)?.assumingMemoryBound(to: UInt8.self))
            let stride = CVPixelBufferGetBytesPerRow(buffer)
            let x = 24 + (mode == .once ? 32 * i : 24 * min(i, 8 - i))
            try #require((0..<160).contains(x))
            let offset = 24 * stride + 4 * x
            #expect(bytes[offset + 2] > 215 && bytes[offset + 1] < 35 && bytes[offset] < 35)
            #expect(bytes[72 * stride + 4 * x + 2] < 35)
            i += 1
        }
        #expect(reader.status == .completed && i == count)
    }
}

@Test func cancelledVideoLeavesPriorFileAlone() async throws {
    let url = movieURL()
    defer { try? FileManager.default.removeItem(at: url) }
    let original = Data("old data".utf8)
    try original.write(to: url)
    let task = Task {
        try await VideoExport.mp4(
            Artboard(width: 320, height: 240),
            clip: Clip(name: "Long", duration: 40_000), to: url)
    }
    try await Task.sleep(for: .milliseconds(20))
    task.cancel()
    do {
        try await task.value
        Issue.record("Video export finished after cancellation.")
    } catch is CancellationError {}
    let recovered = try Data(contentsOf: url)
    #expect(recovered == original)
}

@Test func mp4SingleFrameAndDimensionLimits() async throws {
    let url = movieURL()
    defer { try? FileManager.default.removeItem(at: url) }
    let clip = Clip(name: "One", fps: 29, duration: 1)
    try await VideoExport.mp4(Artboard(width: 31, height: 11), clip: clip, to: url)
    let asset = AVURLAsset(url: url)
    let tracks = try await asset.loadTracks(withMediaType: .video)
    let stream = try #require(tracks.first)
    let size = try await stream.load(.naturalSize)
    #expect(size == CGSize(width: 32, height: 16))
    let duration = try await asset.load(.duration)
    #expect(abs(duration.seconds - 1.0 / 29) < 0.0001)
    let original = try Data(contentsOf: url)
    await #expect(throws: (any Error).self) {
        try await VideoExport.mp4(Artboard(width: 4097, height: 200), clip: clip, to: url)
    }
    let preserved = try Data(contentsOf: url)
    #expect(preserved == original)
}
