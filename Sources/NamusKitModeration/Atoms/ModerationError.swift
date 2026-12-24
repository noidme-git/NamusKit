import NamusKitCore

/// What goes wrong in reporting and moderation.
///
/// A log writes one as its type and case name only, never a value it carries. Pure value code: it doesn't log.
public enum ModerationError: Error, Sendable, Hashable {
    /// The operator can't be reached, or offers no moderation.
    case unavailable
    /// The operator turned the request down.
    case refused
    /// The operator asks for fewer requests: try again after `retryAfter`, or later when it names no wait.
    case rateLimited(retryAfter: Duration?)
    /// A catalogue breaks its rules or its limits, or lacks a reason the app requires.
    case invalidCatalogue
    /// A report names a reason the catalogue doesn't have.
    case unknownReason
    /// The thing is there already, such as a report filed twice.
    case duplicate
    /// A list holds as many entries as it may.
    case listFull
    /// The store couldn't read or write.
    case storeFailed
    /// A report holds more than its limits allow: details or contact too long, or too many links or pieces of
    /// evidence.
    case invalidReport
}

extension ModerationError: LoggableError {
    /// The type and case name, and nothing the case carries.
    public var logDescription: String {
        switch self {
        case .unavailable: "ModerationError.unavailable"
        case .refused: "ModerationError.refused"
        case .rateLimited: "ModerationError.rateLimited"
        case .invalidCatalogue: "ModerationError.invalidCatalogue"
        case .unknownReason: "ModerationError.unknownReason"
        case .duplicate: "ModerationError.duplicate"
        case .listFull: "ModerationError.listFull"
        case .storeFailed: "ModerationError.storeFailed"
        case .invalidReport: "ModerationError.invalidReport"
        }
    }
}
