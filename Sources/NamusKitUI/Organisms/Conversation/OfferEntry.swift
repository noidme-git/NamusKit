import NamusKitCore
import SwiftUI

extension View {
    /// Presents the kit's sheet for an amount to offer while `isPresented` is true: a field named "Offer", or
    /// "Counteroffer" for a counter, that takes the amount in `currencyCode`, its symbol beside the digits, and Send.
    /// The sheet stays open while the app sends the amount: Close, a swipe and VoiceOver's escape wait until it
    /// answers.
    ///
    /// ```swift
    /// OfferCard(offer) { step in
    ///     if step == .counter {
    ///         isCountering = true
    ///     } else {
    ///         Task { await conversation.respond(to: offer.id, with: step) }
    ///     }
    /// }
    /// .offerEntry(
    ///     isPresented: $isCountering,
    ///     step: .counter,
    ///     currencyCode: offer.price.currencyCode,
    ///     suggested: offer.price.amount
    /// ) { amount in
    ///     try await conversation.respond(to: offer.id, with: .counter, amount: amount)
    /// }
    /// ```
    ///
    /// The field opens with `suggested` in it, or empty, and has the keyboard, the number pad, as the sheet opens; the
    /// amount is typed as ``FormField`` takes money, in the currency's digits, written as the locale writes it once the
    /// person leaves the field. Send with no amount, or zero, says "Enter an amount above zero" under the field and
    /// sends nothing. While the app's `onSend` runs, Send shows a spinner and waits, VoiceOver announces "In progress",
    /// and the amount can't change; it runs to its end even where the app takes the sheet away. Once the amount went,
    /// the sheet closes; where `onSend` throws, the sheet stays, with "Couldn't do that. Try again." under the field,
    /// to send again; where the app stops its own work by throwing `CancellationError`, the sheet stays and says
    /// nothing.
    /// The message under the field goes as the person changes the amount.
    ///
    /// VoiceOver reads the sheet as a container its escape closes: Close, then the field by its name and the
    /// currency's, "Counteroffer, Indian rupees", with the message under it as its hint, then Send. Every part grows
    /// with Dynamic Type and mirrors in right-to-left languages; the sheet is the theme's ``SurfaceRole/sheet``
    /// surface.
    ///
    /// It writes to the log under "ui.offer-entry": at notice as it shows, with the step; at info each Send, the amount
    /// sent and how the sheet closed, by its close button, VoiceOver's escape or elsewhere; at warning an amount it
    /// refused, with the kind of problem; at error an `onSend` that threw, with the error's summary, never for work the
    /// app cancelled. Never the amount. Its field and its bar write their own.
    ///
    /// - Parameters:
    ///   - isPresented: Whether the sheet shows. The sheet sets it to false once the amount went.
    ///   - step: The step the amount makes: ``OfferSummary/Step/make`` for a first offer, or
    ///     ``OfferSummary/Step/counter`` to answer one with another amount.
    ///   - currencyCode: The ISO 4217 code of the money the amount is in, such as "INR".
    ///   - suggested: The amount the field opens with, such as the one being countered; none by default.
    ///   - onSend: How the app sends the amount, above zero. Throw where it fails, and the sheet says so, or
    ///     `CancellationError` where the app stopped it itself, which isn't a failure.
    ///
    /// - Made of: a system sheet holding a navigation stack with a ``FormField`` that takes money, Close, and an
    ///   ``ActionBar`` with Send, on the sheet surface.
    /// - Used by: an app's offers in conversations, where a person makes an offer or answers one with Counter.
    public func offerEntry(
        isPresented: Binding<Bool>,
        step: OfferSummary.Step,
        currencyCode: String,
        suggested: Decimal? = nil,
        onSend: @escaping @MainActor (Decimal) async throws -> Void
    ) -> some View {
        modifier(
            OfferEntryPresenter(
                isPresented: isPresented,
                step: step,
                currencyCode: currencyCode,
                suggested: suggested,
                onSend: onSend
            )
        )
    }
}

/// Presents the offer sheet while `isPresented` is true: the one presenter of it, which the sheet closes once its
/// amount went.
private struct OfferEntryPresenter: ViewModifier {
    @Binding var isPresented: Bool
    let step: OfferSummary.Step
    let currencyCode: String
    let suggested: Decimal?
    let onSend: @MainActor (Decimal) async throws -> Void

    func body(content: Content) -> some View {
        content.sheet(isPresented: $isPresented) {
            OfferEntrySheet(
                step: step,
                currencyCode: currencyCode,
                suggested: suggested,
                close: { isPresented = false },
                onSend: onSend
            )
        }
    }
}

/// The offer sheet's content: the field in a navigation stack, with Close, over the bar with Send, on the sheet
/// surface; a container VoiceOver's escape closes, as a kit sheet is, while nothing sends.
struct OfferEntrySheet: View {
    private let step: OfferSummary.Step
    private let currencyCode: String
    private let close: @MainActor () -> Void
    private let onSend: @MainActor (Decimal) async throws -> Void

    /// The sheet for `step` in `currencyCode`, its field holding `suggested` as it first appears; `close` takes it
    /// away, and `onSend` sends the amount.
    init(
        step: OfferSummary.Step,
        currencyCode: String,
        suggested: Decimal?,
        close: @escaping @MainActor () -> Void,
        onSend: @escaping @MainActor (Decimal) async throws -> Void
    ) {
        self.step = step
        self.currencyCode = currencyCode
        self.close = close
        self.onSend = onSend
        _amount = State(initialValue: suggested)
    }

    @Environment(\.resolvedTheme) private var theme
    @EnvironmentLog private var log
    /// The amount typed; nil while the field is empty. It starts as the app's suggestion.
    @State private var amount: Decimal?
    /// What the last Send left under the field: the kit's words for an amount it refused, or for a failure, until the
    /// amount changes or it sends again.
    @State private var problem: ValidationMessage?
    /// The app's `onSend` sending the amount, or ended and not yet told; nil while none is.
    @State private var sending: Task<OfferEntryLook.Outcome, Never>?
    /// How the person closed the sheet; nil where it closed some other way.
    @State private var closing: SheetCloseSource?
    @FocusState private var isAmountFocused: Bool

    var body: some View {
        let events = OfferEntryEvents(log: log)
        let isSending = sending != nil
        NavigationStack {
            ScrollView {
                FormField(
                    Text(OfferEntryLook.title(for: step)),
                    value: $amount,
                    format: .currency(code: currencyCode),
                    error: problem
                )
                .focused($isAmountFocused)
                .padding(theme.spacing.large)
            }
            .disabled(isSending)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button {
                        closeSheet(by: .closeButton, isSending: isSending)
                    } label: {
                        Text(KitWords.close)
                    }
                    .disabled(isSending)
                }
            }
            .safeAreaInset(edge: .bottom) {
                ActionBar(isLoading: isSending, primary: BarAction(KitWords.send, isEnabled: !isSending) {
                    send(events: events)
                })
            }
        }
        .viewAccessibility(SheetChromeLook.accessibility) { (source: SheetCloseSource) in
            closeSheet(by: source, isSending: isSending)
        }
        .interactiveDismissDisabled(isSending)
        .sheetSurface()
        .onAppear {
            events.shown(step: step)
            isAmountFocused = true
        }
        .onDisappear {
            events.closed(source: closing ?? .elsewhere)
        }
        .onOutcome(of: $sending) { outcome in
            problem = outcome.problem
            if outcome.closes {
                close()
            }
        }
        .onChange(of: amount) {
            problem = nil
        }
    }

    /// Checks the amount and, where it can go, starts sending it through the app's `onSend`; else says why under the
    /// field. Nothing while an amount sends.
    private func send(events: OfferEntryEvents) {
        guard sending == nil else { return }
        switch OfferEntryLook.check(amount, events: events) {
        case .refused(let refusal):
            problem = refusal
        case .send(let amount):
            problem = nil
            sending = AwaitedWork.start { [onSend] in
                await OfferEntryLook.send(amount, events: events, onSend: onSend)
            }
        }
    }

    /// Closes the sheet, noting how, so it writes it as it goes; nothing while an amount sends.
    private func closeSheet(by source: SheetCloseSource, isSending: Bool) {
        guard !isSending else { return }
        closing = source
        close()
    }
}

/// What the offer sheet says, what it refuses and how it sends: pure value code but the functions that write to the
/// log or run the app's `onSend`.
enum OfferEntryLook {
    /// What Send found in the field.
    enum Check {
        /// An amount above zero, to send.
        case send(Decimal)
        /// No amount, or zero: the message under the field says so.
        case refused(ValidationMessage)
    }

    /// How sending the amount came out.
    enum Outcome: Sendable, Equatable {
        /// The app's `onSend` sent it.
        case sent
        /// The app's `onSend` threw: it couldn't send.
        case failed
        /// The app stopped its own work, which isn't a failure: the sheet shows nothing of it.
        case cancelled

        /// What shows under the field after it: the kit's words for a failure, or nothing.
        var problem: ValidationMessage? {
            self == .failed ? ValidationMessage(KitWords.couldNotDoThat) : nil
        }

        /// Whether the sheet closes after it: once the amount went.
        var closes: Bool {
            self == .sent
        }
    }

    /// What the sheet's field is named, over it: "Offer", or "Counteroffer" for a counter, as the offer's card says
    /// over its amount.
    static func title(for step: OfferSummary.Step) -> LocalizedStringResource {
        OfferCardLook.caption(for: step)
    }

    /// "Enter an amount above zero": under the field, after Send with no amount or zero.
    static let amountProblem = LocalizedStringResource(
        "Enter an amount above zero",
        bundle: #bundle,
        comment: """
            Under the field where a person enters an amount to offer another person in a conversation, when they \
            tapped Send with no amount, or zero: it tells them what to enter.
            """
    )

    /// What Send makes of `amount`: an amount above zero to send, or the field's message, by the kind of problem:
    /// missing where there's none, other for zero. Writes the tap to `events`, and the refusal with its kind.
    static func check(_ amount: Decimal?, events: OfferEntryEvents) -> Check {
        events.sendTapped()
        guard let amount else {
            return refused(ValidationMessage(amountProblem, reason: .missing), events: events)
        }
        guard amount > 0 else {
            return refused(ValidationMessage(amountProblem, reason: .other), events: events)
        }
        return .send(amount)
    }

    /// `refusal`, written to `events` with its kind.
    private static func refused(_ refusal: ValidationMessage, events: OfferEntryEvents) -> Check {
        events.refused(refusal.reason)
        return .refused(refusal)
    }

    /// Sends `amount` through the app's `onSend`, and how it came out, writing it to `events`: the amount sent, or an
    /// `onSend` that threw, with the error's summary; work the app cancelled writes nothing
    /// (``AwaitedWork/wasCancelled(_:)``).
    @MainActor
    static func send(
        _ amount: Decimal,
        events: OfferEntryEvents,
        onSend: @MainActor (Decimal) async throws -> Void
    ) async -> Outcome {
        do {
            try await onSend(amount)
            events.sent()
            return .sent
        } catch {
            guard !AwaitedWork.wasCancelled(error) else { return .cancelled }
            events.sendFailed(error)
            return .failed
        }
    }
}

/// What the offer sheet writes to the log, under "ui.offer-entry": the step it shows for, each Send, an amount it
/// refused, with the kind of problem, the amount sent or a failure, and how it closed. Never the amount.
struct OfferEntryEvents {
    private let log: Log

    /// The category its entries carry.
    static let category = "ui.offer-entry"

    /// Events written to `log`, under the sheet's category.
    init(log: Log) {
        self.log = log.component(Self.category)
    }

    /// The sheet shows, for an amount that takes `step`.
    func shown(step: OfferSummary.Step) {
        log.notice("shown step=\(name: step)")
    }

    /// A person tapped Send.
    func sendTapped() {
        log.info("sendTapped")
    }

    /// Send found no amount it could send, for `reason`.
    func refused(_ reason: ValidationMessage.Reason) {
        log.warning("refused reason=\(name: reason)")
    }

    /// The app's `onSend` sent the amount.
    func sent() {
        log.info("sent")
    }

    /// The app's `onSend` threw `error`.
    func sendFailed(_ error: any Error) {
        log.error("sendFailed error=\(error)")
    }

    /// The sheet went, as `source` says.
    func closed(source: SheetCloseSource) {
        log.info("closed source=\(name: source)")
    }
}

#Preview("Offer entry") {
    @Previewable @State var isPresented = true
    ThemesPreview {
        Button(String("Counter")) {
            isPresented = true
        }
        .offerEntry(isPresented: $isPresented, step: .counter, currencyCode: "INR", suggested: 4_000) { _ in }
    }
}
