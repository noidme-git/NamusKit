import CoreGraphics

/// A video codec the transcoder writes.
public enum VideoCodec: Sendable, Hashable, CaseIterable {
    /// H.264: plays everywhere.
    case h264
    /// HEVC (H.265): about half H.264's size at the same quality, played by recent devices.
    case hevc
}

/// How ``VideoTranscoder`` makes a video smaller: its size, its bit rates and its codec.
public struct VideoSettings: Sendable, Hashable {
    /// The longest side of the picture, in pixels. A smaller video keeps its size.
    public var maximumDimension: Int
    /// The picture's average bit rate, in bits per second.
    public var videoBitRate: Int
    /// The sound's bit rate, in bits per second. Sound is written as mono AAC.
    public var audioBitRate: Int
    /// The picture's codec.
    public var codec: VideoCodec
    /// The longest the video may run; a longer one is cut there. Nil keeps it whole.
    public var maximumDuration: Duration?

    /// Creates settings. The defaults are those of ``standard``.
    ///
    /// - Precondition: `maximumDimension` and the bit rates are larger than zero, and `maximumDuration`, when given,
    ///   is longer than zero.
    public init(
        maximumDimension: Int = 1280,
        videoBitRate: Int = 1_500_000,
        audioBitRate: Int = 64_000,
        codec: VideoCodec = .h264,
        maximumDuration: Duration? = nil
    ) {
        precondition(maximumDimension > 0, "A video's maximum dimension must be larger than zero")
        precondition(videoBitRate > 0 && audioBitRate > 0, "Bit rates must be larger than zero")
        precondition(maximumDuration.map { $0 > .zero } ?? true, "A maximum duration must be longer than zero")
        self.maximumDimension = maximumDimension
        self.videoBitRate = videoBitRate
        self.audioBitRate = audioBitRate
        self.codec = codec
        self.maximumDuration = maximumDuration
    }

    /// 1,280 pixels on the longer side at 1.5 Mbps, with 64 kbps sound, as H.264: about 11 MB a minute, clear on a
    /// phone.
    public static let standard = VideoSettings()

    /// 854 pixels on the longer side at 600 kbps, with 32 kbps sound, as H.264: under 5 MB a minute, for slow or
    /// metered networks.
    public static let compact = VideoSettings(maximumDimension: 854, videoBitRate: 600_000, audioBitRate: 32_000)

    /// These settings with the picture's bit rate lowered, if needed, so a video of `duration` comes to about
    /// `byteCount` bytes at most, with room for the container. The bit rate never drops below 100 kbps, so a long
    /// video under a small limit can still come out larger.
    ///
    /// - Precondition: `byteCount` is larger than zero.
    public func limited(toByteCount byteCount: Int, duration: Duration) -> VideoSettings {
        precondition(byteCount > 0, "A byte count must be larger than zero")
        let seconds = Double(duration.components.seconds) + Double(duration.components.attoseconds) / 1e18
        guard seconds > 0 else { return self }
        // A few percent of an MP4 goes to its container rather than its tracks.
        let totalBitRate = Double(byteCount) * 8 * 0.95 / seconds
        let videoBudget = Int(totalBitRate) - audioBitRate
        var settings = self
        settings.videoBitRate = max(Self.lowestVideoBitRate, min(videoBitRate, videoBudget))
        return settings
    }

    /// The size to write a picture stored at `natural` at: no larger than ``maximumDimension`` on its longer side,
    /// never larger than it was, and even on both sides, as the codecs need.
    func encodedSize(of natural: CGSize) -> PixelSize {
        let fitted = PixelSize(width: Int(natural.width.rounded()), height: Int(natural.height.rounded()))
            .fitting(within: maximumDimension)
        return PixelSize(width: max(2, fitted.width & ~1), height: max(2, fitted.height & ~1))
    }

    /// The lowest picture bit rate ``limited(toByteCount:duration:)`` lowers to.
    static let lowestVideoBitRate = 100_000
}
