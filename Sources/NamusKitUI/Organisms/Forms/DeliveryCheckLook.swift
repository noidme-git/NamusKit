import NamusKitCore
import SwiftUI

/// What a delivery check does as a person checks a postal code, what it tells of the app's estimate, and its words.
///
/// Pure value code but ``tapCheck(code:isValid:events:locale:announcer:)``,
/// ``run(_:code:events:locale:announcer:)``, ``tell(_:events:locale:announcer:)`` and ``change(events:)``, which
/// write to the log and announce. None writes the postal code.
enum DeliveryCheckLook {
    /// What VoiceOver's activation of a delivery check's buttons asks for, as a tap does.
    enum Action: Hashable, Sendable {
        /// Check the code typed.
        case check
        /// Bring the field back to change the code checked.
        case change
    }

    /// What a tap on Check starts.
    enum Start: Equatable {
        /// Nothing: no code typed.
        case nothing
        /// The code isn't one the app takes: the field says so.
        case invalid
        /// A check of the code, trimmed.
        case checking(String)
    }

    /// How a check ended.
    enum Outcome: Equatable {
        /// The app's check returned; its estimate says the rest.
        case finished
        /// The app's check threw, as when the network fails.
        case failed
        /// The check was cancelled, as when the view went away.
        case cancelled
    }

    /// One fact a deliverable estimate shows.
    enum DeliveryFact: Equatable {
        /// When it arrives.
        case arrival(ClosedRange<Date>)
        /// What delivery costs.
        case fee(Price)
        /// Whether the person can pay on delivery.
        case payOnDelivery(Bool)

        /// What tells the fact from the others an estimate shows: each kind shows once.
        var id: String {
            switch self {
            case .arrival: "arrival"
            case .fee: "fee"
            case .payOnDelivery: "payment"
            }
        }
    }

    /// The symbol before an error under the field.
    static let errorSymbol = "exclamationmark.circle"
    /// The symbol before "Deliver to 560001".
    static let deliverToSymbol = "mappin.and.ellipse"

    /// `code` without the spaces and new lines around it.
    static func trimmed(_ code: String) -> String {
        code.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// What a tap on Check starts while no check runs, with `code` as typed: nothing with no code; where the app's
    /// `isValid` refuses it, a warning and the reason announced; else the check, written and announced as in progress.
    @MainActor
    static func tapCheck(
        code: String,
        isValid: (String) -> Bool,
        events: DeliveryCheckEvents,
        locale: Locale,
        announcer: Announcer
    ) -> Start {
        let code = trimmed(code)
        guard !code.isEmpty else { return .nothing }
        guard isValid(code) else {
            events.invalidFormat()
            announcer.announce(SpokenTitle.resource(invalidWords).resolved(in: locale))
            return .invalid
        }
        events.checkTapped()
        events.checking()
        InProgressAnnouncement.announce(in: locale, through: announcer)
        return .checking(code)
    }

    /// Runs the app's `check` of `code`. Where it throws, writes the failure to `events` and announces it in `locale`
    /// through `announcer`; a check cancelled, as when the view went away, is neither, however the check reports it
    /// (``AwaitedWork/wasCancelled(_:)``).
    @MainActor
    static func run(
        _ check: @MainActor (String) async throws -> Void,
        code: String,
        events: DeliveryCheckEvents,
        locale: Locale,
        announcer: Announcer
    ) async -> Outcome {
        do {
            try await check(code)
            return .finished
        } catch {
            guard !AwaitedWork.wasCancelled(error) else { return .cancelled }
            events.checkFailed(error)
            announcer.announce(SpokenTitle.resource(failedWords).resolved(in: locale))
            return .failed
        }
    }

    /// Tells the app's `estimate`: written to `events`, with whether it delivers and takes payment on delivery, and
    /// announced in `locale` through `announcer`.
    @MainActor
    static func tell(_ estimate: DeliveryEstimate, events: DeliveryCheckEvents, locale: Locale, announcer: Announcer) {
        events.result(estimate)
        let words = estimate.isDeliverable ? availableWords : unavailableWords
        announcer.announce(SpokenTitle.resource(words).resolved(in: locale))
    }

    /// A person asked to change the code checked: written to `events`.
    static func change(events: DeliveryCheckEvents) {
        events.changeTapped()
    }

    /// The style a delivery check writes its arrival in, in `calendar` and `timeZone`: dates with their weekdays,
    /// "Thu, 24 Dec" or "Thu, 24 – Sat, 26 Dec", never named days, so the facts read as they did before the format.
    static func arrivalStyle(calendar: Calendar, timeZone: TimeZone) -> ArrivalFormatStyle {
        ArrivalFormatStyle(namesDays: false, calendar: calendar, timeZone: timeZone)
    }

    /// The facts a deliverable `estimate` shows, in order: when it arrives and what it costs, where the app gives
    /// them, and whether the person can pay on delivery. None where it can't be delivered.
    static func facts(of estimate: DeliveryEstimate) -> [DeliveryFact] {
        guard estimate.isDeliverable else { return [] }
        var facts: [DeliveryFact] = []
        if let arrival = estimate.arrival {
            facts.append(.arrival(arrival))
        }
        if let fee = estimate.fee {
            facts.append(.fee(fee))
        }
        facts.append(.payOnDelivery(estimate.acceptsPaymentOnDelivery))
        return facts
    }

    /// What VoiceOver hears of the Check button: "In progress" as its value while the app checks. Activating it
    /// checks, as a tap does.
    static func checkAccessibility(isChecking: Bool) -> ViewAccessibility {
        ViewAccessibility(
            value: isChecking ? InProgressAnnouncement.value : nil,
            activation: ViewAccessibility.ActionValue(Action.check)
        )
    }

    /// What VoiceOver hears of Change: its title, as the system reads a button. Activating it brings the field back, as
    /// a tap does.
    static let changeAccessibility = ViewAccessibility(activation: ViewAccessibility.ActionValue(Action.change))

    /// What VoiceOver hears of the code checked: "Deliver to", then `code` a character at a time, as one element.
    static func deliverToAccessibility(_ code: String) -> ViewAccessibility {
        .reading(.given(deliverTo(code)))
    }
}

/// What a delivery check writes to the log, under "ui.delivery-check": a person tapping Check and Change, a code the
/// app's rule refuses, a check starting, its outcome, with whether it delivers and takes payment on delivery, and a
/// check that failed. Never the postal code.
struct DeliveryCheckEvents {
    private let log: Log

    /// The category its entries carry.
    static let category = "ui.delivery-check"

    /// Events written to `log`, under the check's category.
    init(log: Log) {
        self.log = log.component(Self.category)
    }

    /// A person tapped Check, or pressed Return, with a code the app takes.
    func checkTapped() {
        log.info("checkTapped")
    }

    /// The code typed isn't one the app takes.
    func invalidFormat() {
        log.warning("invalidFormat")
    }

    /// The app's check started.
    func checking() {
        log.debug("checking")
    }

    /// The app's estimate shows: whether it delivers, and whether the person can pay on delivery.
    func result(_ estimate: DeliveryEstimate) {
        log.info("result deliverable=\(estimate.isDeliverable) payOnDelivery=\(estimate.acceptsPaymentOnDelivery)")
    }

    /// The app's check threw `error`.
    func checkFailed(_ error: any Error) {
        log.error("checkFailed error=\(error)")
    }

    /// A person asked to change the code checked.
    func changeTapped() {
        log.info("changeTapped")
    }
}

/// A delivery check's lengths where it's drawn: its tokens over the theme's.
struct DeliveryCheckMetrics: Hashable {
    /// The space between the field, its button and the estimate.
    let spacing: CGFloat

    /// The metrics of a check with `tokens` in `theme`.
    init(_ tokens: DeliveryCheckTokens, in theme: ResolvedTheme) {
        spacing = TokenSafety.spacing(tokens.spacing, in: theme, standard: theme.spacing.small)
    }
}
