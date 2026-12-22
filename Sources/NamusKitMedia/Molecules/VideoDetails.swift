import AVFoundation
import Foundation
import NamusKitCore

/// What a video file holds: how long it runs, its picture's size, whether it has sound, and how large it is.
public struct VideoDetails: Sendable, Hashable {
    /// How long it runs.
    public var duration: Duration
    /// The picture's size, upright: as it plays, after the rotation the file asks for.
    public var pixelSize: PixelSize
    /// Whether it has a sound track.
    public var hasAudio: Bool
    /// The file's size, in bytes.
    public var byteCount: Int

    /// Details of a video that runs for `duration`, shows a picture of `pixelSize`, has sound when `hasAudio`, and
    /// takes `byteCount` bytes.
    public init(duration: Duration, pixelSize: PixelSize, hasAudio: Bool, byteCount: Int) {
        self.duration = duration
        self.pixelSize = pixelSize
        self.hasAudio = hasAudio
        self.byteCount = byteCount
    }

    /// The details of the video file at `url`, read from its header.
    ///
    /// - Parameters:
    ///   - url: The video.
    ///   - log: Where to write what was read, or why it couldn't be, under "media.videos": its length, size and sound,
    ///     never the file's name or a frame.
    /// - Throws: ``MediaError/unreadable`` when it isn't a video with a picture, or its header says it runs longer
    ///   than any media can, ``MediaDescriptor/maximumDuration``, and ``MediaError/fileAccessFailed`` when the file
    ///   can't be read.
    public init(contentsOf url: URL, log: Log = .disabled) async throws(MediaError) {
        var log = log
        log.category = "media.videos"
        do throws(MediaError) {
            let byteCount = try FileReading.byteCount(of: url)
            let tracks = try await VideoTracks(AVURLAsset(url: url))
            self = VideoDetails(
                duration: tracks.duration,
                pixelSize: tracks.uprightSize,
                hasAudio: tracks.audio != nil,
                byteCount: byteCount
            )
        } catch {
            log.write("Couldn't read a video's details: \(error)", at: error.logLevel)
            throw error
        }
        log.debug("""
            Read the details of a video of \(public: pixelSize), \(duration.wholeMilliseconds) ms, \(byteCount) \
            bytes, with sound \(hasAudio)
            """)
    }
}

/// A video asset's tracks and their shape, loaded once.
struct VideoTracks {
    let asset: AVURLAsset
    let video: AVAssetTrack
    let audio: AVAssetTrack?
    let duration: Duration
    /// The picture's size as stored, before its rotation.
    let naturalSize: CGSize
    /// The rotation the picture plays with.
    let transform: CGAffineTransform
    /// The largest picture a decoder works at, which the ``DecodingLimits`` are checked against.
    let decodedSize: PixelSize

    init(_ asset: AVURLAsset) async throws(MediaError) {
        do {
            guard let video = try await asset.loadTracks(withMediaType: .video).first else {
                throw MediaError.unreadable
            }
            let (naturalSize, transform, formats) = try await video.load(
                .naturalSize, .preferredTransform, .formatDescriptions
            )
            guard naturalSize.width > 0, naturalSize.height > 0 else { throw MediaError.unreadable }
            let duration = try await Self.duration(of: asset.load(.duration))
            self.asset = asset
            self.video = video
            self.audio = try await asset.loadTracks(withMediaType: .audio).first
            self.naturalSize = naturalSize
            self.transform = transform
            self.decodedSize = Self.decodedSize(of: naturalSize, formats: formats)
            self.duration = duration
        } catch let error as MediaError {
            throw error
        } catch {
            throw Task.isCancelled ? .cancelled : .unreadable
        }
    }

    /// How long a video runs, as its header says.
    ///
    /// - Throws: ``MediaError/unreadable`` when the header gives no length, or one longer than any media can run,
    ///   ``MediaDescriptor/maximumDuration``: only a damaged or crafted file says that.
    static func duration(of time: CMTime) throws(MediaError) -> Duration {
        guard time.isNumeric, time.seconds <= MediaDescriptor.maximumDuration.timeInterval else {
            throw .unreadable
        }
        return .seconds(max(0, time.seconds))
    }

    /// Checks the size the frames are decoded at against `limits` before any frame is decoded.
    ///
    /// - Throws: ``MediaError/exceedsDecodingLimits`` when it's past them.
    func check(_ limits: DecodingLimits) throws(MediaError) {
        guard limits.allows(decodedSize) else { throw .exceedsDecodingLimits }
    }

    /// The largest picture a decoder works at for a track stored at `naturalSize` in `formats`: on each side, the
    /// larger of the stored size and the frames as coded, in any of the formats.
    ///
    /// The transform plays no part. It can scale the picture as well as turn it, but only as it's shown: the reader
    /// and the image generator decode every frame whole first. A side too large for an `Int` counts as the largest
    /// one, which no limits allow.
    static func decodedSize(of naturalSize: CGSize, formats: [CMFormatDescription]) -> PixelSize {
        var width = Int(exactly: naturalSize.width.rounded(.up)) ?? .max
        var height = Int(exactly: naturalSize.height.rounded(.up)) ?? .max
        for format in formats where CMFormatDescriptionGetMediaType(format) == kCMMediaType_Video {
            let coded = CMVideoFormatDescriptionGetDimensions(format)
            width = max(width, Int(coded.width))
            height = max(height, Int(coded.height))
        }
        return PixelSize(width: width, height: height)
    }

    /// The picture's size as it plays, which ``VideoDetails`` reports; the limits are checked against
    /// ``decodedSize``.
    var uprightSize: PixelSize {
        let turned = CGRect(origin: .zero, size: naturalSize).applying(transform)
        return PixelSize(width: Int(abs(turned.width).rounded()), height: Int(abs(turned.height).rounded()))
    }
}
