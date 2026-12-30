import AVFoundation
import Testing

@testable import Hive

@Suite(.serialized)
struct MovieAudioTests {
    // Sparse single-sample markers make delay and drift visible after AAC
    // encoding without depending on any external media or hardware clock.
    private func markers(at url: URL, seconds: Int, rate: Int, times: Set<Int>) throws {
        let format = try #require(AVAudioFormat(standardFormatWithSampleRate: Double(rate), channels: 1))
        let file = try AVAudioFile(forWriting: url, settings: format.settings)
        let buffer = try #require(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(rate)))
        buffer.frameLength = buffer.frameCapacity
        let samples = try #require(buffer.floatChannelData?[0])
        samples.update(repeating: 0, count: rate)
        for i in 0..<seconds {
            samples[0] = times.contains(i) ? 0.9 : 0
            try file.write(from: buffer)
        }
    }

    private func decodedMarkers(asset: AVAsset, track: AVAssetTrack) throws -> [Double] {
        let reader = try AVAssetReader(asset: asset)
        let output = AVAssetReaderTrackOutput(
            track: track,
            outputSettings: [
                AVFormatIDKey: kAudioFormatLinearPCM, AVLinearPCMBitDepthKey: 32, AVLinearPCMIsFloatKey: true,
                AVLinearPCMIsNonInterleaved: false, AVLinearPCMIsBigEndianKey: false,
            ])
        reader.add(output)
        try #require(reader.startReading())
        var hits = [Double]()
        while let sample = output.copyNextSampleBuffer() {
            let block = try #require(CMSampleBufferGetDataBuffer(sample))
            let length = CMBlockBufferGetDataLength(block)
            var pcm = [Float](repeating: 0, count: length / 4)
            let result = pcm.withUnsafeMutableBytes {
                CMBlockBufferCopyDataBytes(block, atOffset: 0, dataLength: length, destination: $0.baseAddress!)
            }
            try #require(result == kCMBlockBufferNoErr)
            if let i = pcm.firstIndex(where: { abs($0) > 0.08 }) {
                let t = CMSampleBufferGetPresentationTimeStamp(sample).seconds + Double(i / 2) / 48000
                if t - (hits.last ?? -1) > 0.1 { hits.append(t) }
            }
        }
        try #require(reader.status == .completed)
        return hits
    }

    @Test(.timeLimit(.minutes(1)), arguments: [44100, 48000])
    func audioMarkersStayOnFrame(rate: Int) async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: uid())
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let wav = folder.appending(path: "markers.wav"), movie = folder.appending(path: "preview.mp4")
        let expected = [1, 60, 119]
        try markers(at: wav, seconds: 122, rate: rate, times: Set(expected + [121]))
        let clip = Clip(name: "Two minutes", fps: 3, duration: 360)
        try await VideoExport.mp4(Artboard(width: 32, height: 32), clip: clip, to: movie, audioURL: wav)
        let asset = AVURLAsset(url: movie)
        let audio = try await asset.loadTracks(withMediaType: .audio)
        let video = try await asset.loadTracks(withMediaType: .video)
        let a = try #require(audio.first)
        let v = try #require(video.first)
        let videoRange = try await v.load(.timeRange)
        let audioRange = try await a.load(.timeRange)
        let format = try await a.load(.formatDescriptions)
        let description = try #require(format.first)
        #expect(CMFormatDescriptionGetMediaSubType(description) == kAudioFormatMPEG4AAC)
        #expect(abs(videoRange.duration.seconds - 120) < 0.001)
        #expect(abs(CMTimeRangeGetEnd(audioRange).seconds - 120) < 0.025)
        let marks = try decodedMarkers(asset: asset, track: a)
        try #require(marks.count == expected.count)
        for (time, second) in zip(marks, expected) {
            #expect(abs(time - Double(second) - videoRange.start.seconds) < 0.005)
        }
        #expect(abs((marks[2] - marks[0]) - 118) < 0.001)
    }

    @Test(arguments: 1...240)
    func longTimelineUsesExactRationalTime(fps: Int) {
        for frames in [1, 17, 1_000_000, 2_000_000] {
            let duration = VideoExport.time(frame: frames, fps: fps)
            #expect(duration.value * Int64(fps) == Int64(frames) * Int64(duration.timescale))
            for rate: Int32 in [44100, 48000] {
                let samples = CMTimeConvertScale(duration, timescale: rate, method: .roundHalfAwayFromZero)
                #expect(abs(samples.seconds - duration.seconds) <= 0.5001 / Double(rate))
            }
        }
    }

    @Test(.timeLimit(.minutes(1))) func shortAudioEndsBeforePingPongMovie() async throws {
        let wav = FileManager.default.temporaryDirectory.appending(path: uid() + ".wav")
        let mp4 = wav.deletingPathExtension().appendingPathExtension("mp4")
        defer { try? FileManager.default.removeItem(at: wav); try? FileManager.default.removeItem(at: mp4) }
        try markers(at: wav, seconds: 1, rate: 44100, times: [0])
        let clip = Clip(name: "Bounce", fps: 24, duration: 24, loop: .pingpong)
        try await VideoExport.mp4(Artboard(width: 48, height: 48), clip: clip, to: mp4, audioURL: wav)
        let asset = AVURLAsset(url: mp4)
        let tracks = try await asset.loadTracks(withMediaType: .audio)
        let track = try #require(tracks.first)
        let range = try await track.load(.timeRange)
        let duration = try await asset.load(.duration)
        #expect(abs(duration.seconds - 2) < 0.001)
        #expect(abs(range.duration.seconds - 1) < 0.025)
    }

    @Test(
        "Cancelling a started audio export removes staging files and preserves both originals",
        .timeLimit(.minutes(1)))
    func cancelAudioExport() async throws {
        let files = FileManager.default
        let folder = files.temporaryDirectory.appending(path: uid())
        try files.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? files.removeItem(at: folder) }
        let wav = folder.appending(path: "markers.wav"), movie = folder.appending(path: "old.mp4")
        try markers(at: wav, seconds: 30, rate: 48000, times: [1, 29])
        let original = Data("previous export".utf8)
        try original.write(to: movie)
        let source = try Data(contentsOf: wav)
        let task = Task {
            try await VideoExport.mp4(
                Artboard(width: 320, height: 240), clip: Clip(name: "Long", duration: 40_000), to: movie,
                audioURL: wav)
        }
        defer { task.cancel() }
        // Synchronize on the writer opening its private output, independent of encoder startup time.
        let deadline = ContinuousClock.now + .seconds(10)
        while try files.contentsOfDirectory(atPath: folder.path).count == 2, ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(10))
        }
        let started = try files.contentsOfDirectory(atPath: folder.path).count > 2
        task.cancel()
        await #expect(throws: CancellationError.self) { try await task.value }
        #expect(started)
        #expect(try Data(contentsOf: movie) == original)
        #expect(try Data(contentsOf: wav) == source)
        #expect(try files.contentsOfDirectory(atPath: folder.path).sorted() == ["markers.wav", "old.mp4"])
    }

    @Test func failedAudioImportPreservesOriginals() async throws {
        let wav = FileManager.default.temporaryDirectory.appending(path: uid() + ".wav")
        let mp4 = wav.deletingPathExtension().appendingPathExtension("mp4")
        defer { try? FileManager.default.removeItem(at: wav); try? FileManager.default.removeItem(at: mp4) }
        let bytes = Data("untouched".utf8)
        try bytes.write(to: wav)
        try bytes.write(to: mp4)
        for destination in [mp4, wav] {
            await #expect(throws: (any Error).self) {
                try await VideoExport.mp4(
                    Artboard(), clip: Clip(name: "Broken input"), to: destination, audioURL: wav)
            }
            #expect(try Data(contentsOf: destination) == bytes)
        }
    }
}
