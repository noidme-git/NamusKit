import FoundationModels

/// Whether a generative model can respond right now, and if it can't, why.
///
/// Availability changes while an app runs: the model downloads after the person turns the feature on, and the
/// system can remove it again to free storage. Read it when you're about to offer a feature, not once at launch.
public enum ModelAvailability: Sendable, Hashable {
    /// The model is ready to respond.
    case available
    /// The model can't respond, for the given reason.
    case unavailable(Reason)

    /// Why a model can't respond.
    public enum Reason: Sendable, Hashable, CaseIterable {
        /// This device can't run the model. That won't change, so don't offer the feature.
        case deviceNotEligible
        /// The person hasn't turned on Apple Intelligence in Settings.
        case notEnabled
        /// The model is still downloading, or the device is short of storage for it. Ask again later.
        case modelNotReady
        /// A reason this kit doesn't know yet, from a newer system.
        case other
    }

    /// Whether the model is ready to respond.
    public var isAvailable: Bool {
        self == .available
    }
}

extension ModelAvailability {
    /// The availability the Foundation Models framework reports, in this kit's terms.
    init(_ availability: SystemLanguageModel.Availability) {
        switch availability {
        case .available:
            self = .available
        case .unavailable(let reason):
            self = .unavailable(Reason(reason))
        }
    }
}

extension ModelAvailability.Reason {
    /// The reason the Foundation Models framework gives, in this kit's terms.
    init(_ reason: SystemLanguageModel.Availability.UnavailableReason) {
        switch reason {
        case .deviceNotEligible:
            self = .deviceNotEligible
        case .appleIntelligenceNotEnabled:
            self = .notEnabled
        case .modelNotReady:
            self = .modelNotReady
        @unknown default:
            self = .other
        }
    }
}
