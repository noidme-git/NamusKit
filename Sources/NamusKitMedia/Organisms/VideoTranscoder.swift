import AVFoundation
import Foundation
import NamusKitCore

/// Makes videos smaller for sending, and takes poster frames from them.
///
/// A video is read frame by frame and written again as an MP4 at the size, bit rates and codec its
/// ``VideoSettings`` give, upright as it plays, in standard-range Rec. 709 colour, with its sound as mono AAC. An HDR
/// video is tone-mapped on the way, so it looks right on any screen. Nothing reaches the network.
///
/// A video's picture is checked against the ``limits`` before a frame is decoded, so a video from anyone can be
/// passed in.
///
/// ```swift
/// let transcoder = VideoTranscoder(log: log)
/// let operation = transcoder.transcode(picked, to: outbox.appending(path: "clip.mp4"), settings: .compact)
/// for await fraction in operation.progress { model.progress = fraction }
/// let video = try await operation.output
/// ```
public struct VideoTranscoder: Sendable {
    /// The largest picture this transcoder decodes.
    public let limits: DecodingLimits
    private let log: Log
    /// Runs on a track's own queue after each sample the writer takes, with the track's index.
    private let afterEachSample: @Sendable (_ track: Int) -> Void
    /// Runs in the transcode's task once the new file is whole and its details read, just before it moves into place.
    private let beforeMovingIntoPlace: @Sendable () async -> Void

    /// A transcoder that decodes videos within `limits`, writing what it does to `log` under "media.videos", with
    /// sizes, lengths and byte counts but never a file's name or a frame.
    public init(limits: DecodingLimits = .standard, log: Log = .disabled) {
        self.init(limits: limits, log: log, afterEachSample: { _ in })
    }

    /// A transcoder as ``init(limits:log:)`` makes, with the places a test holds or cancels a transcode, so what it
    /// checks doesn't depend on how fast the machine is: `afterEachSample` runs on a track's own queue after each
    /// sample the writer takes, and `beforeMovingIntoPlace` in the transcode's task once the new file is whole and its
    /// details read, just before it moves into place.
    init(
        limits: DecodingLimits = .standard,
        log: Log = .disabled,
        afterEachSample: @escaping @Sendable (_ track: Int) -> Void,
        beforeMovingIntoPlace: @escaping @Sendable () async -> Void = {}
    ) {
        self.limits = limits
        var log = log
        log.category = "media.videos"
        self.log = log
        self.afterEachSample = afterEachSample
        self.beforeMovingIntoPlace = beforeMovingIntoPlace
    }

    /// Starts writing the video at `source` again as an MP4 at `destination`, as `settings` say, replacing any file
    /// there once the new one is complete.
    ///
    /// The new file is written on `destination`'s volume and moved into place only when it's whole, so when the
    /// operation fails or is cancelled, whatever was at `destination` before is still there, and nothing else is left
    /// behind.
    ///
    /// The operation throws ``MediaError/unreadable`` when `source` isn't a video with a picture,
    /// ``MediaError/exceedsDecodingLimits`` when its picture is past the ``limits``,
    /// ``MediaError/unsupportedFormat`` when this system can't write the codec or settings asked for,
    /// ``MediaError/encodingFailed`` when writing fails, ``MediaError/fileAccessFailed`` when `destination` can't be
    /// written or is `source` itself, and ``MediaError/cancelled``.
    public func transcode(
        _ source: URL,
        to destination: URL,
        settings: VideoSettings = .standard
    ) -> MediaOperation<VideoDetails> {
        log.info("""
            Transcoding a video to \(public: settings.codec.logName), at most \(settings.maximumDimension) pixels and \
            \(settings.videoBitRate) bits a second
            """)
        return MediaOperation { [self] reporter throws(MediaError) in
            do throws(MediaError) {
                let details = try await write(source, to: destination, settings: settings, reporter: reporter)
                log.info("""
                    Transcoded a video to \(public: details.pixelSize), \(details.duration.wholeMilliseconds) ms, \
                    \(details.byteCount) bytes, with sound \(details.hasAudio)
                    """)
                return details
            } catch {
                log.write("A video transcode ended without a file: \(error)", at: error.logLevel)
                throw error
            }
        }
    }

    /// Writes the video at `source` again at `destination`, leaving nothing behind when it fails.
    private func write(
        _ source: URL,
        to destination: URL,
        settings: VideoSettings,
        reporter: ProgressReporter
    ) async throws(MediaError) -> VideoDetails {
        let tracks = try await VideoTracks(AVURLAsset(url: source))
        log.debug("""
            Read a video of \(public: tracks.uprightSize), \(tracks.duration.wholeMilliseconds) ms, with sound \
            \(tracks.audio != nil)
            """)
        try tracks.check(limits)
        guard !OutputFile.isSameFile(source, destination) else {
            log.warning("Turned down a transcode: the destination is the source itself")
            throw .fileAccessFailed
        }
        let output = try OutputFile(replacing: destination)
        do throws(MediaError) {
            let session = try TranscodeSession(
                tracks: tracks,
                settings: settings,
                destination: output.temporary,
                reporter: reporter,
                afterEachSample: afterEachSample
            )
            if session.dropsSound {
                log.notice("The video's sound can't be written again: it's written silent")
            }
            try await session.run()
            let details = try await VideoDetails(contentsOf: output.temporary)
            await beforeMovingIntoPlace()
            // The last chance to stop, with nothing awaited between it and the move, so a cancel that misses it comes
            // as the work ends. It follows the details, as AVFoundation reads them even for a cancelled task.
            try MediaError.checkCancellation()
            try output.moveIntoPlace()
            return details
        } catch {
            output.discard()
            log.debug("Discarded the partly written video")
            throw error
        }
    }

    /// One frame of the video at `url`, upright, downscaled so its longer side is at most `maximumDimension`: a
    /// still to show before it plays, and the source of its ``Placeholder``.
    ///
    /// The frame is the one nearest `time`, clamped to the video's length.
    ///
    /// - Throws: ``MediaError/unreadable`` when there's no picture to take, ``MediaError/exceedsDecodingLimits`` when
    ///   the picture is past the ``limits``, ``MediaError/unsupportedFormat`` when this system can't write the
    ///   format, and ``MediaError/cancelled``.
    /// - Precondition: `maximumDimension` is larger than zero.
    @concurrent
    public func posterFrame(
        of url: URL,
        at time: Duration = .zero,
        maximumDimension: Int = 640,
        encoding: ImageEncoding = .jpeg(quality: 0.7)
    ) async throws(MediaError) -> EncodedImage {
        precondition(maximumDimension > 0, "A poster frame's maximum dimension must be larger than zero")
        do throws(MediaError) {
            let frame = try await takePosterFrame(
                of: url, at: time, maximumDimension: maximumDimension, encoding: encoding
            )
            log.debug("Took a poster frame of \(public: frame.pixelSize), \(frame.data.count) bytes")
            return frame
        } catch {
            log.write("Couldn't take a poster frame: \(error)", at: error.logLevel)
            throw error
        }
    }

    /// One frame of the video at `url`, as ``posterFrame(of:at:maximumDimension:encoding:)`` describes.
    private func takePosterFrame(
        of url: URL,
        at time: Duration,
        maximumDimension: Int,
        encoding: ImageEncoding
    ) async throws(MediaError) -> EncodedImage {
        let tracks = try await VideoTracks(AVURLAsset(url: url))
        try tracks.check(limits)
        let generator = AVAssetImageGenerator(asset: tracks.asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: maximumDimension, height: maximumDimension)
        generator.requestedTimeToleranceBefore = .zero
        generator.requestedTimeToleranceAfter = CMTime(value: 1, timescale: 2)
        let seconds = min(max(0, time.timeInterval), max(0, tracks.duration.timeInterval - 0.05))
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
