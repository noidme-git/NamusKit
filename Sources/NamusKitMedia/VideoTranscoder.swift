@preconcurrency import AVFoundation
import Foundation
import NamusKitCore
import Synchronization

/// Makes videos smaller for sending, and takes poster frames from them.
///
/// A video is read frame by frame and written again as an MP4 at the size, bit rates and codec its
/// ``VideoSettings`` give, upright as it plays, with its sound as mono AAC. Nothing reaches the network.
///
/// ```swift
/// let transcoder = VideoTranscoder(log: log)
/// let operation = transcoder.transcode(picked, to: outbox.appending(path: "clip.mp4"), settings: .compact)
/// for await fraction in operation.progress { model.progress = fraction }
/// let video = try await operation.output
/// ```
public struct VideoTranscoder: Sendable {
    private let log: Log

    /// A transcoder that writes what it does to `log`.
    public init(log: Log = .disabled) {
        var log = log
        log.category = "media"
        self.log = log
    }

    /// Starts writing the video at `source` again as an MP4 at `destination`, as `settings` say, replacing any file
    /// there.
    ///
    /// The operation's output is the new file's details. When it fails or is cancelled, nothing is left at
    /// `destination`.
    ///
    /// The operation throws ``MediaError/unreadable`` when `source` isn't a video with a picture,
    /// ``MediaError/encodingFailed`` when writing fails, ``MediaError/fileAccessFailed`` when `destination` can't be
    /// written, and ``MediaError/cancelled``.
    public func transcode(
        _ source: URL,
        to destination: URL,
        settings: VideoSettings = .standard
    ) -> MediaOperation<VideoDetails> {
        let log = log
        return MediaOperation { reporter throws(MediaError) in
            let tracks = try await VideoTracks(AVURLAsset(url: source))
            do {
                if FileManager.default.fileExists(atPath: destination.path) {
                    try FileManager.default.removeItem(at: destination)
                }
            } catch {
                throw .fileAccessFailed
            }
            let session = try TranscodeSession(
                tracks: tracks, settings: settings, destination: destination, reporter: reporter
            )
            do throws(MediaError) {
                try await session.run()
                try MediaError.checkCancellation()
            } catch {
                try? FileManager.default.removeItem(at: destination)
                log.notice("A video transcode ended without a file: \(error)")
                throw error
            }
            let details = try await VideoDetails(contentsOf: destination)
            log.info("Transcoded a video to \(details.byteCount) bytes, \(details.duration)")
            return details
        }
    }

    /// One frame of the video at `url`, upright, downscaled so its longer side is at most `maximumDimension`: a
    /// still to show before it plays, and the source of its ``Placeholder``.
    ///
    /// The frame is the one nearest `time`, clamped to the video's length.
    ///
    /// - Throws: ``MediaError/unreadable`` when there's no picture to take, ``MediaError/unsupportedFormat`` when this
    ///   system can't write the format, and ``MediaError/cancelled``.
    /// - Precondition: `maximumDimension` is larger than zero.
    @concurrent
    public func posterFrame(
        of url: URL,
        at time: Duration = .zero,
        maximumDimension: Int = 640,
        encoding: ImageEncoding = .jpeg(quality: 0.7)
    ) async throws(MediaError) -> EncodedImage {
        precondition(maximumDimension > 0, "A poster frame's maximum dimension must be larger than zero")
        let tracks = try await VideoTracks(AVURLAsset(url: url))
        let generator = AVAssetImageGenerator(asset: tracks.asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: maximumDimension, height: maximumDimension)
        generator.requestedTimeToleranceBefore = .zero
        generator.requestedTimeToleranceAfter = CMTime(value: 1, timescale: 2)
        let seconds = min(max(0, time.seconds), max(0, tracks.duration.seconds - 0.05))
        let image: CGImage
        do {
            image = try await generator.image(at: CMTime(seconds: seconds, preferredTimescale: 600)).image
        } catch {
            throw Task.isCancelled ? .cancelled : .unreadable
        }
        try MediaError.checkCancellation()
        return try ImageWriter.encode(image, as: encoding)
    }
}

extension Duration {
    /// The duration in seconds, with its fraction.
    var seconds: Double {
        Double(components.seconds) + Double(components.attoseconds) / 1e18
    }
}

/// One transcode: a reader taking the source's frames and sound apart, and a writer putting them together again, each
/// track pumped on its own queue as the writer asks for more.
///
/// The reader and writer aren't thread-safe; each track's output and input are touched only on that track's queue,
/// and the reader and writer are started and finished only before and after the pumping, which is what makes the type
/// safe to share.
private final class TranscodeSession: @unchecked Sendable {
    private let reader: AVAssetReader
    private let writer: AVAssetWriter
    private var pairs: [(output: AVAssetReaderOutput, input: AVAssetWriterInput)] = []
    private let duration: Double
    private let reporter: ProgressReporter

    init(
        tracks: VideoTracks,
        settings: VideoSettings,
        destination: URL,
        reporter: ProgressReporter
    ) throws(MediaError) {
        self.reporter = reporter
        do {
            reader = try AVAssetReader(asset: tracks.asset)
            writer = try AVAssetWriter(outputURL: destination, fileType: .mp4)
        } catch {
            throw .fileAccessFailed
        }
        var length = tracks.duration.seconds
        if let maximumDuration = settings.maximumDuration {
            length = min(length, maximumDuration.seconds)
        }
        duration = length
        reader.timeRange = CMTimeRange(start: .zero, duration: CMTime(seconds: length, preferredTimescale: 600))
        writer.shouldOptimizeForNetworkUse = true

        let frames = AVAssetReaderTrackOutput(track: tracks.video, outputSettings: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange
        ])
        frames.alwaysCopiesSampleData = false
        let size = settings.encodedSize(of: tracks.naturalSize)
        let picture = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: settings.codec == .hevc ? AVVideoCodecType.hevc : AVVideoCodecType.h264,
            AVVideoWidthKey: size.width,
            AVVideoHeightKey: size.height,
            AVVideoScalingModeKey: AVVideoScalingModeResizeAspect,
            AVVideoCompressionPropertiesKey: [
                AVVideoAverageBitRateKey: settings.videoBitRate,
                AVVideoMaxKeyFrameIntervalDurationKey: 2
            ]
        ])
        // Stored as filmed and turned as it plays, the way the original plays.
        picture.transform = tracks.transform
        picture.expectsMediaDataInRealTime = false
        guard reader.canAdd(frames), writer.canAdd(picture) else { throw .unreadable }
        reader.add(frames)
        writer.add(picture)
        pairs.append((frames, picture))

        if let audio = tracks.audio {
            addSound(from: audio, bitRate: settings.audioBitRate)
        }
    }

    /// Adds the sound of `audio`, as mono AAC at `bitRate`, when the reader and writer can take it: sound that can't
    /// be written again leaves the video silent rather than unsent.
    private func addSound(from audio: AVAssetTrack, bitRate: Int) {
        let sampleRate = bitRate >= 48_000 ? 44_100 : 24_000
        let samples = AVAssetReaderTrackOutput(track: audio, outputSettings: [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVSampleRateKey: sampleRate,
            AVNumberOfChannelsKey: 1
        ])
        let sound = AVAssetWriterInput(mediaType: .audio, outputSettings: [
            AVFormatIDKey: kAudioFormatMPEG4AAC,
            AVSampleRateKey: sampleRate,
            AVNumberOfChannelsKey: 1,
            AVEncoderBitRateKey: bitRate
        ])
        sound.expectsMediaDataInRealTime = false
        guard reader.canAdd(samples), writer.canAdd(sound) else { return }
        reader.add(samples)
        writer.add(sound)
        pairs.append((samples, sound))
    }

    /// Reads and writes every track to its end.
    ///
    /// - Throws: ``MediaError/cancelled`` when the task is cancelled, and ``MediaError/encodingFailed`` when reading
    ///   or writing fails; the writer is cancelled either way.
    func run() async throws(MediaError) {
        guard reader.startReading() else { throw .unreadable }
        guard writer.startWriting() else {
            reader.cancelReading()
            throw .fileAccessFailed
        }
        writer.startSession(atSourceTime: .zero)
        await withTaskCancellationHandler {
            await pumpAll()
        } onCancel: {
            reader.cancelReading()
        }
        guard !Task.isCancelled, reader.status == .completed, writer.status == .writing else {
            writer.cancelWriting()
            throw Task.isCancelled ? .cancelled : .encodingFailed
        }
        await writer.finishWriting()
        guard writer.status == .completed else { throw .encodingFailed }
    }

    /// Pumps every track on its own queue, and returns when all have finished.
    private func pumpAll() async {
        let remaining = Remaining(pairs.count)
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            for index in pairs.indices {
                let queue = DispatchQueue(label: "media.transcode.track\(index)")
                pairs[index].input.requestMediaDataWhenReady(on: queue) { [self] in
                    if pump(index), remaining.finishOne() {
                        continuation.resume()
                    }
                }
            }
        }
    }

    /// Moves samples of track `index` from the reader to the writer while the writer takes them; true once the
    /// track has ended, been cancelled, or failed.
    private func pump(_ index: Int) -> Bool {
        let (output, input) = pairs[index]
        while input.isReadyForMoreMediaData {
            guard reader.status == .reading, let sample = output.copyNextSampleBuffer() else {
                input.markAsFinished()
                return true
            }
            guard input.append(sample) else {
                reader.cancelReading()
                input.markAsFinished()
                return true
            }
            if index == 0, duration > 0 {
                reporter.report(CMSampleBufferGetPresentationTimeStamp(sample).seconds / duration)
            }
        }
        return false
    }
}

/// Counts down the tracks still pumping.
private final class Remaining: Sendable {
    private let count: Mutex<Int>

    init(_ count: Int) {
        self.count = Mutex(count)
    }

    /// Marks one more track finished; true for the last.
    func finishOne() -> Bool {
        count.withLock { count in
            count -= 1
            return count == 0
        }
    }
}
