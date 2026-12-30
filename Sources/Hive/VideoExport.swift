#if os(macOS)
import AVFoundation
import CoreGraphics
import CoreVideo
import Foundation
import os

enum VideoExport {
    // The picture and soundtrack must use the same exact, frame-based clock.
    static func time(frame: Int, fps: Int) -> CMTime {
        CMTime(value: Int64(frame), timescale: CMTimeScale(fps))
    }

    static func mp4(_ board: Artboard, clip: Clip, to url: URL, audioURL: URL? = nil) async throws {
        try Task.checkCancellation()
        guard (1...4096).contains(board.width), (1...4096).contains(board.height) else { throw Failure.size }
        guard (1...240).contains(clip.fps), (1...1_000_000).contains(clip.duration) else { throw Failure.timing }
        let files = FileManager.default
        let path = url.deletingLastPathComponent().appendingPathComponent(".\(UUID().uuidString).mp4")
        defer { try? files.removeItem(at: path) }
        let audio: MovieAudio?
        if let audioURL {
            guard !DocumentStore.sameFile(url, audioURL) else { throw MovieAudio.Failure.destination }
            let frames = clip.loop == .pingpong ? clip.duration * 2 : clip.duration
            audio = try await MovieAudio(url: audioURL, duration: time(frame: frames, fps: clip.fps))
        } else {
            audio = nil
        }
        let session = try Session(board: board, clip: clip, path: path, audio: audio)
        try await session.encode()
        try Task.checkCancellation()
        if files.fileExists(atPath: url.path) {
            _ = try files.replaceItemAt(url, withItemAt: path)
        } else {
            try files.moveItem(at: path, to: url)
        }
    }

    /// AVFoundation calls the input on this private queue. After construction,
    /// only that queue touches the writer, renderer, engine and continuation.
    /// The cancellation flag is independently locked so a running batch can stop.
    private final class Session: @unchecked Sendable {
        private let queue = DispatchQueue(label: "app.hive.video-export", qos: .userInitiated)
        private let cancelled = OSAllocatedUnfairLock(initialState: false)
        private let writer: AVAssetWriter
        private let input: AVAssetWriterInput
        private let audio: MovieAudio?
        private var audioFinished: Bool
        private var finishing = false
        private let adaptor: AVAssetWriterInputPixelBufferAdaptor
        private let board: Artboard
        private let clip: Clip
        private let count: Int
        private let renderer = Renderer()
        private var engine: AnimationEngine
        private var layers: [Layer]
        private var index = 0
        private var completion: CheckedContinuation<Void, Error>?
        private var observation: NSKeyValueObservation?

        init(board: Artboard, clip: Clip, path: URL, audio: MovieAudio?) throws {
            self.audio = audio
            audioFinished = audio == nil
            self.board = board
            self.clip = clip
            count = clip.loop == .pingpong ? clip.duration * 2 : clip.duration
            layers = board.layers
            engine = AnimationEngine(layers: board.layers, clip: clip, inputs: board.machine.inputs)

            // H.264 4:2:0 needs even pixel dimensions.
            let width = max(16, Int(ceil(board.width / 2)) * 2)
            let height = max(16, Int(ceil(board.height / 2)) * 2)
            let bitrate = min(60_000_000, max(512_000, width * height * clip.fps / 5))
            let compression: [String: Any] = [
                AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel,
                AVVideoExpectedSourceFrameRateKey: clip.fps,
                AVVideoAverageBitRateKey: bitrate,
                AVVideoAllowFrameReorderingKey: false,
            ]
            let settings: [String: Any] = [
                AVVideoCodecKey: AVVideoCodecType.h264,
                AVVideoWidthKey: width,
                AVVideoHeightKey: height,
                AVVideoCompressionPropertiesKey: compression,
            ]
            writer = try AVAssetWriter(outputURL: path, fileType: .mp4)
            guard writer.canApply(outputSettings: settings, forMediaType: .video) else { throw Failure.encoder }
            writer.movieTimeScale = CMTimeScale(clip.fps * 100)
            input = AVAssetWriterInput(mediaType: .video, outputSettings: settings)
            input.expectsMediaDataInRealTime = false
            input.mediaTimeScale = writer.movieTimeScale
            adaptor = AVAssetWriterInputPixelBufferAdaptor(
                assetWriterInput: input,
                sourcePixelBufferAttributes: [
                    kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
                    kCVPixelBufferWidthKey as String: width,
                    kCVPixelBufferHeightKey as String: height,
                    kCVPixelBufferCGBitmapContextCompatibilityKey as String: true,
                    kCVPixelBufferIOSurfacePropertiesKey as String: [:] as [String: Any],
                ])
            guard writer.canAdd(input) else { throw Failure.encoder }
            writer.add(input)
            if let audio {
                guard writer.canAdd(audio.input) else { throw MovieAudio.Failure.unsupported }
                writer.add(audio.input)
            }
        }

        func encode() async throws {
            try await withTaskCancellationHandler {
                try await withCheckedThrowingContinuation { continuation in
                    queue.async {
                        self.completion = continuation
                        if self.cancelled.withLock({ $0 }) { self.finish(CancellationError()); return }
                        guard self.writer.startWriting() else {
                            self.finish(self.writer.error ?? Failure.encoder)
                            return
                        }
                        self.writer.startSession(atSourceTime: .zero)
                        do { try self.audio?.start() } catch { self.finish(error); return }
                        self.observation = self.writer.observe(\.status, options: [.initial, .new]) {
                            [weak self] writer, _ in
                            if writer.status == .failed {
                                self?.queue.async { [weak self] in self?.failWriter() }
                            }
                        }
                        guard self.writer.status == .writing else { self.failWriter(); return }
                        self.audio?.input.requestMediaDataWhenReady(on: self.queue) { [weak self] in
                            self?.supplyAudio()
                        }
                        self.input.requestMediaDataWhenReady(on: self.queue) { [weak self] in self?.supplyFrames()
                        }
                    }
                }
            } onCancel: {
                self.cancelled.withLock { $0 = true }
                self.queue.async {
                    if !self.finishing { self.finish(CancellationError()) }
                }
            }
        }

        private func supplyFrames() {
            dispatchPrecondition(condition: .onQueue(queue))
            guard completion != nil, index < count else { return }
            do {
                while input.isReadyForMoreMediaData, index < count {
                    if cancelled.withLock({ $0 }) { throw CancellationError() }
                    try autoreleasepool { try appendFrame() }
                    index += 1
                }
                guard writer.status == .writing else { failWriter(); return }
                if index == count {
                    input.markAsFinished()
                    completeIfReady()
                }
            } catch { finish(error) }
        }

        private func supplyAudio() {
            dispatchPrecondition(condition: .onQueue(queue))
            guard completion != nil, let audio, !audioFinished else { return }
            do {
                while audio.input.isReadyForMoreMediaData {
                    if cancelled.withLock({ $0 }) { throw CancellationError() }
                    if try !autoreleasepool(invoking: audio.appendNext) {
                        audioFinished = true
                        completeIfReady()
                        return
                    }
                }
            } catch { finish(error) }
        }

        private func completeIfReady() {
            guard index == count, audioFinished, !finishing else { return }
            finishing = true
            writer.endSession(atSourceTime: time(count))
            writer.finishWriting {
                self.queue.async {
                    if self.writer.status == .completed { self.finish(nil) } else { self.failWriter() }
                }
            }
        }

        private func time(_ frame: Int) -> CMTime {
            VideoExport.time(frame: frame, fps: clip.fps)
        }

        private func appendFrame() throws {
            var buffer: CVPixelBuffer?
            guard let pool = adaptor.pixelBufferPool,
                CVPixelBufferPoolCreatePixelBuffer(nil, pool, &buffer) == kCVReturnSuccess,
                let buffer
            else { throw Failure.buffer }
            let frame =
                clip.loop == .once
                ? (count == 1 ? Double(clip.duration) : Double(index * clip.duration) / Double(count - 1))
                : AnimationEngine.playbackFrame(Double(index), clip: clip)
            engine.apply(frame: frame, to: &layers)
            try draw(buffer)
            guard adaptor.append(buffer, withPresentationTime: time(index)) else {
                throw writer.error ?? Failure.encoder
            }
        }

        private func draw(_ buffer: CVPixelBuffer) throws {
            guard CVPixelBufferLockBaseAddress(buffer, []) == kCVReturnSuccess else { throw Failure.buffer }
            defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
            let width = CVPixelBufferGetWidth(buffer), height = CVPixelBufferGetHeight(buffer)
            let format = CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue
            guard let data = CVPixelBufferGetBaseAddress(buffer),
                let space = CGColorSpace(name: CGColorSpace.sRGB),
                let context = CGContext(
                    data: data, width: width, height: height, bitsPerComponent: 8,
                    bytesPerRow: CVPixelBufferGetBytesPerRow(buffer),
                    space: space, bitmapInfo: format)
            else { throw Failure.buffer }
            // H.264 has no alpha. Clear reused buffers to an opaque black matte.
            context.setFillColor(gray: 0, alpha: 1)
            context.fill(CGRect(x: 0, y: 0, width: width, height: height))
            context.translateBy(x: 0, y: CGFloat(height))
            context.scaleBy(x: Double(width) / board.width, y: -Double(height) / board.height)
            context.interpolationQuality = .high
            renderer.draw(context, board: board, scene: Scene(layers, board: board))
        }

        private func failWriter() { finish(writer.error ?? Failure.encoder) }

        private func finish(_ error: Error?) {
            dispatchPrecondition(condition: .onQueue(queue))
            guard let completion else { return }
            self.completion = nil
            observation = nil
            if let error {
                audio?.cancel()
                if writer.status == .writing { writer.cancelWriting() }
                completion.resume(throwing: error)
            } else {
                completion.resume()
            }
        }
    }

    private enum Failure: LocalizedError {
        case size, timing, buffer, encoder
        var errorDescription: String? {
            switch self {
            case .size: "MP4 export supports artboards up to 4,096 pixels per side."
            case .timing: "Check the animation duration and frame rate."
            case .buffer: "There was not enough memory for the video frame."
            case .encoder:
                "The H.264 encoder could not write the video. Try a smaller artboard or lower frame rate."
            }
        }
    }
}
#endif
