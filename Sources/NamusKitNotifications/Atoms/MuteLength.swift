import Foundation
import NamusKitCore

/// How long a mute lasts: for a while, or until it's unmuted.
///
/// A ``MuteList`` mutes a thread or a person for the length the person chooses. ``standardChoices`` are the lengths to
/// offer by default, shortest first: 8 hours, 1 week and always. An app offers its own lengths instead, if it likes.
///
/// ```swift
/// try mutes.mute("chat-7", for: .eightHours)
/// try mutes.mute("chat-8", for: MuteLength(.seconds(15 * 60)))
/// try mutes.mute("chat-9")             // always: until it's unmuted
/// ```
///
/// Pure value code: it doesn't log, and the list logs the mutes made with it.
public struct MuteLength: Sendable, Hashable {
    /// How long the mute lasts; nil for one that lasts until it's unmuted.
    public let duration: Duration?

    /// A mute that lasts `duration`. One of no time, or less, ends as it starts: muting for it unmutes.
    public init(_ duration: Duration) {
        self.duration = duration
    }

    private init(untilUnmuted: Void) {
        duration = nil
    }

    /// A mute that lasts until it's unmuted.
    public static let always = MuteLength(untilUnmuted: ())

    /// A mute for 8 hours.
    public static let eightHours = MuteLength(.seconds(8 * 60 * 60))

    /// A mute for 1 week: seven days of 24 hours.
    public static let oneWeek = MuteLength(.seconds(7 * 24 * 60 * 60))

    /// The lengths to offer by default, shortest first: ``eightHours``, ``oneWeek`` and ``always``.
    public static let standardChoices: [MuteLength] = [.eightHours, .oneWeek, .always]

    /// When a mute of this length that starts at `start` ends: `Date.distantFuture` for one that lasts until it's
    /// unmuted.
    func end(startingAt start: Date) -> Date {
        guard let duration else { return .distantFuture }
        return start.addingTimeInterval(duration.timeInterval)
    }
}
