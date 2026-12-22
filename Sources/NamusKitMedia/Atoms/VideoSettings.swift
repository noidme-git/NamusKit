import CoreGraphics
import NamusKitCore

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
    ///
    /// - Precondition: Larger than zero.
    public var maximumDimension: Int {
        didSet { Self.checkDimension(maximumDimension) }
    }
    /// The picture's average bit rate, in bits per second.
    ///
    /// - Precondition: Larger than zero.
    public var videoBitRate: Int {
        didSet { Self.checkBitRate(videoBitRate) }
    }
    /// The sound's bit rate, in bits per second. Sound is written as mono AAC, at the nearest rate the encoder takes.
    ///
    /// - Precondition: Larger than zero.
    public var audioBitRate: Int {
        didSet { Self.checkBitRate(audioBitRate) }
    }
    /// The picture's codec.
    public var codec: VideoCodec
    /// The longest the video may run; a longer one is cut there. Nil keeps it whole.
    ///
    /// - Precondition: Longer than zero when given.
    public var maximumDuration: Duration? {
        didSet { Self.checkDuration(maximumDuration) }
    }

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
        Self.checkDimension(maximumDimension)
        Self.checkBitRate(videoBitRate)
        Self.checkBitRate(audioBitRate)
        Self.checkDuration(maximumDuration)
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
    /// `duration` is the source's length; a ``maximumDuration`` shorter than it is the length that's written, and
    /// the one the bit rate is worked out for.
    ///
    /// - Precondition: `byteCount` is larger than zero.
    public func limited(toByteCount byteCount: Int, duration: Duration) -> VideoSettings {
        precondition(byteCount > 0, "A byte count must be larger than zero")
        let seconds = writtenDuration(of: duration).timeInterval
        guard seconds > 0 else { return self }
        // A few percent of an MP4 goes to its container rather than its tracks.
        let totalBitRate = Double(byteCount) * 8 * 0.95 / seconds
        let videoBudget = Int(totalBitRate) - audioBitRate
        var settings = self
        settings.videoBitRate = max(Self.lowestVideoBitRate, min(videoBitRate, videoBudget))
        return settings
    }

    /// How long a video of `duration` runs once written: cut at ``maximumDuration`` when it's longer.
    func writtenDuration(of duration: Duration) -> Duration {
        maximumDuration.map { min(duration, $0) } ?? duration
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

    // The settings' rules, checked as they're created and whenever one is changed.

    private static func checkDimension(_ dimension: Int) {
        precondition(dimension > 0, "A video's maximum dimension must be larger than zero")
    }

    private static func checkBitRate(_ bitRate: Int) {
        precondition(bitRate > 0, "Bit rates must be larger than zero")
    }

    private static func checkDuration(_ duration: Duration?) {
        precondition(duration.map { $0 > .zero } ?? true, "A maximum duration must be longer than zero")
    }
}

extension VideoCodec {
    /// The codec's name, for logs.
    var logName: String {
        switch self {
        case .h264: "H.264"
        case .hevc: "HEVC"
        }
    }
}
