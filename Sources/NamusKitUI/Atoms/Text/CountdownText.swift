import NamusKitCore
import SwiftUI

/// The time left until a date the app gives, counting down: "2:14:09", then in the warning's colour in the last
/// hour, then the app's words for the end, such as "Ended".
///
/// The countdown shows only the end it's given: it never makes one up, never restarts, and never moves an end to
/// hurry anyone. The system counts the seconds without drawing the view again; the view updates once a minute, for
/// VoiceOver, and at each change of phase. VoiceOver calls it "Time left", and reads the time left in words as its
/// value, such as "2 hours, 14 minutes", then the app's words for the end. A view around it can give it a label of
/// its own, such as "Sale ends in", and keep the changing value.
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

/// How a countdown reads to VoiceOver: a label that stays, and the time left as its value.
enum CountdownSpeech {
    /// What VoiceOver hears as a countdown's value at one moment.
    enum Value: Hashable {
        /// This much time left, rounded down to the minute.
        case timeLeft(Duration)
        /// Some time left, but less than a minute.
        case underAMinute
        /// No time left.
        case ended
    }

    /// The style the time left is read in: "2 hours, 14 minutes", rounded down to the minute.
    static let style = Duration.UnitsFormatStyle(
        allowedUnits: [.days, .hours, .minutes],
        width: .wide,
        maximumUnitCount: 2,
        fractionalPart: .hide(rounded: .down)
    )

    /// The value at `now` of a countdown to `end`.
    static func value(now: Date, end: Date) -> Value {
        let left = end.timeIntervalSince(now)
        guard left > 0 else { return .ended }
        let minutes = (left / 60).rounded(.down)
        return minutes >= 1 ? .timeLeft(.seconds(minutes * 60)) : .underAMinute
    }

    /// "Time left": what VoiceOver calls a countdown in every phase.
    static var label: Text {
        Text(
            "Time left",
            bundle: #bundle,
            comment: "VoiceOver's name for a countdown; its value is the time left, such as 2 hours, 14 minutes."
        )
    }

    /// "2 hours, 14 minutes", "Less than a minute", or `endedText`: the value VoiceOver reads.
    static func spoken(_ value: Value, endedText: Text) -> Text {
        switch value {
        case .timeLeft(let left):
            Text(left, format: style)
        case .underAMinute:
            Text(
                "Less than a minute",
                bundle: #bundle,
                comment: "VoiceOver's value for a countdown in its last minute, read after its name, Time left."
            )
        case .ended:
            endedText
        }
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
            }
        }
        .accessibilityLabel(CountdownSpeech.label)
        .accessibilityValue(CountdownSpeech.spoken(CountdownSpeech.value(now: now, end: end), endedText: endedText))
        .accessibilityAddTraits(phase == .ended ? [] : .updatesFrequently)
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
}

/// What a countdown writes to the log, under "ui.countdown": its phase as it appears and each change of phase, never
/// its ticks or its end.
struct CountdownEvents {
    private let log: Log

    /// The category its entries carry.
    static let category = "ui.countdown"

    /// Events written to `log`, under the countdown's category.
    init(log: Log) {
        self.log = log.component(Self.category)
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
    ThemesPreview {
        VStack(alignment: .leading) {
            CountdownText(until: start.addingTimeInterval(3 * 60 * 60), endedText: Text(verbatim: "Ended"))
            CountdownText(until: start.addingTimeInterval(30 * 60), endedText: Text(verbatim: "Ended"))
            CountdownText(until: start.addingTimeInterval(-60), endedText: Text(verbatim: "Ended"))
        }
    }
}
