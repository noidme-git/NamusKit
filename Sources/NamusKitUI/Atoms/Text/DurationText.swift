import SwiftUI

/// A length of time, "0:42" or "1:01:00", or the time running since a date, as a call or a recording shows it.
///
/// The digits are all one width, so a running time doesn't jiggle; the font and colour are the text's around it, so
/// give it a role with `textRole(_:)`. A running time counts on its own without drawing the view again, and stops at
/// `pausedAt` when the app pauses it. A length under a second reads "0:00", and a time that starts later, as a clock
/// that's ahead can make it, reads "0:00" until its start, then counts from there.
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
///
/// - Made of: `Text` formatting the time with digits all one width, in a `TimelineView` while it runs.
/// - Used by: ``CallHeader``, ``MediaControls``, ``MediaThumbnail``, ``OngoingBar``, ``PhotoSlotGrid``, ``QuoteBlock``,
///   ``CaptureControls``' time recorded,
///   ``RecordingBar``, ``ThreadRow``, ``VoiceClipPlayer``, and an app's voice clips, calls and recordings.
public struct DurationText: View {
    private let content: DurationContent
    /// What VoiceOver calls the time, with the time as its value; nil where the time is read alone.
    private var spokenName: LocalizedStringResource?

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

    /// Creates the text of `content`, which VoiceOver reads as `spokenName` with the time as its value, such as
    /// "Recording" and "12 seconds": for a view that times something it names in the kit's words.
    init(_ content: DurationContent, spokenName: LocalizedStringResource) {
        self.content = content
        self.spokenName = spokenName
    }

    @Environment(\.accessibilityVoiceOverEnabled) private var isVoiceOverRunning

    /// The time.
    public var body: some View {
        TimelineView(DurationSchedule(content, readsEachSecond: isVoiceOverRunning)) { context in
            DurationFormat.text(of: DurationFormat.shown(content, now: context.date))
                .monospacedDigit()
                .viewAccessibility(DurationFormat.accessibility(content, now: context.date, name: spokenName))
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

    /// When a running time that starts after `now` starts counting; nil for one that's counting already, paused or a
    /// length.
    func countingStart(after now: Date) -> Date? {
        if case .running(let start, pausedAt: nil) = self, start > now { start } else { nil }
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

    /// What `content` shows at `now`: the system counting from its start once a running time has started, and
    /// otherwise the fixed length it reads, so what shows and what VoiceOver reads never differ.
    static func shown(_ content: DurationContent, now: Date) -> DurationShown {
        if case .running(let start, pausedAt: nil) = content, start <= now {
            .counting(from: start)
        } else {
            .fixed(content.elapsed(at: now))
        }
    }

    /// The text of `shown`: a fixed length in its style, or a time the system counts.
    static func text(of shown: DurationShown) -> Text {
        switch shown {
        case .fixed(let elapsed):
            Text(elapsed, format: shownStyle(elapsed))
        case .counting(let start):
            Text(timerInterval: start...Date.distantFuture, countsDown: false, showsHours: true)
        }
    }

    /// The words VoiceOver reads for `content` at `now`: the time, as "4 minutes, 32 seconds".
    static func spokenWords(_ content: DurationContent, now: Date) -> ViewAccessibility.Words {
        .formatted(content.elapsed(at: now), format: spokenStyle)
    }

    /// What VoiceOver reads for `content` at `now`: the time in words, or, with a `name`, the name with the time as
    /// its value; a counting time updates often.
    static func accessibility(
        _ content: DurationContent,
        now: Date,
        name: LocalizedStringResource? = nil
    ) -> ViewAccessibility {
        let time = spokenWords(content, now: now)
        let traits: AccessibilityTraits = content.isCounting ? .updatesFrequently : []
        return if let name {
            .reading(.kit(name), value: time, traits: traits)
        } else {
            .reading(time, traits: traits)
        }
    }

    /// How the time still to play is shown, as a player shows it after its position: the reader's minus sign before
    /// the time, "-0:50", in the shown style, whole seconds rounded down as every length shows; less than zero reads
    /// as none. A player works out the time still to play in whole seconds, so it and the time played add up to the
    /// length shown.
    struct RemainingStyle: FormatStyle {
        /// The locale the time is written in.
        var locale: Locale

        /// The style, in `locale`.
        init(locale: Locale = .autoupdatingCurrent) {
            self.locale = locale
        }

        /// "-0:50": `remaining`, in whole seconds rounded down, after the locale's minus sign.
        func format(_ remaining: Duration) -> String {
            let left = max(remaining, .zero)
            return minusSign + DurationFormat.shownStyle(left).locale(locale).format(left)
        }

        /// The style, writing in `locale`.
        func locale(_ locale: Locale) -> RemainingStyle {
            RemainingStyle(locale: locale)
        }

        /// The minus sign `locale` writes before a number.
        private var minusSign: String {
            let formatter = NumberFormatter()
            formatter.locale = locale
            return formatter.minusSign ?? "-"
        }
    }
}

/// What a duration's view shows at a moment: a fixed length, or a time the system counts from its start.
enum DurationShown: Hashable {
    /// A length that doesn't change while it shows: a clip's, a paused time's, or "0:00" before a time starts.
    case fixed(Duration)
    /// The time since a start, counted by the system.
    case counting(from: Date)
}

/// When a duration's view updates: once for a length or a paused time, whose text never changes; once more when a
/// time set to start later starts, so it counts from its start; and for a counting time, whose digits the system
/// counts, each second while VoiceOver runs, so the words it reads on focus are current.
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
        Entries(
            upcoming: startDate,
            step: content.isCounting && readsEachSecond ? 1 : nil,
            countingStart: content.countingStart(after: startDate)
        )
    }

    /// A start, then a date each `step` seconds after it while there's a step, with the moment a time starts
    /// counting in its place among them.
    struct Entries: Sequence, IteratorProtocol {
        /// The next date of the steps.
        var upcoming: Date?
        /// The seconds between updates; nil for none after the start.
        let step: TimeInterval?
        /// When a time set to start later starts counting; nil once it's returned, or when there's none.
        var countingStart: Date?

        mutating func next() -> Date? {
            if let start = countingStart, upcoming.map({ start <= $0 }) ?? true {
                countingStart = nil
                if start != upcoming {
                    return start
                }
            }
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
