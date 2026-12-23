import Foundation

/// When messages from one author run together, so their bubbles join: a tail on the run's first message, and tighter
/// corners inside it.
///
/// A message continues the run of the one before it when the same author wrote both, in the same direction, on the
/// same day of history in the calendar given, and, when the policy sets a ``maximumGap``, no longer after it in history
/// than that. Their ``MessageRecord/historyDate``s decide, not their authors' clocks. A deleted message still belongs
/// to its author's run. The timeline also breaks a run at its unread line.
///
/// ```swift
/// let policy = RunPolicy(maximumGap: .seconds(5 * 60))   // a pause of over five minutes starts a new run
/// ```
public struct RunPolicy: Sendable, Hashable {
    /// The longest pause between two messages of one run, or nil, the default, for no limit within a day.
    public var maximumGap: Duration?

    /// Creates a policy.
    ///
    /// - Parameter maximumGap: The longest pause between two messages of one run, or nil, the default, for no limit
    ///   within a day.
    public init(maximumGap: Duration? = nil) {
        self.maximumGap = maximumGap
    }

    /// Whether `next` continues the run of `previous`, the message just before it.
    ///
    /// - Parameters:
    ///   - previous: The message just before.
    ///   - next: The message that may continue its run.
    ///   - calendar: The calendar whose days break runs.
    public func continues(_ previous: MessageRecord, with next: MessageRecord, in calendar: Calendar) -> Bool {
        guard previous.key.author == next.key.author,
              previous.direction == next.direction,
              calendar.isDate(previous.historyDate, inSameDayAs: next.historyDate)
        else { return false }
        guard let maximumGap else { return true }
        let gap = Duration.seconds(abs(next.historyDate.timeIntervalSince(previous.historyDate)))
        return gap <= maximumGap
    }
}
