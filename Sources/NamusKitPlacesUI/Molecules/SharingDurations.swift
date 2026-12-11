import Foundation
import SwiftUI

/// The durations a share sheet offers for a live location, the one it starts on, and the longest a share may run,
/// extensions included.
///
/// ```swift
/// let durations = SharingDurations(choices: [.seconds(15 * 60), .seconds(60 * 60), .seconds(8 * 60 * 60)])
/// ForEach(durations.choices, id: \.self) { choice in
///     Button { model.selectDuration(choice) } label: { SharingDurations.title(for: choice) }
/// }
/// ```
///
/// A policy is checked once, where it's made, and can't change after, so every sheet that has one offers durations
/// that make sense.
public struct SharingDurations: Sendable, Hashable {
    /// The durations offered, shortest first, each once.
    public let choices: [Duration]
    /// The duration the sheet starts on: one of ``choices``.
    public let defaultChoice: Duration
    /// The longest a share may run from now: an extension never takes its end further than this from the moment it's
    /// asked for.
    public let maximum: Duration

    /// Creates the durations a share sheet offers.
    ///
    /// - Parameters:
    ///   - choices: The durations offered, in any order: 15 minutes, an hour and 8 hours by default.
    ///   - defaultChoice: The one the sheet starts on; the shortest by default, which shares the least.
    ///   - maximum: The longest a share may run from now, extensions included; the longest choice by default.
    /// - Precondition: `choices` isn't empty and each is longer than zero; `defaultChoice` is one of them; `maximum` is
    ///   at least the longest.
    public init(
        choices: [Duration] = [.seconds(15 * 60), .seconds(60 * 60), .seconds(8 * 60 * 60)],
        defaultChoice: Duration? = nil,
        maximum: Duration? = nil
    ) {
        let sorted = Array(Set(choices)).sorted()
        precondition(!sorted.isEmpty, "A share sheet offers at least one duration.")
        precondition(sorted.allSatisfy { $0 > .zero }, "A share runs for longer than zero.")
        let defaultChoice = defaultChoice ?? sorted[0]
        precondition(sorted.contains(defaultChoice), "The default duration is one of those offered.")
        let maximum = maximum ?? sorted[sorted.count - 1]
        precondition(maximum >= sorted[sorted.count - 1], "The maximum is at least the longest duration offered.")
        self.choices = sorted
        self.defaultChoice = defaultChoice
        self.maximum = maximum
    }

    /// The durations the kit's share sheets offer unless told otherwise: 15 minutes, an hour and 8 hours, starting on
    /// 15 minutes.
    public static let standard = SharingDurations()

    /// Whether the sheet offers `duration`.
    public func offers(_ duration: Duration) -> Bool {
        choices.contains(duration)
    }

    /// The durations that extend a share ending at `end` by their whole length at `now`, without taking it past the
    /// ``maximum`` from now: what an "Add time" menu offers. Empty when the share runs as long as it may already.
    public func extensionChoices(forShareEndingAt end: Date, now: Date) -> [Duration] {
        let latest = now.adding(maximum)
        return choices.filter { end.adding($0) <= latest }
    }

    /// The end of a share ending at `end` once it's extended by `duration` at `now`: later by `duration`, and no later
    /// than the ``maximum`` from now. Nil when the sheet doesn't offer `duration`, or the share can't run any longer.
    ///
    /// It counts from the share's end, not from now, so extending adds the time the person chose; an end that has
    /// passed counts from now.
    public func extendedEnd(of end: Date, by duration: Duration, now: Date) -> Date? {
        guard offers(duration) else { return nil }
        let extended = min(max(end, now).adding(duration), now.adding(maximum))
        return extended > end ? extended : nil
    }

    /// The words a share sheet shows for `duration`: "15 minutes", "1 hour", "8 hours".
    public static func title(for duration: Duration) -> Text {
        Words.duration(duration)
    }
}
