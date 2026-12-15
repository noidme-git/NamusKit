import NamusKitCore
import SwiftUI

/// A postal code field that checks whether, when and for how much a product can be delivered there.
///
/// People type a code and tap Check, or press Return. Where the app's `isValid` refuses the code, the field takes
/// danger's edge and says "Enter a valid postal code". Otherwise the app's `check` runs: the button gives way to a
/// spinner, the field waits, and VoiceOver announces "In progress"; a check still running when the view goes away is
/// cancelled. The app then passes its ``DeliveryEstimate``: where it delivers, the arrival, the fee, "Free" for none,
/// and whether payment on delivery is taken show as facts; where it doesn't, "Not available here"; the app's notes
/// follow either way. VoiceOver announces "Delivery available" or "Delivery not available here" as each check ends,
/// even the same as the last. Where `check` throws, as when the network fails, the field says "Couldn't check delivery.
/// Try again." With an estimate shown, the code shows as "Deliver to 560001" with Change, which brings the field back.
///
/// ```swift
/// DeliveryCheck(postalCode: $postalCode, estimate: delivery.estimate, isValid: { $0.count == 6 }, check: { code in
///     try await delivery.check(code)
/// })
/// ```
///
/// - States: empty; invalid; checking; deliverable; not deliverable; failed; a code checked before, with Change.
/// - Interactions: type, Check or Return, Change.
///
/// VoiceOver reads the field as a text field, by the app's label or "Postal code", the Check button by its title, "In
/// progress" while the app checks, and the facts as label and value; the outcome is announced. At accessibility text
/// sizes the button goes under the field. Every part starts at the leading edge, so it mirrors in right-to-left
/// languages. The space between its parts comes from ``DeliveryCheckTokens``.
///
/// It writes to the log under "ui.delivery-check": at info Check and Change when a person taps them, and each outcome,
/// with whether it delivers and takes payment on delivery; at debug a check starting; at warning a code the app's rule
/// refuses; at error a `check` that threw, with the error's summary. Never the postal code. Its field writes its focus
/// and validity under "ui.field".
///
/// Don't use it for a whole address: that's the app's address form, and an ``AddressCard`` to show one.
///
/// - Made of: a text field drawn by `fieldSurface(isFocused:isInvalid:)`, a button in ``SecondaryButtonStyle``, a
///   spinner while it checks, ``FactRow``s, a ``StockStatusText``, errors in the ``CaptionLabelStyle`` with an
///   ``Icon``, and Change in the ``TextButtonStyle``.
/// - Used by: an app's product pages and checkout.
public struct DeliveryCheck: View {
    private let postalCode: Binding<String>
    private let estimate: DeliveryEstimate?
    private let label: Text?
    private let isValid: (String) -> Bool
    private let check: @MainActor (String) async throws -> Void

    /// Creates a delivery check.
    ///
    /// - Parameters:
    ///   - postalCode: The code typed; the app may set it, such as from a saved address.
    ///   - estimate: The app's answer for the code, or nil before a check.
    ///   - label: The field's name, such as "PIN code"; nil, the default, for "Postal code".
    ///   - isValid: Whether a code, trimmed, is one the app takes, before any check; every code by default.
    ///   - check: Checks the code, trimmed, and updates the app's estimate; it throws where it can't check, as when the
    ///     network fails.
    public init(
        postalCode: Binding<String>,
        estimate: DeliveryEstimate?,
        label: Text? = nil,
        isValid: @escaping (String) -> Bool = { _ in true },
        check: @escaping @MainActor (String) async throws -> Void
    ) {
        self.postalCode = postalCode
        self.estimate = estimate
        self.label = label
        self.isValid = isValid
        self.check = check
    }

    @Environment(\.resolvedTheme) private var theme
    @Environment(\.locale) private var locale
    @Environment(\.announcer) private var announcer
    @EnvironmentLog private var log
    @FocusState private var isFocused: Bool
    /// The code the app is checking; nil while no check runs.
    @State private var checking: String?
    /// Whether the last code tapped was refused by the app's rule.
    @State private var isInvalid = false
    /// Whether the last check threw.
    @State private var didFail = false
    /// Whether the person asked to change the code checked, which brings the field back.
    @State private var isEditing = false
    /// How many checks have ended without throwing: each one's outcome is told, even the same as the last.
    @State private var finishedChecks = 0

    /// The check.
    public var body: some View {
        let metrics = DeliveryCheckMetrics(theme.components.deliveryCheck, in: theme)
        let events = DeliveryCheckEvents(log: log)
        VStack(alignment: .leading, spacing: metrics.spacing) {
            if estimate == nil || isEditing || checking != nil {
                entry(metrics: metrics, events: events)
                if isInvalid {
                    error(DeliveryCheckLook.invalidWords)
                } else if didFail {
                    error(DeliveryCheckLook.failedWords)
                }
            } else {
                checked(metrics: metrics, events: events)
            }
            if let estimate, !isEditing {
                DeliveryCheckEstimate(estimate: estimate)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .task(id: checking) {
            guard let code = checking else { return }
            let outcome = await DeliveryCheckLook.run(
                check,
                code: code,
                events: events,
                locale: locale,
                announcer: announcer
            )
            guard outcome != .cancelled else { return }
            didFail = outcome == .failed
            if outcome == .finished {
                isEditing = false
                finishedChecks += 1
            }
            checking = nil
        }
        .onChange(of: DeliveryCheckMoment(estimate: estimate, finishedChecks: finishedChecks)) {
            // The app's estimate changes while its check runs; the check's end tells it once.
            guard checking == nil, let estimate else { return }
            DeliveryCheckLook.tell(estimate, events: events, locale: locale, announcer: announcer)
        }
        .onChange(of: postalCode.wrappedValue) {
            // The person typing takes the last error away; the app setting the code doesn't.
            if isFocused {
                isInvalid = false
                didFail = false
            }
        }
    }

    /// The field and Check, side by side, or the button under the field at accessibility text sizes.
    private func entry(metrics: DeliveryCheckMetrics, events: DeliveryCheckEvents) -> some View {
        let line = theme.sideBySideLayout(spacing: metrics.spacing, stackedSpacing: metrics.spacing)
        let name = label ?? Text(DeliveryCheckLook.postalCodeWords)
        return line {
            TextField(text: postalCode, prompt: name) {
                name
            }
            .focused($isFocused)
            .postalCodeEntry()
            .autocorrectionDisabled()
            .submitLabel(.done)
            .onSubmit { startChecking(events: events) }
            .disabled(checking != nil)
            .fieldSurface(isFocused: isFocused, isInvalid: isInvalid)
            .frame(maxWidth: .infinity)
            Button {
                startChecking(events: events)
            } label: {
                ZStack {
                    Text(DeliveryCheckLook.checkWords)
                        .opacity(checking == nil ? 1 : 0)
                    if checking != nil {
                        ProgressView()
                    }
                }
            }
            .buttonStyle(.secondary)
            .disabled(checking != nil || DeliveryCheckLook.trimmed(postalCode.wrappedValue).isEmpty)
            .viewAccessibility(DeliveryCheckLook.checkAccessibility(isChecking: checking != nil))
        }
    }

    /// The code checked, "Deliver to 560001", with Change.
    private func checked(metrics: DeliveryCheckMetrics, events: DeliveryCheckEvents) -> some View {
        let line = theme.sideBySideLayout(spacing: metrics.spacing, stackedSpacing: metrics.spacing)
        return line {
            Label {
                Text(DeliveryCheckLook.deliverTo(DeliveryCheckLook.trimmed(postalCode.wrappedValue)))
            } icon: {
                Icon(systemImage: DeliveryCheckLook.deliverToSymbol, coloring: .inherited)
            }
            .textRole(.body)
            .frame(maxWidth: .infinity, alignment: .leading)
            Button {
                DeliveryCheckLook.change(events: events)
                isEditing = true
                isFocused = true
            } label: {
                Text(DeliveryCheckLook.changeWords)
            }
            .buttonStyle(TextButtonStyle())
        }
    }

    /// An error under the field, beside a symbol, so it shows by more than colour.
    private func error(_ words: LocalizedStringResource) -> some View {
        Label {
            Text(words)
        } icon: {
            Icon(systemImage: DeliveryCheckLook.errorSymbol, coloring: .inherited)
        }
        .labelStyle(CaptionLabelStyle(tone: .danger))
    }

    /// Starts checking the typed code, where the app's rule takes it and no check is running.
    private func startChecking(events: DeliveryCheckEvents) {
        guard checking == nil else { return }
        switch DeliveryCheckLook.tapCheck(
            code: postalCode.wrappedValue,
            isValid: isValid,
            events: events,
            locale: locale,
            announcer: announcer
        ) {
        case .nothing:
            break
        case .invalid:
            isInvalid = true
            didFail = false
        case .checking(let code):
            isInvalid = false
            didFail = false
            checking = code
        }
    }
}

/// What a delivery check tells when it changes: the app's estimate, and how many checks have ended.
private struct DeliveryCheckMoment: Equatable {
    let estimate: DeliveryEstimate?
    let finishedChecks: Int
}

/// The app's estimate under a delivery check: its facts where it delivers, "Not available here" where it doesn't, then
/// the app's notes.
private struct DeliveryCheckEstimate: View {
    let estimate: DeliveryEstimate

    @Environment(\.resolvedTheme) private var theme
    @Environment(\.calendar) private var calendar

    var body: some View {
        VStack(alignment: .leading, spacing: theme.spacing.xSmall) {
            if estimate.isDeliverable {
                ForEach(DeliveryCheckLook.facts(of: estimate).map(fact)) { fact in
                    FactRow(fact)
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

    /// `delivery` as a fact: its label and its value, in words.
    private func fact(_ delivery: DeliveryCheckLook.DeliveryFact) -> Fact {
        switch delivery {
        case .arrival(let arrival):
            Fact(id: "arrival", label: Text(DeliveryCheckLook.arrivesWords), value: .shown(days(arrival)))
        case .fee(let fee):
            Fact(
                id: "fee",
                label: Text(DeliveryCheckLook.feeWords),
                value: .shown(
                    PriceFormat.showsFree(fee, zero: .free)
                        ? PriceFormat.free
                        : Text(PriceFormat.shownAmount(of: fee), format: PriceFormat.shownStyle(for: fee))
                )
            )
        case .payOnDelivery(let isTaken):
            Fact(
                id: "payment",
                label: Text(DeliveryCheckLook.payOnDeliveryWords),
                value: .shown(Text(isTaken ? DeliveryCheckLook.availableValue : KitWords.unavailable))
            )
        }
    }

    /// The days of `arrival`: one day, or the first and the last.
    private func days(_ arrival: ClosedRange<Date>) -> Text {
        let day = Date.FormatStyle.dateTime.weekday(.abbreviated).day().month(.abbreviated)
        guard !calendar.isDate(arrival.lowerBound, inSameDayAs: arrival.upperBound) else {
            return Text(arrival.lowerBound, format: day)
        }
        return Text(
            arrival.lowerBound..<arrival.upperBound,
            format: .interval.weekday(.abbreviated).day().month(.abbreviated)
        )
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
    @Previewable @State var estimate: DeliveryEstimate?
    DeliveryCheck(postalCode: $postalCode, estimate: estimate, isValid: { $0.count == 6 }, check: { _ in
        estimate = DeliveryEstimate(
            isDeliverable: true,
            arrival: Date.now...Date.now.addingTimeInterval(2 * 24 * 60 * 60),
            fee: Price(amount: 0, currencyCode: "INR"),
            acceptsPaymentOnDelivery: true
        )
    })
    .padding()
}
