/// How a call's voice goes out in Opus: its bitrate, packet length and loss repair.
///
/// A ``QualityTier`` gives the encoding for its bandwidth;
/// ``CodecPreferences/audioEncoding(negotiatedFeatures:peerTakesRedundantAudio:)`` adjusts it for what the other
/// side's decoder can do. An engine applies it to its audio sender.
public struct AudioEncoding: Sendable, Hashable {
    /// The most Opus sends, in bits a second: 12 000 is clear speech, 32 000 WebRTC's default.
    public var bitrate: Int
    /// How much audio each packet carries. Every packet's headers weigh about as much as 20 ms of 12 kbps voice, so a
    /// slow link puts more in each, for a little more delay.
    public var packetTime: Duration
    /// The most audio one packet may carry (`a=maxptime`).
    public var maximumPacketTime: Duration
    /// Whether the engine may lengthen packets on a slow link by itself. WebRTC's adaptation holds Opus at 16 kbps or
    /// more, so it's off where the encoding asks for less.
    public var adaptsPacketTime: Bool
    /// Whether each packet carries a rough copy of the one before (Opus's in-band FEC), which Opus spends bits on only
    /// while packets are lost, and only above about 12 kbps.
    public var usesInbandFEC: Bool
    /// Whether silence goes as one small packet every 400 ms instead of full packets (DTX).
    public var usesDTX: Bool
    /// Whether each packet also carries the one before as redundant audio (RED, RFC 2198): twice the voice data, for
    /// fewer gaps on a lossy link.
    public var sendsRedundantAudio: Bool
    /// Whether Opus codes wideband speech even at a bitrate where it would pick narrowband: worth it only when the
    /// other side's decoder enhances low-bitrate speech (``CodecFeature/Role/speechEnhancement``).
    public var prefersWideband: Bool
    /// Whether packets carry Opus's deep redundancy (DRED), from which a decoder that supports it rebuilds lost
    /// packets (``CodecFeature/Role/lostPacketRecovery``).
    public var usesDeepRedundancy: Bool

    /// Creates an encoding.
    public init(
        bitrate: Int,
        packetTime: Duration = .milliseconds(20),
        maximumPacketTime: Duration = .milliseconds(60),
        adaptsPacketTime: Bool = true,
        usesInbandFEC: Bool = true,
        usesDTX: Bool = true,
        sendsRedundantAudio: Bool = false,
        prefersWideband: Bool = false,
        usesDeepRedundancy: Bool = false
    ) {
        self.bitrate = bitrate
        self.packetTime = packetTime
        self.maximumPacketTime = maximumPacketTime
        self.adaptsPacketTime = adaptsPacketTime
        self.usesInbandFEC = usesInbandFEC
        self.usesDTX = usesDTX
        self.sendsRedundantAudio = sendsRedundantAudio
        self.prefersWideband = prefersWideband
        self.usesDeepRedundancy = usesDeepRedundancy
    }
}

/// How a call's video goes out: the most it sends and the picture's size and frame rate.
public struct VideoEncoding: Sendable, Hashable {
    /// The most the video sends, in bits a second.
    public var bitrate: Int
    /// The picture's width, in pixels.
    public var width: Int
    /// The picture's height, in pixels.
    public var height: Int
    /// The most frames a second.
    public var framesPerSecond: Int

    /// Creates an encoding.
    public init(bitrate: Int, width: Int, height: Int, framesPerSecond: Int) {
        self.bitrate = bitrate
        self.width = width
        self.height = height
        self.framesPerSecond = framesPerSecond
    }
}
