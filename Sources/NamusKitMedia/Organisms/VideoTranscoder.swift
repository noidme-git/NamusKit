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

    /// A transcoder that decodes videos within `limits`, writing what it does to `log`.
    public init(limits: DecodingLimits = .standard, log: Log = .disabled) {
        self.limits = limits
        var log = log
        log.category = "media"
        self.log = log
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
        let log = log
        let limits = limits
        return MediaOperation { reporter throws(MediaError) in
            let tracks = try await VideoTracks(AVURLAsset(url: source))
            try tracks.check(limits)
            guard !OutputFile.isSameFile(source, destination) else { throw .fileAccessFailed }
            let output = try OutputFile(replacing: destination)
            do throws(MediaError) {
                let session = try TranscodeSession(
                    tracks: tracks, settings: settings, destination: output.temporary, reporter: reporter
                )
                try await session.run()
                try MediaError.checkCancellation()
                let details = try await VideoDetails(contentsOf: output.temporary)
                try output.moveIntoPlace()
                log.info("Transcoded a video to \(details.byteCount) bytes, \(details.duration)")
                return details
            } catch {
                output.discard()
                log.notice("A video transcode ended without a file: \(error)")
                throw error
            }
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
        let tracks = try await VideoTracks(AVURLAsset(url: url))
        try tracks.check(limits)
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
