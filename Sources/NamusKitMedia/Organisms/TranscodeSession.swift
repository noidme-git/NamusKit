import AVFoundation
import Foundation
import NamusKitCore
import Synchronization

/// One transcode: a reader taking the source's frames and sound apart, and a writer putting them together again, each
/// track pumped on its own queue as the writer asks for more.
///
/// The reader and writer aren't thread-safe: cancelling the reader while a track reads from it frees what the read is
/// waiting on. Each track's output and input are touched only on that track's queue, and the reader and writer are
/// started before the pumping and finished or cancelled only once every track has finished on its own queue. A
/// cancellation or a failure doesn't touch them: it asks each track to finish, which is what makes the type safe to
/// share. The order is AVFoundation's contract, not caution: `AVAssetReader.cancelReading()` must not be called
/// concurrently with `AVAssetReaderOutput.copyNextSampleBuffer()`, and `AVAssetWriterInput.markAsFinished()`, called
/// on the queue the input's request block runs on, stops every further call of that block.
final class TranscodeSession: @unchecked Sendable {
    private let reader: AVAssetReader
    private let writer: AVAssetWriter
    private let pairs: [(output: AVAssetReaderOutput, input: AVAssetWriterInput)]
    private let queues: [DispatchQueue]
    private let duration: Double
    private let reporter: ProgressReporter
    /// Runs on a track's own queue after each sample the writer takes, with the track's index.
    private let afterEachSample: @Sendable (_ track: Int) -> Void
    /// Whether the source has sound that can't be written again, so the video is written silent.
    let dropsSound: Bool

    init(
        tracks: VideoTracks,
        settings: VideoSettings,
        destination: URL,
        reporter: ProgressReporter,
        afterEachSample: @escaping @Sendable (_ track: Int) -> Void
    ) throws(MediaError) {
        let reader: AVAssetReader
        let writer: AVAssetWriter
        do {
            reader = try AVAssetReader(asset: tracks.asset)
            writer = try AVAssetWriter(outputURL: destination, fileType: .mp4)
        } catch {
            throw .fileAccessFailed
        }
        let duration = settings.writtenDuration(of: tracks.duration).timeInterval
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
        self.afterEachSample = afterEachSample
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
        let tracks = PumpCompletion(trackCount: pairs.count)
        await withTaskCancellationHandler {
            await pumpAll(tracks)
        } onCancel: {
            stop(tracks)
        }
        precondition(tracks.allFinished, "the reader and writer are touched only once every track has finished")
        // Every track has finished on its own queue, so nothing else touches the reader or the writer from here.
        guard !Task.isCancelled, reader.status == .completed, writer.status == .writing else {
            let failure: MediaError = Task.isCancelled ? .cancelled : stoppingFailure
            reader.cancelReading()
            writer.cancelWriting()
            throw failure
        }
        await writer.finishWriting()
        guard writer.status == .completed else { throw Self.failure(of: writer) }
    }

    /// Pumps every track on its own queue, and returns once each has finished there.
    private func pumpAll(_ tracks: PumpCompletion) async {
        for index in pairs.indices {
            // Asked on the track's queue, so a track a cancellation has already finished is left alone.
            queues[index].async { [self] in
                guard !tracks.hasFinished(index) else { return }
                pairs[index].input.requestMediaDataWhenReady(on: queues[index]) { [self] in
                    turn(index, tracks)
                }
            }
        }
        await tracks.wait()
    }

    /// Stops the pumping: every track finishes at its next turn on its own queue, without waiting for the writer to
    /// ask it for more, as a writer that has failed may never ask again.
    private func stop(_ tracks: PumpCompletion) {
        tracks.stop()
        for index in pairs.indices {
            queues[index].async { [self] in finish(index, tracks) }
        }
    }

    /// One turn of track `index`, on its queue: moves its samples while the writer takes them, and finishes it at its
    /// end, once the pumping stops, or when the writer refuses a sample, which stops the other tracks too.
    private func turn(_ index: Int, _ tracks: PumpCompletion) {
        guard !tracks.hasFinished(index) else { return }
        switch pump(index, tracks) {
        case .waiting:
            break
        case .finished:
            finish(index, tracks)
        case .failed:
            finish(index, tracks)
            stop(tracks)
        }
    }

    /// Marks track `index`'s input finished, unless the track has finished already. Called only on the track's own
    /// queue, so the input is marked before the last track's finish lets the reader and writer be touched again.
    private func finish(_ index: Int, _ tracks: PumpCompletion) {
        dispatchPrecondition(condition: .onQueue(queues[index]))
        guard !tracks.hasFinished(index) else { return }
        pairs[index].input.markAsFinished()
        tracks.finish(index)
    }

    /// How a track's pumping stands after one turn.
    private enum PumpState {
        /// The writer took all it can for now, and asks again when it's ready.
        case waiting
        /// The track has ended, or the pumping is stopping.
        case finished
        /// The writer refused a sample, so the transcode can't go on.
        case failed
    }

    /// Moves samples of track `index` from the reader to the writer while the writer takes them and the pumping isn't
    /// stopping.
    private func pump(_ index: Int, _ tracks: PumpCompletion) -> PumpState {
        let (output, input) = pairs[index]
        while input.isReadyForMoreMediaData {
            guard !tracks.isStopping, reader.status == .reading, let sample = output.copyNextSampleBuffer() else {
                return .finished
            }
            guard input.append(sample) else { return .failed }
            if index == 0, duration > 0 {
                reporter.report(CMSampleBufferGetPresentationTimeStamp(sample).seconds / duration)
            }
            afterEachSample(index)
        }
        return .waiting
    }

    /// What stopped the pumping short, read once every track has finished: ``MediaError/unreadable`` when the reader
    /// failed, as when the source's frames stop partway through its file, and otherwise the writer's failure.
    private var stoppingFailure: MediaError {
        reader.status == .failed ? .unreadable : Self.failure(of: writer)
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

/// The tracks of one transcode as each finishes, and the wait for the last.
///
/// Each track finishes once: at its end, when the writer refuses one of its samples, or when the pumping stops. The
/// wait ends only when every track has finished, never at the stop itself, because a track still reading when the
/// reader is cancelled reads freed memory.
final class PumpCompletion: Sendable {
    private struct State {
        var finished: [Bool]
        var isStopping = false
        var waiter: CheckedContinuation<Void, Never>?

        var allFinished: Bool {
            !finished.contains(false)
        }
    }

    private let state: Mutex<State>

    /// The completion of `trackCount` tracks, none finished yet.
    init(trackCount: Int) {
        state = Mutex(State(finished: Array(repeating: false, count: max(0, trackCount))))
    }

    /// Whether the pumping is stopping: each track that hasn't finished finishes at its next turn.
    var isStopping: Bool {
        state.withLock { $0.isStopping }
    }

    /// Whether track `track` has finished.
    func hasFinished(_ track: Int) -> Bool {
        state.withLock { $0.finished[track] }
    }

    /// Whether every track has finished.
    var allFinished: Bool {
        state.withLock { $0.allFinished }
    }

    /// Whether a wait is under way: it has started and not yet ended.
    var isWaiting: Bool {
        state.withLock { $0.waiter != nil }
    }

    /// Marks track `track` finished, ending the wait after the last; a track already finished stays as it was.
    func finish(_ track: Int) {
        let waiter = state.withLock { state -> CheckedContinuation<Void, Never>? in
            state.finished[track] = true
            guard state.allFinished else { return nil }
            defer { state.waiter = nil }
            return state.waiter
        }
        waiter?.resume()
    }

    /// Asks every track to finish at its next turn. The wait still ends only once each has.
    func stop() {
        state.withLock { $0.isStopping = true }
    }

    /// Returns once every track has finished; at once when they all have. One wait at a time: a second while the
    /// first is under way traps, rather than leaving the first waiting for ever.
    func wait() async {
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            let isDone = state.withLock { state in
                guard !state.allFinished else { return true }
                precondition(state.waiter == nil, "one wait at a time")
                state.waiter = continuation
                return false
            }
            if isDone {
                continuation.resume()
            }
        }
    }
}
