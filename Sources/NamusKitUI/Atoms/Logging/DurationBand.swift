import Foundation

/// A length of time as the log writes it: a band, never the exact length, so a recording, a clip, a seek or a call
/// is never logged to the second. Pure value code: it writes nothing to the log.
enum DurationBand: String, CaseIterable {
    /// Less than 10 seconds.
    case underTenSeconds
    /// From 10 seconds to less than a minute.
    case underOneMinute
    /// From a minute to less than 5 minutes.
    case underFiveMinutes
    /// 5 minutes or more.
    case longer

    /// The band `seconds` falls in.
    init(seconds: Int) {
        switch seconds {
        case ..<10: self = .underTenSeconds
        case ..<60: self = .underOneMinute
        case ..<300: self = .underFiveMinutes
        default: self = .longer
        }
    }
}
