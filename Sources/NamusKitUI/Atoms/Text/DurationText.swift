import SwiftUI

/// A length of time, "0:42" or "1:01:00", or the time running since a date, as a call or a recording shows it.
///
/// The digits are all one width, so a running time doesn't jiggle; the font and colour are the text's around it, so
/// give it a role with `textRole(_:)`. A running time counts on its own without drawing the view again, and stops at
/// `pausedAt` when the app pauses it. A length under a second reads "0:00", and one in the future reads as none.
///
/// ```swift
/// DurationText(.seconds(42))                          // 0:42, a voice clip's length
/// DurationText(since: call.connectedAt)               // a call's time, counting
/// DurationText(since: recording.start, pausedAt: now) // a paused recording
/// ```
///
/// - States: a length, a running time, and a paused one.
/// - VoiceOver reads the time in words, such as "4 minutes, 32 seconds". A running time is marked as one that
///   updates often, so VoiceOver reads it when it's focused rather than announcing each second.
///
/// Don't use it for a countdown to an end; ``CountdownText`` counts down and says when it ends. It only draws, and
/// writes nothing to the log: a length is never logged.
public struct DurationText: View {
    private let content: DurationContent

    /// Creates the text of a length of time, such as a voice clip's.
    ///
    /// - Parameter duration: The length; less than zero reads as none.
    public init(_ duration: Duration) {
        content = .length(duration)
    }

    /// Creates the text of the time running since `start`, such as a call's.
    ///
    /// - Parameters:
    ///   - start: When the time began, as the app knows it.
    ///   - pausedAt: When the app paused it, such as a recording on hold; nil while it runs.
    public init(since start: Date, pausedAt: Date? = nil) {
        content = .running(since: start, pausedAt: pausedAt)
    }

    @Environment(\.accessibilityVoiceOverEnabled) private var isVoiceOverRunning

    /// The time.
    public var body: some View {
        TimelineView(DurationSchedule(content, readsEachSecond: isVoiceOverRunning)) { context in
            DurationFormat.text(content, now: context.date)
                .monospacedDigit()
                .accessibilityReading(DurationFormat.reading(content, now: context.date))
        }
    }
}

/// What a ``DurationText`` shows: a length, or a time running since a date, perhaps paused.
enum DurationContent: Hashable {
    /// A length of time.
    case length(Duration)
    /// The time since `since`, stopped at `pausedAt` when it's paused.
    case running(since: Date, pausedAt: Date?)

    /// Whether the time counts on its own: running, and not paused.
    var isCounting: Bool {
        if case .running(_, pausedAt: nil) = self { true } else { false }
    }

    /// The length shown at `now`: never less than zero, and whole seconds, rounded down.
    func elapsed(at now: Date) -> Duration {
        let seconds: Double = switch self {
        case .length(let duration): Double(duration.components.seconds)
        case .running(let start, let pausedAt): (pausedAt ?? now).timeIntervalSince(start).rounded(.down)
        }
        return .seconds(max(seconds, 0))
    }
}

/// How the kit writes a length of time: the one owner of its formats, shown and spoken.
enum DurationFormat {
    /// The style a length is read in by VoiceOver: hours, minutes and seconds in words, "4 minutes, 32 seconds".
    static let spokenStyle = Duration.UnitsFormatStyle(
        allowedUnits: [.hours, .minutes, .seconds],
        width: .wide,
        fractionalPart: .hide(rounded: .down)
    )

    /// The style a length is shown in: minutes and seconds, "0:42", or with hours from an hour, "1:01:00".
    static func shownStyle(_ duration: Duration) -> Duration.TimeFormatStyle {
        let pattern: Duration.TimeFormatStyle.Pattern = duration >= .seconds(60 * 60)
            ? .hourMinuteSecond(padHourToLength: 1, roundFractionalSeconds: .down)
            : .minuteSecond(padMinuteToLength: 1, roundFractionalSeconds: .down)
        return Duration.TimeFormatStyle(pattern: pattern)
    }

    /// What `content` shows at `now`: a length in its style, or a running time the system counts.
    static func text(_ content: DurationContent, now: Date) -> Text {
        switch content {
        case .length:
            let elapsed = content.elapsed(at: now)
            return Text(elapsed, format: shownStyle(elapsed))
        case .running(let start, let pausedAt):
            return Text(
                timerInterval: min(start, now)...Date.distantFuture,
                pauseTime: pausedAt,
                countsDown: false,
                showsHours: true
            )
        }
    }

    /// What VoiceOver reads for `content` at `now`: the time in words; a counting time updates often.
    static func reading(_ content: DurationContent, now: Date) -> AccessibilityReading {
        AccessibilityReading(
            label: .duration(content.elapsed(at: now), spokenStyle),
            traits: content.isCounting ? .updatesFrequently : []
        )
    }
}

/// When a duration's view updates: once for a length or a paused time, whose text never changes; and for a counting
/// time, whose digits the system counts, each second while VoiceOver runs, so the words it reads on focus are
/// current.
struct DurationSchedule: TimelineSchedule {
    /// What the view shows.
    let content: DurationContent
    /// Whether VoiceOver is running.
    let readsEachSecond: Bool

    /// The schedule of `content`, with VoiceOver running or not.
    init(_ content: DurationContent, readsEachSecond: Bool) {
        self.content = content
        self.readsEachSecond = readsEachSecond
    }

    /// The dates from `startDate`.
    func entries(from startDate: Date, mode: TimelineScheduleMode) -> Entries {
        Entries(upcoming: startDate, step: content.isCounting && readsEachSecond ? 1 : nil)
    }

    /// A start, then a date each `step` seconds after it while there's a step.
    struct Entries: Sequence, IteratorProtocol {
        /// The date the next call returns.
        var upcoming: Date?
        /// The seconds between updates; nil for none after the start.
        let step: TimeInterval?

        mutating func next() -> Date? {
            guard let date = upcoming else { return nil }
            upcoming = step.map { date.addingTimeInterval($0) }
            return date
        }
    }
}

#Preview("Duration text") {
    @Previewable @State var start = Date.now.addingTimeInterval(-272)
    ThemesPreview {
        VStack(alignment: .leading) {
            DurationText(.seconds(42))
            DurationText(.seconds(3_660))
            DurationText(since: start)
            DurationText(since: start, pausedAt: start.addingTimeInterval(90))
        }
        .textRole(.secondary)
    }
}
