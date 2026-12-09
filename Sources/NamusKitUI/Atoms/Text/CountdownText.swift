import NamusKitCore
import SwiftUI

/// The time left until a date the app gives, counting down: "2:14:09", then in the warning's colour in the last
/// hour, then the app's words for the end, such as "Ended".
///
/// The countdown shows only the end it's given: it never makes one up, never restarts, and never moves an end to
/// hurry anyone. The system counts the seconds without drawing the view again; the view updates once a minute, for
/// VoiceOver, which reads the time left in words, such as "2 hours, 14 minutes left", and at each change of phase.
///
/// It writes to the log under "ui.countdown", at debug: its phase as it appears, and each change of phase, never its
/// ticks or its end.
///
/// ```swift
/// CountdownText(until: sale.end, endedText: Text("Sale ended"))
/// ```
public struct CountdownText: View {
    private let end: Date
    private let endedText: Text

    /// Creates a countdown.
    ///
    /// - Parameters:
    ///   - end: When the time runs out, as the app knows it.
    ///   - endedText: What shows once it has, in the app's words, such as "Ended".
    public init(until end: Date, endedText: Text) {
        self.end = end
        self.endedText = endedText
    }

    /// The countdown.
    public var body: some View {
        TimelineView(CountdownSchedule(end: end)) { context in
            CountdownFace(now: context.date, end: end, endedText: endedText)
        }
    }
}

/// Where a countdown is.
enum CountdownPhase: String, Sendable, Hashable, CaseIterable {
    /// More than ``endingSoonInterval`` left.
    case running
    /// Less than ``endingSoonInterval`` left, but some.
    case endingSoon
    /// No time left.
    case ended

    /// How long before the end a countdown shows it's ending soon.
    static let endingSoonInterval: TimeInterval = 60 * 60

    /// The phase at `now` of a countdown to `end`.
    init(now: Date, end: Date) {
        let left = end.timeIntervalSince(now)
        if left <= 0 {
            self = .ended
        } else if left <= Self.endingSoonInterval {
            self = .endingSoon
        } else {
            self = .running
        }
    }

    /// The colour of the time left in `palette`.
    func color<Value>(in palette: Palette<Value>) -> Value {
        switch self {
        case .running: palette.primaryText
        case .endingSoon: palette.warning.text
        case .ended: palette.secondaryText
        }
    }
}

/// When a countdown's view updates: now, then each whole minute before the end, which takes in the start of the last
/// hour, then the end itself.
///
/// The minutes are counted back from the end, so VoiceOver's minutes left change as the shown time does.
struct CountdownSchedule: TimelineSchedule {
    /// When the time runs out.
    let end: Date

    /// The dates from `startDate`.
    func entries(from startDate: Date, mode: TimelineScheduleMode) -> Entries {
        Entries(upcoming: startDate, end: end)
    }

    /// The update after `date`, or nil once the end has passed.
    static func update(after date: Date, end: Date) -> Date? {
        let left = end.timeIntervalSince(date)
        guard left > 0 else { return nil }
        let minutesBeforeEnd = (left / 60).rounded(.up) - 1
        return end.addingTimeInterval(-minutesBeforeEnd * 60)
    }

    /// The dates a countdown updates at, from a start to its end.
    struct Entries: Sequence, IteratorProtocol {
        /// The date the next call returns.
        var upcoming: Date?
        /// When the time runs out.
        let end: Date

        mutating func next() -> Date? {
            guard let date = upcoming else { return nil }
            upcoming = CountdownSchedule.update(after: date, end: end)
            return date
        }
    }
}

/// How a countdown reads to VoiceOver.
enum CountdownSpeech {
    /// The style the time left is read in: "2 hours, 14 minutes", rounded down to the minute.
    static let style = Duration.UnitsFormatStyle(
        allowedUnits: [.days, .hours, .minutes],
        width: .wide,
        maximumUnitCount: 2,
        fractionalPart: .hide(rounded: .down)
    )

    /// The time left at `now` to `end`, rounded down to the minute, or nil when it's less than a minute.
    static func minutesLeft(now: Date, end: Date) -> Duration? {
        let minutes = (end.timeIntervalSince(now) / 60).rounded(.down)
        return minutes >= 1 ? .seconds(minutes * 60) : nil
    }
}

/// A countdown at one moment: the time left, its colour and its words for VoiceOver, and what it writes as its phase
/// changes.
private struct CountdownFace: View {
    let now: Date
    let end: Date
    let endedText: Text

    @Environment(\.resolvedTheme) private var theme
    @EnvironmentLog private var log

    var body: some View {
        let phase = CountdownPhase(now: now, end: end)
        Group {
            if phase == .ended {
                endedText
            } else {
                Text(timerInterval: min(now, end)...end, countsDown: true)
                    .monospacedDigit()
                    .accessibilityLabel(Self.spokenTimeLeft(now: now, end: end))
                    .accessibilityAddTraits(.updatesFrequently)
            }
        }
        .foregroundStyle(phase.color(in: theme.palette))
        .textRole(.emphasis)
        .animation(theme.motion.animation(.standard), value: phase)
        .onAppear {
            CountdownEvents(log: log).appeared(phase)
        }
        .onChange(of: phase) { _, phase in
            CountdownEvents(log: log).changed(to: phase)
        }
    }

    /// "2 hours, 14 minutes left", or "Less than a minute left".
    private static func spokenTimeLeft(now: Date, end: Date) -> Text {
        guard let left = CountdownSpeech.minutesLeft(now: now, end: end) else {
            return Text(
                "Less than a minute left",
                bundle: #bundle,
                comment: "VoiceOver's reading of a countdown in its last minute."
            )
        }
        return Text(
            "\(left, format: CountdownSpeech.style) left",
            bundle: #bundle,
            comment: "VoiceOver's reading of a countdown: the time left in words, such as 2 hours, 14 minutes left."
        )
    }
}

/// What a countdown writes to the log, under "ui.countdown": its phase as it appears and each change of phase, never
/// its ticks or its end.
struct CountdownEvents {
    private let log: Log

    /// Events written to `log`, under the countdown's category.
    init(log: Log) {
        self.log = log.component(.countdown)
    }

    /// The countdown appeared in `phase`.
    func appeared(_ phase: CountdownPhase) {
        log.debug("appeared phase=\(name: phase)")
    }

    /// The countdown moved to `phase`.
    func changed(to phase: CountdownPhase) {
        log.debug("phaseChanged phase=\(name: phase)")
    }
}

#Preview {
    @Previewable @State var start = Date.now
    EveryThemePreview {
        VStack(alignment: .leading) {
            CountdownText(until: start.addingTimeInterval(3 * 60 * 60), endedText: Text(verbatim: "Ended"))
            CountdownText(until: start.addingTimeInterval(30 * 60), endedText: Text(verbatim: "Ended"))
            CountdownText(until: start.addingTimeInterval(-60), endedText: Text(verbatim: "Ended"))
        }
    }
}
