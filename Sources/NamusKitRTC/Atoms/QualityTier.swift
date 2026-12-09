/// How much a call sends, from voice alone on the weakest link to a sharp picture: the tiers an app chooses from, by
/// the person's data setting or the link's measured bandwidth.
///
/// Each tier is an ``AudioEncoding`` and, above the two voice tiers (``lowest`` and ``voice``), a ``VideoEncoding``.
/// Every picture is 16:9, so a change of tier never changes its shape on the other side. Tiers compare by how much
/// they send.
///
/// ```swift
/// let tier = QualityTier.highest(fitting: quality.availableOutgoingBitrate ?? 0)
/// ```
public enum QualityTier: Int, Sendable, Hashable, CaseIterable, Comparable {
    /// Voice alone, as little as stays clear, for the weakest links: Opus at 6 kbps in 120 ms packets, about 10 kbit/s
    /// with every header, one small packet every 400 ms in silence. No video.
    case lowest
    /// The second-lowest tier, and the last with no video: clear voice at 12 kbps in 60 ms packets, sent with
    /// redundant audio.
    case voice
    /// Voice as ``voice`` and a tiny picture: 160×90 at 8 frames a second, 50 kbps.
    case veryLow
    /// Voice at 12 kbps in 60 ms packets, repaired by Opus's own FEC, and a small smooth picture: 320×180 at 15
    /// frames a second, 150 kbps.
    case low
    /// Full voice at 24 kbps and a medium picture: 640×360 at 30 frames a second, 600 kbps.
    case normal
    /// Voice at 32 kbps and a sharp picture: 1280×720 at 30 frames a second, up to 2.5 Mbit/s.
    case high

    /// Whether `lhs` sends less than `rhs`.
    public static func < (lhs: QualityTier, rhs: QualityTier) -> Bool {
        lhs.rawValue < rhs.rawValue
    }

    /// The voice's encoding, before what the other side's decoder can do adjusts it.
    public var audio: AudioEncoding {
        switch self {
        case .lowest:
            AudioEncoding(
                bitrate: 6_000,
                packetTime: .milliseconds(120),
                maximumPacketTime: .milliseconds(120),
                adaptsPacketTime: false
            )
        case .voice, .veryLow:
            AudioEncoding(bitrate: 12_000, packetTime: .milliseconds(60), sendsRedundantAudio: true)
        case .low:
            AudioEncoding(bitrate: 12_000, packetTime: .milliseconds(60))
        case .normal:
            AudioEncoding(bitrate: 24_000, sendsRedundantAudio: true)
        case .high:
            AudioEncoding(bitrate: 32_000, sendsRedundantAudio: true)
        }
    }

    /// The video's encoding, or nil where the tier pauses video.
    public var video: VideoEncoding? {
        switch self {
        case .lowest, .voice: nil
        case .veryLow: VideoEncoding(bitrate: 50_000, width: 160, height: 90, framesPerSecond: 8)
        case .low: VideoEncoding(bitrate: 150_000, width: 320, height: 180, framesPerSecond: 15)
        case .normal: VideoEncoding(bitrate: 600_000, width: 640, height: 360, framesPerSecond: 30)
        case .high: VideoEncoding(bitrate: 2_500_000, width: 1280, height: 720, framesPerSecond: 30)
        }
    }

    /// Whether the tier is low enough for Opus's deep redundancy to pay for itself: from ``low`` down, where a lost
    /// packet costs most and DRED repairs it in a few bytes.
    public var allowsDeepRedundancy: Bool {
        self <= .low
    }

    /// The least bandwidth, in bits a second, the tier is meant for: what its voice, its picture and their headers
    /// need, with room to spare.
    public var minimumBandwidth: Int {
        switch self {
        case .lowest: 0
        case .voice: 32_000
        case .veryLow: 100_000
        case .low: 200_000
        case .normal: 700_000
        case .high: 1_000_000
        }
    }

    /// The highest tier a link of `bitsPerSecond` carries, by each tier's ``minimumBandwidth``; ``lowest`` for none.
    public static func highest(fitting bitsPerSecond: Int) -> QualityTier {
        allCases.last { $0.minimumBandwidth <= bitsPerSecond } ?? .lowest
    }
}

extension QualityTier {
    /// The tier's name, for logs.
    var logName: String {
        switch self {
        case .lowest: "lowest"
        case .voice: "voice"
        case .veryLow: "veryLow"
        case .low: "low"
        case .normal: "normal"
        case .high: "high"
        }
    }
}
