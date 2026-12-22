import NamusKitCore
import SwiftUI

/// A postal code field that checks whether, when and for how much a product can be delivered there.
///
/// People type a code under the field's label and tap Check, or press Return. Where the app's `isValid` refuses the
/// code, the field takes danger's edge, says "Enter a valid postal code" and plays the theme's warning haptic.
/// Otherwise the app's `check` runs: the button gives way to a spinner, the field waits, and VoiceOver announces "In
/// progress"; the check runs to its end, even where the view goes first. The app then passes its ``Answer``: the code
/// it checked, and its ``DeliveryEstimate`` for it. Where it delivers, the arrival, the fee, "Free" for none, and
/// whether payment on delivery is taken show as facts; where it doesn't, "Not available here"; the app's notes follow
/// either way. VoiceOver announces "Delivery available" or "Delivery not available here" as each check ends, even the
/// same as the last. Where `check` throws, as when the network fails, the field says "Couldn't check delivery. Try
/// again."
///
/// An answer shows only while its code, trimmed, is the code shown: as "Deliver to 560001" with Change, which brings
/// the field back, and the estimate under it. Where the app sets another code, the field and Check come back. Where it
/// sets a code with the answer it kept for it, as for a saved address, that answer shows at once, unannounced and with
/// no check, even where the person had tapped Change on the last one.
///
/// ```swift
/// DeliveryCheck(postalCode: $postalCode, answer: delivery.answer, isValid: { $0.count == 6 }, check: { code in
///     try await delivery.check(code)
/// })
/// ```
///
/// - States: empty; invalid; checking; deliverable; not deliverable; failed; a code checked before, with Change.
/// - Interactions: type, Check or Return, Change.
///
/// VoiceOver reads the field as a text field, by the app's label or "Postal code", the Check button by its title, "In
/// progress" while the app checks, the code checked a character at a time, never as a number, and the facts as label
/// and value; the outcome is announced. At accessibility text sizes the button goes under the field. Every part starts
/// at the leading edge, so it mirrors in right-to-left languages. The space between its parts comes from
/// ``DeliveryCheckTokens``.
///
/// It writes to the log under "ui.delivery-check": at info Change when a person taps it, and the outcome as each check
/// ends, with whether it delivers and takes payment on delivery. Never the postal code. Its field writes the checks
/// under "ui.checked-field": Check, a code the app's rule refuses and a `check` that threw, with the error's summary.
///
/// Don't use it for a whole address: that's the app's address form, and an ``AddressCard`` to show one.
///
/// - Made of: a ``CheckedField`` for the code, with its own words for the field, Check, a refused code and a check
///   that failed, ``FactRow``s with the arrival in ``ArrivalFormatStyle``, a ``StockStatusText``, and Change in the
///   ``TextButtonStyle``.
/// - Used by: an app's product pages and checkout.
public struct DeliveryCheck: View {
    private let postalCode: Binding<String>
    private let answer: Answer?
    private let label: Text?
    private let isValid: (String) -> Bool
    private let check: @MainActor (String) async throws -> Void

    /// Creates a delivery check.
    ///
    /// - Parameters:
    ///   - postalCode: The code typed; the app may set it, such as from a saved address.
    ///   - answer: The app's answer for a code, shown while that code is the one typed; nil before a check.
    ///   - label: The field's name, such as "PIN code"; nil, the default, for "Postal code".
    ///   - isValid: Whether a code, trimmed, is one the app takes, before any check; every code by default.
    ///   - check: Checks the code, trimmed, and passes the app's answer for it; it throws where it can't check, as when
    ///     the network fails.
    public init(
        postalCode: Binding<String>,
        answer: Answer?,
        label: Text? = nil,
        isValid: @escaping (String) -> Bool = { _ in true },
        check: @escaping @MainActor (String) async throws -> Void
    ) {
        self.postalCode = postalCode
        self.answer = answer
        self.label = label
        self.isValid = isValid
        self.check = check
    }

    @Environment(\.resolvedTheme) private var theme
    @Environment(\.locale) private var locale
    @Environment(\.announcer) private var announcer
    @EnvironmentLog private var log
    @FocusState private var isFocused: Bool
    /// Where the check is: whether one runs, the code the person asked to change, and the checks that ended.
    @State private var progress = DeliveryCheckProgress()

    /// The check.
    public var body: some View {
        let metrics = DeliveryCheckMetrics(theme.components.deliveryCheck, in: theme)
        let events = DeliveryCheckEvents(log: log)
        let code = DeliveryCheckLook.trimmed(postalCode.wrappedValue)
        let estimate = DeliveryCheckLook.estimate(of: answer, for: code)
        let showsEntry = progress.showsEntry(for: code, isAnswered: estimate != nil)
        VStack(alignment: .leading, spacing: metrics.spacing) {
            if showsEntry {
                entry(metrics: metrics)
            } else {
                checked(code, metrics: metrics, events: events)
            }
            if let estimate, progress.showsEstimate(for: code) {
                DeliveryCheckEstimate(estimate: estimate)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .onChange(of: showsEntry) { _, showsEntry in
            // The field gave way to a code's answer: a Change made before it is over.
            guard !showsEntry else { return }
            progress.closed()
        }
        .onChange(of: progress.finishedChecks) {
            // Each check that ends tells the app's estimate for the code shown, even the same as the last; an answer
            // the app passes on its own tells nothing.
            guard let estimate else { return }
            DeliveryCheckLook.tell(estimate, events: events, locale: locale, announcer: announcer)
        }
    }

    /// The field and Check, which refuse a code the app's rule doesn't take, run the app's check, and say where it
    /// failed, each in the check's own words; the button goes under the field at accessibility text sizes.
    private func entry(metrics: DeliveryCheckMetrics) -> some View {
        CheckedField(
            label ?? Text(DeliveryCheckLook.postalCodeWords),
            text: postalCode,
            prompt: nil,
            actionTitle: Text(DeliveryCheckLook.checkWords),
            validate: { code in
                isValid(code) ? nil : ValidationMessage(DeliveryCheckLook.invalidWords, reason: .format)
            },
            failureWords: DeliveryCheckLook.failedWords,
            spacing: metrics.spacing,
            answers: .checked { code in try await DeliveryCheckLook.check(code, with: check, progress: $progress) }
        )
        .focused($isFocused)
        .postalCodeEntry()
    }

    /// The `code` checked, "Deliver to 560001", with Change.
    private func checked(_ code: String, metrics: DeliveryCheckMetrics, events: DeliveryCheckEvents) -> some View {
        let line = theme.sideBySideLayout(spacing: metrics.spacing, stackedSpacing: metrics.spacing)
        let change = {
            DeliveryCheckLook.change(events: events)
            progress.change(code)
            isFocused = true
        }
        return line {
            Label {
                DeliveryCheckLook.deliverTo(code)
            } icon: {
                Icon(systemImage: DeliveryCheckLook.deliverToSymbol, coloring: .inherited)
            }
            .textRole(.body)
            .frame(maxWidth: .infinity, alignment: .leading)
            .viewAccessibility(DeliveryCheckLook.deliverToAccessibility(code))
            Button(action: change) {
                Text(DeliveryCheckLook.changeWords)
            }
            .buttonStyle(TextButtonStyle())
            .viewAccessibility(DeliveryCheckLook.changeAccessibility) { (_: DeliveryCheckLook.Action) in
                change()
            }
        }
    }
}

extension DeliveryCheck {
    /// The app's answer to a delivery check: the postal code it's for, and the estimate for that code.
    ///
    /// The check shows it only while that code, trimmed, is the code shown, so the app passes the two together: from
    /// its check, or with a code it sets itself, such as a saved address's, and the answer it kept for it.
    ///
    /// ```swift
    /// delivery.answer = DeliveryCheck.Answer(postalCode: code, estimate: try await shop.estimate(for: code))
    /// ```
    public struct Answer: Sendable, Equatable {
        /// The postal code the estimate is for.
        public var postalCode: String
        /// Whether, when and for how much it can be delivered there.
        public var estimate: DeliveryEstimate

        /// Creates the answer for a postal code.
        ///
        /// - Parameters:
        ///   - postalCode: The code the estimate is for, such as the one the check was given.
        ///   - estimate: Whether, when and for how much it can be delivered there.
        public init(postalCode: String, estimate: DeliveryEstimate) {
            self.postalCode = postalCode
            self.estimate = estimate
        }
    }
}

/// The app's estimate under a delivery check: its facts where it delivers, "Not available here" where it doesn't, then
/// the app's notes.
private struct DeliveryCheckEstimate: View {
    let estimate: DeliveryEstimate

    @Environment(\.resolvedTheme) private var theme
    @Environment(\.calendar) private var calendar
    @Environment(\.timeZone) private var timeZone

    var body: some View {
        VStack(alignment: .leading, spacing: theme.spacing.xSmall) {
            if estimate.isDeliverable {
                ForEach(DeliveryCheckLook.facts(of: estimate), id: \.id) { delivery in
                    row(delivery)
                }
            } else {
                StockStatusText(.unavailableHere)
            }
            // Placed by their order: the app's notes are drawn as one list, never moved, added to or animated one by
            // one, and a `Text` gives them no key of their own.
            ForEach(Array(estimate.notes.enumerated()), id: \.offset) { _, note in
                note
                    .textRole(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// How the arrival is written: dates in the environment's calendar and time zone.
    private var arrivalStyle: ArrivalFormatStyle {
        DeliveryCheckLook.arrivalStyle(calendar: calendar, timeZone: timeZone)
    }

    /// `delivery` as a row: its label and its value, in words; the fee as an amount, which VoiceOver reads in words.
    private func row(_ delivery: DeliveryCheckLook.DeliveryFact) -> FactRow {
        switch delivery {
        case .arrival(let arrival):
            FactRow(Fact(
                id: delivery.id,
                label: Text(DeliveryCheckLook.arrivesWords),
                value: .shown(Text(arrival, format: arrivalStyle))
            ))
        case .fee(let fee):
            FactRow(id: delivery.id, label: Text(DeliveryCheckLook.feeWords), price: fee, zero: .free)
        case .payOnDelivery(let isTaken):
            FactRow(Fact(
                id: delivery.id,
                label: Text(DeliveryCheckLook.payOnDeliveryWords),
                value: .shown(Text(isTaken ? DeliveryCheckLook.availableValue : KitWords.unavailable))
            ))
        }
    }
}

extension View {
    /// Asks the keyboard for a postal code, and offers the person's own, where the platform does.
    @ViewBuilder
    fileprivate func postalCodeEntry() -> some View {
        #if os(iOS)
        textContentType(.postalCode)
        #else
        self
        #endif
    }
}

#Preview {
    @Previewable @State var postalCode = ""
    @Previewable @State var answer: DeliveryCheck.Answer?
    DeliveryCheck(postalCode: $postalCode, answer: answer, isValid: { $0.count == 6 }, check: { code in
        answer = DeliveryCheck.Answer(postalCode: code, estimate: DeliveryEstimate(
            isDeliverable: true,
            arrival: Date.now...Date.now.addingTimeInterval(2 * 24 * 60 * 60),
            fee: Price(amount: 0, currencyCode: "INR"),
            acceptsPaymentOnDelivery: true
        ))
    })
    .padding()
}
