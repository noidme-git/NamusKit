import NamusKitCore
import SwiftUI

/// A button that waits until a date the app gives: "Resend code  0:28", then "Resend code", then a spinner while the
/// app works on it.
///
/// ```swift
/// CooldownButton("Resend code", availableAt: verification.resendAvailableAt) {
///     await verification.resend()
/// }
/// ```
///
/// While it cools down, the button takes no taps, and the time left counts down after its title in a
/// ``CountdownText``, drawn in the button's tone. The button draws again each second while it cools down, so the time
/// left VoiceOver reads keeps up with the time shown. At the date, it's ready; a tap runs the app's action once and
/// shows a spinner while the action works, taking no more taps until it's done. The action runs to its end whatever
/// becomes of the button, as when a screen is pushed over it or its screen closes, and a button that comes back while
/// its action still works, as when the person returns to its screen, shows the spinner until the action returns,
/// without running it again. To start another cooldown, as after resending a code, give it the next date. The title is
/// a ``TextButtonStyle`` button in the tone from the ``CooldownButtonTokens``, which takes taps over at least
/// ``HitArea/minimumSize`` and shows the theme's focus ring; the date is the app's, so the kit never makes a wait up or
/// shortens one.
///
/// VoiceOver reads the button by its title, dimmed while it cools down, with "Available in 28 seconds" as its value,
/// which it reads again on focus rather than at every second; while it works, its value is "In progress". When it's
/// ready, VoiceOver hears it once: "Resend code is available" where the title is a string or a resource the kit can
/// read, or else "Available now". Voice Control answers to its title, and activating it, as VoiceOver's double tap,
/// Voice Control's "Tap" and Full Keyboard Access do, runs a tap's own action.
///
/// It writes to the log under "ui.cooldown-button": at debug its phase as it appears and each change, `cooling`,
/// `ready` or `working`; at info each tap. Never its title or the time left. While it cools down, its
/// ``CountdownText`` writes under "ui.countdown" too, at debug, as it appears each time the button does.
///
/// Don't use it to hurry anyone: it waits for the app's real date. Don't use it for a countdown that isn't a wait
/// before an action: that's ``CountdownText``.
///
/// - Made of: a button in ``TextButtonStyle`` with its title, a ``CountdownText`` in the button's tone, and a
///   `ProgressView`.
/// - Used by: an app's sign-in and verification screens ("Resend code"), and anything sent again only after a while.
public struct CooldownButton: View {
    private let title: Text
    private let spokenTitle: SpokenTitle?
    private let availableAt: Date
    private let action: @MainActor () async -> Void

    /// Creates a cooldown button titled by a localized string from the app's main bundle.
    public init(
        _ titleKey: LocalizedStringKey,
        availableAt: Date,
        action: @escaping @MainActor () async -> Void
    ) {
        self.init(Text(titleKey), spokenTitle: nil, availableAt: availableAt, action: action)
    }

    /// Creates a cooldown button titled by a localized string resource, such as one from a package's own bundle.
    @_disfavoredOverload
    public init(
        _ titleResource: LocalizedStringResource,
        availableAt: Date,
        action: @escaping @MainActor () async -> Void
    ) {
        self.init(Text(titleResource), spokenTitle: .resource(titleResource), availableAt: availableAt, action: action)
    }

    /// Creates a cooldown button titled by a string shown as it is.
    @_disfavoredOverload
    public init<Title: StringProtocol>(
        _ title: Title,
        availableAt: Date,
        action: @escaping @MainActor () async -> Void
    ) {
        self.init(Text(title), spokenTitle: .plain(String(title)), availableAt: availableAt, action: action)
    }

    /// Creates a cooldown button titled by a `Text` you have formatted or styled.
    ///
    /// - Parameters:
    ///   - title: What the button does, such as "Resend code".
    ///   - availableAt: When it can be tapped, as the app knows it.
    ///   - action: What it does, once for each tap, to its end whatever becomes of the button; the button shows a
    ///     spinner until it returns.
    public init(_ title: Text, availableAt: Date, action: @escaping @MainActor () async -> Void) {
        self.init(title, spokenTitle: nil, availableAt: availableAt, action: action)
    }

    private init(
        _ title: Text,
        spokenTitle: SpokenTitle?,
        availableAt: Date,
        action: @escaping @MainActor () async -> Void
    ) {
        self.title = title
        self.spokenTitle = spokenTitle
        self.availableAt = availableAt
        self.action = action
    }

    @EnvironmentLog private var log
    /// The app's action a tap started, which runs to its end whatever becomes of the button
    /// (``AwaitedWork/start(_:)``), kept until the button, there again, hears it returned; nil while none works.
    @State private var running: Task<Void, Never>?

    /// The button, drawn again each second while it cools down, and at the moment it's ready.
    public var body: some View {
        let isWorking = running != nil
        TimelineView(CountdownSchedule(end: availableAt, step: .second)) { context in
            CooldownFace(
                title: title,
                spokenTitle: spokenTitle,
                availableAt: availableAt,
                phase: CooldownPhase(now: context.date, availableAt: availableAt, isWorking: isWorking),
                secondsLeft: CooldownPhase.secondsLeft(now: context.date, availableAt: availableAt),
                tap: tap
            )
        }
        .onOutcome(of: $running) { _ in }
    }

    /// A person's tap, or an assistive technology's activation: while the app's action works, nothing; else the tap
    /// is written and the action starts, at once, to run to its end whatever becomes of the button.
    private func tap() {
        guard CooldownButtonLook.tap(isWorking: running != nil, events: CooldownButtonEvents(log: log)) else { return }
        running = AwaitedWork.start(action)
    }
}

/// A cooldown button at one moment.
private struct CooldownFace: View {
    let title: Text
    let spokenTitle: SpokenTitle?
    let availableAt: Date
    let phase: CooldownPhase
    let secondsLeft: Int
    /// What a person's tap, or an assistive technology's activation, does: the button's own.
    let tap: @MainActor () -> Void

    @Environment(\.resolvedTheme) private var theme
    @Environment(\.locale) private var locale
    @Environment(\.announcer) private var announcer
    @EnvironmentLog private var log

    var body: some View {
        let tokens = theme.components.cooldownButton
        Button {
            tap()
        } label: {
            HStack(spacing: tokens.spacing(in: theme)) {
                title
                if phase == .cooling {
                    CountdownText(
                        until: availableAt,
                        endedText: Text(verbatim: ""),
                        warningBelow: .zero,
                        inheritsColor: true
                    )
                    .viewAccessibility(.hidden)
                }
                if phase == .working {
                    ProgressView()
                        .controlSize(.small)
                }
            }
            .textMarkRoom()
        }
        .buttonStyle(TextButtonStyle(tone: tokens.resolvedTone))
        .disabled(phase != .ready)
        .viewAccessibility(
            CooldownButtonLook.accessibility(phase: phase, secondsLeft: secondsLeft, locale: locale)
        ) { (_: CooldownButtonLook.Action) in
            tap()
        }
        .onChange(of: phase, initial: true) { previous, phase in
            CooldownButtonLook.phaseChanged(
                from: previous,
                to: phase,
                spokenTitle: spokenTitle?.resolved(in: locale),
                events: CooldownButtonEvents(log: log),
                locale: locale,
                announcer: announcer
            )
        }
    }
}

/// Where a cooldown button is.
enum CooldownPhase: String, Sendable, Hashable, CaseIterable {
    /// Before its date: it takes no taps.
    case cooling
    /// At or after its date: it takes a tap.
    case ready
    /// Its action is working: it takes no taps until it's done.
    case working

    /// The phase at `now` of a button available at `availableAt`, whose action is working where `isWorking`.
    init(now: Date, availableAt: Date, isWorking: Bool) {
        if isWorking {
            self = .working
        } else {
            self = now < availableAt ? .cooling : .ready
        }
    }

    /// The whole seconds left at `now` until `availableAt`, rounded up, so the last second reads 1, not 0; 0 once it's
    /// available.
    static func secondsLeft(now: Date, availableAt: Date) -> Int {
        max(Int(availableAt.timeIntervalSince(now).rounded(.up)), 0)
    }
}

/// What VoiceOver hears of a cooldown button, and what its taps and phases do.
enum CooldownButtonLook {
    /// The style the time left is read in: "28 seconds", "1 minute, 5 seconds".
    static func style(locale: Locale) -> Duration.UnitsFormatStyle {
        Duration.UnitsFormatStyle(allowedUnits: [.minutes, .seconds], width: .wide).locale(locale)
    }

    /// What VoiceOver hears of the button in `phase`, `secondsLeft` before it's available: its title, as the system
    /// reads a button, with "Available in 28 seconds" as its value while it cools down, updating often, or "In
    /// progress" while it works. Ready, activating it, as VoiceOver's double tap, Voice Control's "Tap" and Full
    /// Keyboard Access do, runs ``Action/tap``, a tap's own; cooling or working, the button takes none.
    static func accessibility(phase: CooldownPhase, secondsLeft: Int, locale: Locale) -> ViewAccessibility {
        switch phase {
        case .cooling:
            ViewAccessibility(
                value: .kit(availableIn(seconds: secondsLeft, locale: locale)),
                traits: .updatesFrequently
            )
        case .ready:
            ViewAccessibility(activation: ViewAccessibility.ActionValue(Action.tap))
        case .working:
            ViewAccessibility(value: InProgressAnnouncement.value)
        }
    }

    /// What activating a cooldown button asks for.
    enum Action: Hashable, Sendable {
        /// Run the app's action, as a tap does.
        case tap
    }

    /// "Available in 28 seconds", in `locale`.
    static func availableIn(seconds: Int, locale: Locale) -> LocalizedStringResource {
        LocalizedStringResource(
            "Available in \(Duration.seconds(seconds), format: style(locale: locale))",
            locale: locale,
            bundle: #bundle,
            comment: """
                What VoiceOver reads after the name of a dimmed button, such as Resend code, that can be tapped only \
                after a wait: Available in 28 seconds.
                """
        )
    }

    /// What VoiceOver hears once as the button turns ready: "Resend code is available" where the kit can read the
    /// title (`spokenTitle`), or else "Available now".
    static func readyAnnouncement(spokenTitle: String?) -> LocalizedStringResource {
        if let spokenTitle {
            return LocalizedStringResource(
                "\(spokenTitle) is available",
                bundle: #bundle,
                comment: """
                    What VoiceOver says once a button that had to wait can be tapped, naming it: Resend code is \
                    available.
                    """
            )
        }
        return LocalizedStringResource(
            "Available now",
            bundle: #bundle,
            comment: "What VoiceOver says once a button that had to wait, such as Resend code, can be tapped."
        )
    }

    /// What a tap does while the app's action works (`isWorking`): nothing, so each tap runs the action once and none
    /// starts it again while it works; else the tap is written to `events`. Returns whether the action starts.
    static func tap(isWorking: Bool, events: CooldownButtonEvents) -> Bool {
        guard !isWorking else { return false }
        events.tapped()
        return true
    }

    /// The button's phase went from `previous` to `phase`, or, when the two are the same, it appeared in it: written
    /// to `events`, and announced in `locale` through `announcer` as it turns ready after cooling down.
    @MainActor
    // The phases, the words to announce, and where the change is written and announced, each the view's own.
    // swiftlint:disable:next function_parameter_count
    static func phaseChanged(
        from previous: CooldownPhase,
        to phase: CooldownPhase,
        spokenTitle: String?,
        events: CooldownButtonEvents,
        locale: Locale,
        announcer: Announcer
    ) {
        events.phaseChanged(phase)
        guard previous == .cooling, phase == .ready else { return }
        var words = readyAnnouncement(spokenTitle: spokenTitle)
        words.locale = locale
        announcer.announce(String(localized: words))
    }
}

/// What a cooldown button writes to the log, under "ui.cooldown-button": its phase and taps. Never its
/// title or the time left.
struct CooldownButtonEvents {
    private let log: Log

    /// The category its entries carry.
    static let category = "ui.cooldown-button"

    /// Events written to `log`, under the cooldown button's category.
    init(log: Log) {
        self.log = log.component(Self.category)
    }

    /// The button appeared in `phase`, or turned to it.
    func phaseChanged(_ phase: CooldownPhase) {
        log.debug("phaseChanged phase=\(name: phase)")
    }

    /// A person tapped the button.
    func tapped() {
        log.info("tapped")
    }
}

#Preview("Cooldown button") {
    ThemesPreview {
        VStack {
            CooldownButton(String("Resend code"), availableAt: .now.addingTimeInterval(28)) {}
            CooldownButton(String("Resend code"), availableAt: .distantPast) {}
        }
    }
}
