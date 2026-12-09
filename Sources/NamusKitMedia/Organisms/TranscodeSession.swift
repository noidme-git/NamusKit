import AVFoundation
import Foundation
import Synchronization

/// One transcode: a reader taking the source's frames and sound apart, and a writer putting them together again, each
/// track pumped on its own queue as the writer asks for more.
///
/// The reader and writer aren't thread-safe. Each track's output and input are touched only on that track's queue,
/// and the reader and writer are started before the pumping and finished or cancelled only after every queue has
/// drained, which is what makes the type safe to share.
final class TranscodeSession: @unchecked Sendable {
    private let reader: AVAssetReader
    private let writer: AVAssetWriter
    private let pairs: [(output: AVAssetReaderOutput, input: AVAssetWriterInput)]
    private let queues: [DispatchQueue]
    private let duration: Double
    private let reporter: ProgressReporter
    /// Whether the source has sound that can't be written again, so the video is written silent.
    let dropsSound: Bool

    init(
        tracks: VideoTracks,
        settings: VideoSettings,
        destination: URL,
        reporter: ProgressReporter
    ) throws(MediaError) {
        let reader: AVAssetReader
        let writer: AVAssetWriter
        do {
            reader = try AVAssetReader(asset: tracks.asset)
            writer = try AVAssetWriter(outputURL: destination, fileType: .mp4)
        } catch {
            throw .fileAccessFailed
        }
        let duration = settings.writtenDuration(of: tracks.duration).seconds
        reader.timeRange = CMTimeRange(start: .zero, duration: CMTime(seconds: duration, preferredTimescale: 600))
        writer.shouldOptimizeForNetworkUse = true

        var pairs = [try Self.picture(of: tracks, settings: settings, reader: reader, writer: writer)]
        var dropsSound = false
        if let audio = tracks.audio {
            if let sound = Self.sound(of: audio, bitRate: settings.audioBitRate, reader: reader, writer: writer) {
                pairs.append(sound)
            } else {
                dropsSound = true
            }
        }
        self.dropsSound = dropsSound
        self.reader = reader
        self.writer = writer
        self.pairs = pairs
        self.duration = duration
        self.reporter = reporter
        queues = pairs.indices.map { DispatchQueue(label: "media.transcode.track\($0)") }
    }

    /// The colour every transcode writes: standard-range Rec. 709, which every screen shows correctly. Asking the
    /// reader for it tone-maps HDR (HLG, PQ, Dolby Vision) and wide-gamut sources, rather than squeezing their
    /// samples into 8 bits.
    private static var standardColor: [String: Any] {
        [
            AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2,
            AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2,
            AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2
        ]
    }

    /// The reader's frames and the writer's picture, as `settings` say.
    ///
    /// - Throws: ``MediaError/unsupportedFormat`` when this system can't write the codec or settings, and
    ///   ``MediaError/unreadable`` when the frames can't be read.
    private static func picture(
        of tracks: VideoTracks,
        settings: VideoSettings,
        reader: AVAssetReader,
        writer: AVAssetWriter
    ) throws(MediaError) -> (AVAssetReaderOutput, AVAssetWriterInput) {
        let size = settings.encodedSize(of: tracks.naturalSize)
        let pictureSettings: [String: Any] = [
            AVVideoCodecKey: settings.codec.codecType,
            AVVideoWidthKey: size.width,
            AVVideoHeightKey: size.height,
            AVVideoScalingModeKey: AVVideoScalingModeResizeAspect,
            AVVideoColorPropertiesKey: standardColor,
            AVVideoCompressionPropertiesKey: [
                AVVideoAverageBitRateKey: settings.videoBitRate,
                AVVideoMaxKeyFrameIntervalDurationKey: 2
            ]
        ]
        guard let picture = writer.makeInput(mediaType: .video, outputSettings: pictureSettings) else {
            throw .unsupportedFormat
        }
        // Stored as filmed and turned as it plays, the way the original plays.
        picture.transform = tracks.transform
        let frames = AVAssetReaderTrackOutput(track: tracks.video, outputSettings: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange,
            AVVideoColorPropertiesKey: standardColor
        ])
        frames.alwaysCopiesSampleData = false
        guard reader.canAdd(frames) else { throw .unreadable }
        reader.add(frames)
        writer.add(picture)
        return (frames, picture)
    }

    /// The reader's samples and the writer's sound from `audio`, as mono AAC at the bit rate nearest `bitRate` that
    /// the encoder takes; nil when the sound can't be written again, which leaves the video silent rather than unsent.
    private static func sound(
        of audio: AVAssetTrack,
        bitRate: Int,
        reader: AVAssetReader,
        writer: AVAssetWriter
    ) -> (AVAssetReaderOutput, AVAssetWriterInput)? {
        let sampleRate = bitRate >= 48_000 ? 44_100 : 24_000
        let encodedBitRate = AACBitRates(sampleRate: Double(sampleRate), channelCount: 1)?.nearest(to: bitRate)
            ?? bitRate
        let samples = AVAssetReaderTrackOutput(track: audio, outputSettings: [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVSampleRateKey: sampleRate,
            AVNumberOfChannelsKey: 1
        ])
        guard let sound = writer.makeInput(mediaType: .audio, outputSettings: [
            AVFormatIDKey: kAudioFormatMPEG4AAC,
            AVSampleRateKey: sampleRate,
            AVNumberOfChannelsKey: 1,
            AVEncoderBitRateKey: encodedBitRate
        ]), reader.canAdd(samples) else { return nil }
        reader.add(samples)
        writer.add(sound)
        return (samples, sound)
    }

    /// Reads and writes every track to its end.
    ///
    /// - Throws: ``MediaError/cancelled`` when the task is cancelled, ``MediaError/unreadable`` when the source can't
    ///   be read, ``MediaError/fileAccessFailed`` when the file can't be written, and ``MediaError/encodingFailed``
    ///   when encoding fails; the writer is cancelled, and its file removed, whenever it throws.
    func run() async throws(MediaError) {
        guard reader.startReading() else { throw .unreadable }
        guard writer.startWriting() else {
            reader.cancelReading()
            throw Self.failure(of: writer)
        }
        writer.startSession(atSourceTime: .zero)
        await withTaskCancellationHandler {
            await pumpAll()
        } onCancel: {
            reader.cancelReading()
        }
        guard !Task.isCancelled, reader.status == .completed, writer.status == .writing else {
            let failure: MediaError = Task.isCancelled ? .cancelled : Self.failure(of: writer)
            reader.cancelReading()
            writer.cancelWriting()
            throw failure
        }
        await writer.finishWriting()
        guard writer.status == .completed else { throw Self.failure(of: writer) }
    }

    /// Pumps every track on its own queue, and returns when all have finished or one has failed, with every queue
    /// drained.
    private func pumpAll() async {
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            let completion = PumpCompletion(trackCount: pairs.count, continuation: continuation)
            for index in pairs.indices {
                pairs[index].input.requestMediaDataWhenReady(on: queues[index]) { [self] in
                    guard !completion.isStopped else {
                        pairs[index].input.markAsFinished()
                        return
                    }
                    switch pump(index) {
                    case .waiting: break
                    case .finished: completion.finishOne()
                    case .failed: completion.stop()
                    }
                }
            }
        }
        // A track still inside its block when another failed finishes it before the writer is touched again.
        for queue in queues {
            await withCheckedContinuation { (drained: CheckedContinuation<Void, Never>) in
                queue.async { drained.resume() }
            }
        }
    }

    /// How a track's pumping stands after one turn.
    private enum PumpState {
        /// The writer took all it can for now, and asks again when it's ready.
        case waiting
        /// The track has ended or been cancelled.
        case finished
        /// The writer refused a sample, so the transcode can't go on.
        case failed
    }

    /// Moves samples of track `index` from the reader to the writer while the writer takes them.
    private func pump(_ index: Int) -> PumpState {
        let (output, input) = pairs[index]
        while input.isReadyForMoreMediaData {
            guard reader.status == .reading, let sample = output.copyNextSampleBuffer() else {
                input.markAsFinished()
                return .finished
            }
            guard input.append(sample) else {
                reader.cancelReading()
                input.markAsFinished()
                return .failed
            }
            if index == 0, duration > 0 {
                reporter.report(CMSampleBufferGetPresentationTimeStamp(sample).seconds / duration)
            }
        }
        return .waiting
    }

    /// The error a failed `writer` stands for: ``MediaError/fileAccessFailed`` when its file couldn't be written, and
    /// ``MediaError/encodingFailed`` otherwise.
    private static func failure(of writer: AVAssetWriter) -> MediaError {
        guard let error = writer.error as NSError? else { return .encodingFailed }
        let causes = [error] + [error.userInfo[NSUnderlyingErrorKey] as? NSError].compactMap { $0 }
        let isFileAccess = causes.contains { cause in
            switch cause.domain {
            case NSPOSIXErrorDomain: true
            case NSCocoaErrorDomain: (NSFileErrorMinimum...NSFileErrorMaximum).contains(cause.code)
            case AVFoundationErrorDomain: cause.code == AVError.Code.diskFull.rawValue
            default: false
            }
        }
        return isFileAccess ? .fileAccessFailed : .encodingFailed
    }
}

extension AVAssetWriter {
    /// An input of `mediaType` written with `outputSettings`, or nil when this writer can't take them. The settings
    /// are checked before the input is made, as an input made with settings it can't use raises an exception.
    func makeInput(mediaType: AVMediaType, outputSettings: [String: Any]) -> AVAssetWriterInput? {
        guard canApply(outputSettings: outputSettings, forMediaType: mediaType) else { return nil }
        let input = AVAssetWriterInput(mediaType: mediaType, outputSettings: outputSettings)
        input.expectsMediaDataInRealTime = false
        return canAdd(input) ? input : nil
    }
}

extension VideoCodec {
    /// The codec's AVFoundation type.
    var codecType: AVVideoCodecType {
        switch self {
        case .h264: .h264
        case .hevc: .hevc
        }
    }
}

/// Ends a transcode's pumping exactly once: when every track has finished, or as soon as one fails, so a writer that
/// stops asking a track for more after another's failure can't leave the transcode waiting for ever.
final class PumpCompletion: Sendable {
    private struct State {
        var remaining: Int
        var continuation: CheckedContinuation<Void, Never>?
    }

    private let state: Mutex<State>

    /// A completion for `trackCount` tracks that resumes `continuation` once.
    init(trackCount: Int, continuation: CheckedContinuation<Void, Never>) {
        state = Mutex(State(remaining: trackCount, continuation: trackCount > 0 ? continuation : nil))
        if trackCount <= 0 { continuation.resume() }
    }

    /// Whether the pumping has ended, by every track finishing or one failing.
    var isStopped: Bool {
        state.withLock { $0.continuation == nil }
    }

    /// Marks one more track finished, ending the pumping after the last.
    func finishOne() {
        let continuation = state.withLock { state -> CheckedContinuation<Void, Never>? in
            state.remaining -= 1
            guard state.remaining <= 0 else { return nil }
            defer { state.continuation = nil }
            return state.continuation
        }
        continuation?.resume()
    }

    /// Ends the pumping now, whatever the other tracks are doing.
    func stop() {
        let continuation = state.withLock { state -> CheckedContinuation<Void, Never>? in
            defer { state.continuation = nil }
            return state.continuation
        }
        continuation?.resume()
    }
}
