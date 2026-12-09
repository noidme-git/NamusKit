/// How well a call's connection carries it, from poor to excellent, as a screen shows it in bars.
///
/// The app measures its connection and tells a ``CallScreenModel``, which shows a change only once it has lasted (see
/// ``ConnectionQualityPolicy``), so one bad second neither shows a warning nor hides it.
public enum ConnectionQuality: Int, Sendable, Hashable, CaseIterable, Comparable {
    /// Weak: the call may break up. Screens warn the person.
    case poor = 1
    /// Usable, with delay or loss the person may notice.
    case fair
    /// Clear.
    case good
    /// Clear, with hardly any delay or loss.
    case excellent

    /// How many of four bars the quality lights: one for poor, four for excellent.
    public var bars: Int {
        rawValue
    }

    /// Whether the connection is weak enough to warn the person.
    public var isWeak: Bool {
        self == .poor
    }

    /// Whether `lhs` is worse than `rhs`.
    public static func < (lhs: ConnectionQuality, rhs: ConnectionQuality) -> Bool {
        lhs.rawValue < rhs.rawValue
    }

    /// The quality's name, for logs.
    var logName: String {
        switch self {
        case .poor: "poor"
        case .fair: "fair"
        case .good: "good"
        case .excellent: "excellent"
        }
    }
}
