import NamusKitCore
import SwiftUI

/// What a delivery check does as its field checks a postal code, what it tells of the app's estimate, and its words.
///
/// Pure value code but ``check(_:with:progress:)``, which keeps the view's progress, and
/// ``tell(_:events:locale:announcer:)`` and ``change(events:)``, which write to the log and announce. None writes the
/// postal code.
enum DeliveryCheckLook {
    /// What VoiceOver's activation of a delivery check's Change button asks for, as a tap does.
    enum Action: Hashable, Sendable {
        /// Bring the field back to change the code checked.
        case change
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

    /// The symbol before "Deliver to 560001".
    static let deliverToSymbol = "mappin.and.ellipse"

    /// `code` without the spaces and new lines around it.
    static func trimmed(_ code: String) -> String {
        code.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Runs the app's `check` of `code` for the check's field, keeping `progress` as it goes: begun as it starts,
    /// finished as it returns, and stopped as it throws, which the field then says. Its answer to the field has no line
    /// of its own: the app's estimate under the check says what the code gave.
    @MainActor
    static func check(
        _ code: String,
        with check: @MainActor (String) async throws -> Void,
        progress: Binding<DeliveryCheckProgress>
    ) async throws -> CheckedField.Outcome {
        progress.wrappedValue.began()
        do {
            try await check(code)
        } catch {
            progress.wrappedValue.stopped()
            throw error
        }
        progress.wrappedValue.finished()
        return .accepted()
    }

    /// The app's estimate for `code`, trimmed: its `answer`'s, where the code the answer is for, trimmed, is `code`;
    /// nil where the answer is for another code, or there's none.
    static func estimate(of answer: DeliveryCheck.Answer?, for code: String) -> DeliveryEstimate? {
        guard let answer, trimmed(answer.postalCode) == code else { return nil }
        return answer.estimate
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

    /// What VoiceOver hears of Change: its title, as the system reads a button. Activating it brings the field back, as
    /// a tap does.
    static let changeAccessibility = ViewAccessibility(activation: ViewAccessibility.ActionValue(Action.change))

    /// What VoiceOver hears of the code checked: "Deliver to", then `code` a character at a time, as one element.
    static func deliverToAccessibility(_ code: String) -> ViewAccessibility {
        .reading(.given(deliverTo(code)))
    }
}

/// What a delivery check writes to the log, under "ui.delivery-check": the outcome of each check, with whether it
/// delivers and takes payment on delivery, and a person tapping Change. Never the postal code. Its field writes the
/// checks themselves.
struct DeliveryCheckEvents {
    private let log: Log

    /// The category its entries carry.
    static let category = "ui.delivery-check"

    /// Events written to `log`, under the check's category.
    init(log: Log) {
        self.log = log.component(Self.category)
    }

    /// The app's estimate shows: whether it delivers, and whether the person can pay on delivery.
    func result(_ estimate: DeliveryEstimate) {
        log.info("result deliverable=\(estimate.isDeliverable) payOnDelivery=\(estimate.acceptsPaymentOnDelivery)")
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
