#if os(macOS)
import AVFoundation

/// A file selected for this export only. Its first sample aligns with frame
/// zero. Decode PCM on demand so memory use is independent of movie length.
final class MovieAudio {
    enum Failure: LocalizedError {
        case missingTrack, unsupported, destination

        var errorDescription: String? {
            switch self {
            case .missingTrack: "Choose a local audio file with a playable track."
            case .unsupported: "Hive could not read this audio file. Try a WAV, AIFF, MP3 or M4A file."
            case .destination: "Choose a movie destination different from the audio file."
            }
        }
    }

    let input: AVAssetWriterInput
    private let reader: AVAssetReader
    private let output: AVAssetReaderTrackOutput

    init(url: URL, duration: CMTime) async throws {
        guard url.isFileURL else { throw Failure.unsupported }
        let asset = AVURLAsset(url: url, options: [AVURLAssetPreferPreciseDurationAndTimingKey: true])
        guard let source = try await asset.loadTracks(withMediaType: .audio).first else {
            throw Failure.missingTrack
        }
        let range = try await source.load(.timeRange)
        guard range.duration.isNumeric, range.duration > .zero else { throw Failure.missingTrack }
        let composition = AVMutableComposition()
        guard
            let track = composition.addMutableTrack(
                withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid)
        else { throw Failure.unsupported }
        let length = CMTimeMinimum(range.duration, duration)
        try track.insertTimeRange(CMTimeRange(start: range.start, duration: length), of: source, at: .zero)
        reader = try AVAssetReader(asset: composition)
        let pcm: [String: Any] = [
            AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: 48000, AVNumberOfChannelsKey: 2,
            AVLinearPCMBitDepthKey: 16, AVLinearPCMIsFloatKey: false,
            AVLinearPCMIsBigEndianKey: false, AVLinearPCMIsNonInterleaved: false,
        ]
        output = AVAssetReaderTrackOutput(track: track, outputSettings: pcm)
        guard reader.canAdd(output) else { throw Failure.unsupported }
        reader.add(output)
        input = AVAssetWriterInput(
            mediaType: .audio,
            outputSettings: [
                AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 48000,
                AVNumberOfChannelsKey: 2, AVEncoderBitRateKey: 192000,
            ])
        input.expectsMediaDataInRealTime = false
    }

    func start() throws {
        guard reader.startReading() else { throw reader.error ?? Failure.unsupported }
    }

    func cancel() { reader.cancelReading() }

    /// The owning export session serializes reader access with video and cancellation.
    func appendNext() throws -> Bool {
        if let sample = output.copyNextSampleBuffer() {
            guard input.append(sample) else { throw Failure.unsupported }
            return true
        }
        guard reader.status == .completed else { throw reader.error ?? Failure.unsupported }
        input.markAsFinished()
        return false
    }
}
#endif
