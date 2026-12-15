import NamusKitCore
import SwiftUI

/// The time left until a date the app gives, counting down: "2:14:09", then in the warning's colour once little is
/// left (the last hour, unless the app says otherwise), then the app's words for the end, such as "Ended". With
/// Differentiate Without Color on, an hourglass leads the time once little is left, so the warning shows by more than
/// its colour.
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
/// CountdownText(until: offer.end, endedText: Text("Offer ended"), warningBelow: .seconds(10 * 60))
/// ```
///
/// Don't use it for time that counts up, or for a time of day: ``TimestampText`` shows when something happened.
///
/// - Made of: `Text`'s timer, in the emphasis text role and the phase's palette colour, and an ``Icon`` before it once
///   little is left, with Differentiate Without Color.
/// - Used by: ``Countdown``, through the face they share, ``CooldownButton``, ``NumberPad``'s lockout,
///   ``QuotaMeter``'s renewal, ``RequestActionBar``'s time left, and an app's sale, auction and offer timers.
public struct CountdownText: View {
    private let end: Date
    private let endedText: Text
    private let warning: TimeInterval
    private let inheritsColor: Bool

    /// Creates a countdown.
    ///
    /// - Parameters:
    ///   - end: When the time runs out, as the app knows it.
    ///   - endedText: What shows once it has, in the app's words, such as "Ended".
    ///   - warningBelow: How much time left turns it the warning's colour: an hour by default; zero never warns.
    public init(until end: Date, endedText: Text, warningBelow: Duration = .seconds(3_600)) {
        self.init(until: end, endedText: endedText, warningBelow: warningBelow, inheritsColor: false)
    }

    /// Creates a countdown drawn in the colour of what it sits on where `inheritsColor`, such as a button's tone, in
    /// place of its phase's colour: for a kit view that shows the time left as part of its own words.
    init(until end: Date, endedText: Text, warningBelow: Duration, inheritsColor: Bool) {
        self.end = end
        self.endedText = endedText
        warning = CountdownPhase.interval(warningBelow)
        self.inheritsColor = inheritsColor
    }

    /// The countdown.
    public var body: some View {
        TimelineView(CountdownSchedule(end: end, step: .minute, warning: warning)) { context in
            CountdownFace(
                now: context.date,
                end: end,
                warning: warning,
                endedText: endedText,
                inheritsColor: inheritsColor
            )
        }
    }
}

/// Where a countdown is.
enum CountdownPhase: String, Sendable, Hashable, CaseIterable {
    /// More time left than the countdown warns below.
    case running
    /// At most the time the countdown warns below, but some.
    case endingSoon
    /// No time left.
    case ended

    /// The phase at `now` of a countdown to `end` that warns once `warning` seconds or fewer are left.
    init(now: Date, end: Date, warning: TimeInterval) {
        let left = end.timeIntervalSince(now)
        if left <= 0 {
            self = .ended
        } else if left <= warning {
            self = .endingSoon
        } else {
            self = .running
        }
    }

    /// `duration` in seconds, and never below zero, so a negative threshold never warns.
    static func interval(_ duration: Duration) -> TimeInterval {
        let (seconds, attoseconds) = duration.components
        return max(Double(seconds) + Double(attoseconds) / 1e18, 0)
    }

    /// The symbol that marks the phase where its colour alone would: an hourglass once little is left, while states
    /// must show by more than colour (`differentiatesWithoutColor`); nil otherwise, and in the other phases, whose
    /// words or time say enough.
    func symbol(differentiatesWithoutColor: Bool) -> String? {
        self == .endingSoon && differentiatesWithoutColor ? "hourglass" : nil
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

/// When a view counting down to an end updates: now, then each whole step before the end (a minute for a countdown,
/// a second for a cooldown button), the moment it starts warning where it warns, then the end itself.
///
/// The steps are counted back from the end, so the time left VoiceOver reads changes as the shown time does.
struct CountdownSchedule: TimelineSchedule {
    /// How often the view updates before the end.
    enum Step: TimeInterval, Sendable {
        /// Each whole minute: a countdown, whose words for VoiceOver are in minutes.
        case minute = 60
        /// Each whole second: a cooldown button, whose words for VoiceOver are in seconds.
        case second = 1
    }

    /// When the time runs out.
    let end: Date
    /// How often the view updates before the end.
    let step: Step
    /// How many seconds before the end the view starts warning; nil where it never does.
    let warning: TimeInterval?

    /// The schedule to `end`, updating each `step`, and at the moment it starts warning, `warning` seconds before the
    /// end, where there is one.
    init(end: Date, step: Step, warning: TimeInterval? = nil) {
        self.end = end
        self.step = step
        self.warning = warning
    }

    /// The dates from `startDate`.
    func entries(from startDate: Date, mode: TimelineScheduleMode) -> Entries {
        Entries(upcoming: startDate, schedule: self)
    }

    /// The update after `date`, or nil once the end has passed: the next whole step before the end, or the moment
    /// the view starts warning, if that comes first.
    func update(after date: Date) -> Date? {
        let left = end.timeIntervalSince(date)
        guard left > 0 else { return nil }
        let stepsBeforeEnd = (left / step.rawValue).rounded(.up) - 1
        let nextStep = end.addingTimeInterval(-stepsBeforeEnd * step.rawValue)
        guard let warning else { return nextStep }
        let warningStarts = end.addingTimeInterval(-warning)
        return warningStarts > date && warningStarts < nextStep ? warningStarts : nextStep
    }

    /// The dates a view counting down updates at, from a start to its end.
    struct Entries: Sequence, IteratorProtocol {
        /// The date the next call returns.
        var upcoming: Date?
        /// The schedule the dates follow.
        let schedule: CountdownSchedule

        mutating func next() -> Date? {
            guard let date = upcoming else { return nil }
            upcoming = schedule.update(after: date)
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

    /// What VoiceOver hears of a countdown at `now`: "Time left", then the time left in words or the app's words once
    /// it's ended, as a value that updates often until then.
    static func accessibility(now: Date, end: Date, endedText: Text) -> ViewAccessibility {
        let value = value(now: now, end: end)
        return ViewAccessibility(
            label: .words(label),
            value: spoken(value, endedText: endedText),
            traits: value == .ended ? [] : .updatesFrequently
        )
    }

    /// "Time left": what VoiceOver calls a countdown in every phase.
    static var label: ViewAccessibility.Words {
        .kit(LocalizedStringResource(
            "Time left",
            bundle: #bundle,
            comment: "VoiceOver's name for a countdown; its value is the time left, such as 2 hours, 14 minutes."
        ))
    }

    /// "2 hours, 14 minutes", "Less than a minute", or `endedText`: the value VoiceOver reads.
    static func spoken(_ value: Value, endedText: Text) -> ViewAccessibility.Words {
        switch value {
        case .timeLeft(let left):
            .formatted(left, format: style)
        case .underAMinute:
            .kit(LocalizedStringResource(
                "Less than a minute",
                bundle: #bundle,
                comment: "VoiceOver's value for a countdown in its last minute, read after its name, Time left."
            ))
        case .ended:
            .given(endedText)
        }
    }
}

/// A countdown at one moment: the time left, its colour and its words for VoiceOver, and what it writes as its phase
/// changes. ``CountdownText`` draws it at each moment its schedule gives; the tests draw it at a fixed one.
struct CountdownFace: View {
    let now: Date
    let end: Date
    let warning: TimeInterval
    let endedText: Text
    /// Whether it's drawn in the colour of what it sits on, in place of its phase's colour.
    var inheritsColor = false

    @Environment(\.resolvedTheme) private var theme
    @EnvironmentLog private var log

    var body: some View {
        let phase = CountdownPhase(now: now, end: end, warning: warning)
        HStack(alignment: .firstTextBaseline, spacing: theme.spacing.xxSmall) {
            if let symbol = phase.symbol(differentiatesWithoutColor: theme.differentiatesWithoutColor) {
                Icon(systemImage: symbol, coloring: .inherited)
            }
            Group {
                if phase == .ended {
                    endedText
                } else {
                    Text(timerInterval: min(now, end)...end, countsDown: true)
                        .monospacedDigit()
                }
            }
            .viewAccessibility(CountdownSpeech.accessibility(now: now, end: end, endedText: endedText))
        }
        .foregroundStyle(orInherited: inheritsColor ? nil : phase.color(in: theme.palette))
        .textLook(CountdownFace.look(inheritsColor: inheritsColor))
        .animation(theme.motion.animation(.standard), value: phase)
        .onAppear {
            CountdownEvents(log: log).appeared(phase)
        }
        .onChange(of: phase) { _, phase in
            CountdownEvents(log: log).changed(to: phase)
        }
    }
}

extension CountdownFace {
    /// The countdown's type: the emphasis role, in the colour of what it sits on where it `inheritsColor`.
    nonisolated static func look(inheritsColor: Bool) -> TextLook {
        TextLook(.emphasis, coloring: inheritsColor ? .inherited : nil)
    }
}

/// What a countdown writes to the log, under "ui.countdown": its phase as it appears and each change of phase, and the
/// announcements a ``Countdown`` makes of them; never its ticks or its end.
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

    /// A ``Countdown`` around the time posted the announcement that it moved to `phase`.
    func announced(_ phase: CountdownPhase) {
        log.debug("announced phase=\(name: phase)")
    }
}

#Preview {
    @Previewable @State var start = Date.now
    ThemesPreview {
        VStack(alignment: .leading) {
            CountdownText(until: start.addingTimeInterval(3 * 60 * 60), endedText: Text(verbatim: "Ended"))
            CountdownText(until: start.addingTimeInterval(30 * 60), endedText: Text(verbatim: "Ended"))
            CountdownText(
                until: start.addingTimeInterval(30 * 60),
                endedText: Text(verbatim: "Ended"),
                warningBelow: .seconds(10 * 60)
            )
            CountdownText(until: start.addingTimeInterval(-60), endedText: Text(verbatim: "Ended"))
        }
    }
}
