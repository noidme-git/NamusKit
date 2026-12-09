/// An extension a device's Opus decoder supports beyond the standard, said in its own session descriptions as a format
/// parameter whose name starts with `x-`, such as `x-example-dred=1`.
///
/// A WebRTC engine ignores format parameters it doesn't know, so a feature can be offered to every peer: one that
/// doesn't say it back simply never gets it. That's how new behaviour is negotiated and older peers keep working.
/// The app names its own parameters; the ``role`` says what the kit does once both sides have one.
public struct CodecFeature: Sendable, Hashable {
    /// What a feature lets the other side do.
    public enum Role: Sendable, Hashable {
        /// The decoder enhances low-bitrate speech (as Opus's NoLACE does), so the sender codes wideband speech even
        /// at the lowest tier.
        case speechEnhancement
        /// The decoder rebuilds lost packets from Opus's deep redundancy (DRED), so the sender adds it at low tiers.
        case lostPacketRecovery
        /// Anything else the app negotiates: the kit says it and reads it back, and the app decides.
        case other
    }

    /// The format parameter's name, such as `x-example-dred`.
    public let parameter: String
    /// What the feature lets the other side do.
    public let role: Role

    /// Creates a feature, or nil when `parameter` doesn't start with `x-` or holds anything but lower-case letters,
    /// digits and hyphens, or is longer than 64 characters.
    public init?(parameter: String, role: Role = .other) {
        guard parameter.hasPrefix("x-"), parameter.count > 2, parameter.count <= 64,
              parameter.allSatisfy({ ($0.isASCII && ($0.isLowercase || $0.isNumber)) || $0 == "-" }) else { return nil }
        self.parameter = parameter
        self.role = role
    }

    /// The parameter as it goes on a format line: `x-example-dred=1`.
    var formatParameter: String {
        parameter + "=1"
    }
}

/// How a call wants its codecs: the tier it sends at, and the extensions this device's decoder supports.
///
/// A ``DescriptionTuner`` writes them into each offer and answer.
public struct CodecPreferences: Sendable, Hashable {
    /// The tier this device sends at, and asks to be sent at.
    public var tier: QualityTier
    /// The extensions this device's decoder supports, said in its own descriptions. Leave it empty for a WebRTC build
    /// without any.
    public var features: Set<CodecFeature>

    /// Creates preferences.
    ///
    /// - Parameters:
    ///   - tier: The tier to send at; ``QualityTier/normal`` by default.
    ///   - features: The extensions this device's decoder supports; none by default.
    public init(tier: QualityTier = .normal, features: Set<CodecFeature> = []) {
        self.tier = tier
        self.features = features
    }

    /// The voice's encoding at ``tier``, adjusted for the other side.
    ///
    /// - Parameters:
    ///   - negotiatedFeatures: The features both sides said (``DescriptionTuner/negotiatedFeatures(in:)``).
    ///   - peerTakesRedundantAudio: Whether the other side's description lists redundant audio ahead of Opus
    ///     (``DescriptionTuner/listsRedundantAudioFirst(_:)``): a peer that asks for none is sent none.
    public func audioEncoding(negotiatedFeatures: Set<CodecFeature>, peerTakesRedundantAudio: Bool) -> AudioEncoding {
        var encoding = tier.audio
        let roles = Set(negotiatedFeatures.map(\.role))
        encoding.sendsRedundantAudio = encoding.sendsRedundantAudio && peerTakesRedundantAudio
        encoding.prefersWideband = tier == .lowest && roles.contains(.speechEnhancement)
        encoding.usesDeepRedundancy = tier.allowsDeepRedundancy && roles.contains(.lostPacketRecovery)
        return encoding
    }
}
