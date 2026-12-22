import NamusKitCore
import SwiftUI

/// A field to enter a coupon or promo code and apply it, which shows whether it applied and why not.
///
/// People type a code and tap Apply, or press Return: the app's `apply` checks it, and while it runs the button gives
/// way to a spinner, the field waits, and VoiceOver announces "In progress". It runs to its end even where the field
/// goes first, and the field tells the outcome only while it's there. The app then gives the code's status:
/// applied, and the field shows the code with a check and a Remove button, with the app's message under it, such as
/// "₹100 off"; or refused, and the field takes danger's edge, with the reason under it beside a symbol, in the kit's
/// words for the reason, "This code has expired", or the app's own. Once each check ends, and whenever the app changes
/// the status outside one, VoiceOver hears the outcome, even where it's the same as the last: "Code applied", or the
/// reason, announced; where the app gives its own message, VoiceOver moves to the line, which reads the kit's words
/// with the app's message after them. As the person edits the code, a refusal shown for the last one goes. Where
/// `apply` throws, as when the network fails, the field says "Couldn't apply the code" and VoiceOver announces it. At
/// the accessibility text sizes the button goes under the field. The spacing, the buttons' size and the symbols come
/// from ``CouponFieldTokens``.
///
/// ```swift
/// CouponField(code: $cart.couponCode, status: cart.couponStatus) { code in
///     try await cart.applyCoupon(code)
/// } remove: {
///     cart.removeCoupon()
/// }
/// ```
///
/// VoiceOver reads the field as a text field, by the app's label or "Coupon code"; an applied code as one element,
/// "Coupon code", with the code and "Applied" as its value; and the Apply and Remove buttons by their titles. Voice
/// Control answers to the same names, and each button takes the keyboard's focus ring.
///
/// It writes to the log under "ui.coupon-field": at info Apply and Remove when a person taps them; at debug its status
/// as a check starts and as a code applies; at warning a refused code, with the kit's reason, at each check that ends
/// in one; and at error an `apply` that threw, with the error's summary. Never the code or the app's message.
///
/// Don't check the code inside the app's view of it: the app's `apply` checks it, and its status says the outcome.
/// Don't hide why a code was refused.
///
/// - Made of: a text field drawn by `fieldSurface(isFocused:isInvalid:)`, a button in ``SecondaryButtonStyle``, a
///   spinner while it checks, and the outcome's ``Icon`` and words in a text role.
/// - Used by: an app's checkout, cart and subscription screens.
public struct CouponField: View {
    /// Where a code stands, as the app knows it.
    public enum Status: Sendable, Equatable {
        /// No code is applied: people may type one.
        case unapplied
        /// The code applied, with the app's words for what it gives, such as "₹100 off"; nil for none.
        case applied(message: Text? = nil)
        /// The code was refused, for `reason`, with the app's words for it, such as "Add ₹200 more to use this code";
        /// nil for the kit's words for the reason.
        case rejected(Rejection, message: Text? = nil)
    }

    /// Why a code was refused: the kit says each in its own words, and writes it to the log.
    public enum Rejection: Sendable, Hashable, CaseIterable {
        /// No such code.
        case invalid
        /// The code has expired.
        case expired
        /// The order or the person isn't eligible for it, such as below its minimum.
        case notEligible
        /// The code has been used as many times as it may be.
        case alreadyUsed
    }

    private let code: Binding<String>
    private let status: Status
    private let label: Text?
    private let apply: @MainActor (String) async throws -> Void
    private let remove: () -> Void

    /// Creates a coupon field.
    ///
    /// - Parameters:
    ///   - code: The code typed, or the code applied.
    ///   - status: Where the code stands, as the app knows it.
    ///   - label: What the field is called, for its prompt, VoiceOver and Voice Control; "Coupon code" by default.
    ///   - apply: Checks and applies the code, given as typed less spaces at either end; throws where it couldn't
    ///     check it, as when the network fails. The app sets `status` before it returns: the field tells the outcome
    ///     once it has.
    ///   - remove: Removes the applied code.
    public init(
        code: Binding<String>,
        status: Status,
        label: Text? = nil,
        apply: @escaping @MainActor (String) async throws -> Void,
        remove: @escaping () -> Void
    ) {
        self.code = code
        self.status = status
        self.label = label
        self.apply = apply
        self.remove = remove
    }

    @Environment(\.resolvedTheme) private var theme
    @Environment(\.locale) private var locale
    @Environment(\.announcer) private var announcer
    @EnvironmentLog private var log
    @FocusState private var isFocused: Bool
    /// The app's `apply` checking the code, or ended and not yet told, with whether it failed; nil while none is.
    @State private var checking: Task<Bool, Never>?
    /// Whether the last `apply` threw.
    @State private var didFail = false
    /// How many checks have ended without throwing: each one's outcome is told, even the same as the last.
    @State private var finishedChecks = 0
    /// Whether the person has edited the code since the last outcome, which takes a refusal or failure away.
    @State private var isEdited = false
    /// Whether VoiceOver is on the line under the field, moved there to read the app's own message.
    @AccessibilityFocusState private var isReadingOutcome: Bool

    /// The field.
    public var body: some View {
        let tokens = theme.components.couponField
        let spacing = TokenSafety.spacing(tokens.spacing, in: theme, standard: theme.spacing.small)
        let line = theme.sideBySideLayout(spacing: spacing, stackedSpacing: spacing)
        VStack(alignment: .leading, spacing: spacing) {
            line {
                field(tokens: tokens)
                    .frame(maxWidth: .infinity)
                button
                    .controlSize(tokens.buttonControlSize ?? .regular)
            }
            CouponFieldOutcome(status: status, didFail: didFail, isEdited: isEdited, tokens: tokens)
                .accessibilityFocused($isReadingOutcome)
        }
        .onOutcome(of: $checking) { failed in
            didFail = failed
            if failed {
                CouponFieldLook.tellFailure(locale: locale, announcer: announcer)
            } else {
                finishedChecks += 1
            }
        }
        .onChange(of: CouponFieldLook.Moment(status: status, finishedChecks: finishedChecks)) { previous, current in
            isEdited = false
            guard CouponFieldLook.tells(from: previous, to: current, isChecking: isChecking) else { return }
            isReadingOutcome = CouponFieldLook.tell(
                current.status,
                events: CouponFieldEvents(log: log),
                locale: locale,
                announcer: announcer
            )
        }
        .onChange(of: code.wrappedValue) {
            // The person typing takes the last refusal away; the app setting the code doesn't.
            if isFocused {
                isEdited = true
            }
        }
    }

    /// The text field, or once applied, the code it holds with a check.
    @ViewBuilder
    private func field(tokens: CouponFieldTokens) -> some View {
        if case .applied = status {
            HStack(spacing: theme.spacing.small) {
                Icon(
                    systemImage: tokens.appliedSymbol ?? CouponFieldLook.appliedSymbol,
                    coloring: .success
                )
                Text(verbatim: code.wrappedValue)
                    .textRole(.label)
                    .monospaced()
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .fieldLayout(isFocused: false, isInvalid: false)
            .viewAccessibility(CouponFieldLook.appliedAccessibility(code: code.wrappedValue, label: label))
        } else {
            TextField(text: code, prompt: label ?? Text(CouponFieldLook.couponCodeWords)) {
                label ?? Text(CouponFieldLook.couponCodeWords)
            }
            .focused($isFocused)
            .autocorrectionDisabled()
            .couponEntry()
            .submitLabel(.done)
            .onSubmit(startApplying)
            .disabled(isChecking)
            .fieldSurface(isFocused: isFocused, isInvalid: CouponFieldLook.isRejected(status) && !isEdited)
            .viewAccessibility(CouponFieldLook.fieldAccessibility(label: label))
        }
    }

    /// Apply, or a spinner while the app checks, or once applied, Remove.
    @ViewBuilder
    private var button: some View {
        if case .applied = status {
            Button {
                CouponFieldLook.remove(events: CouponFieldEvents(log: log), remove: remove)
            } label: {
                Text(KitWords.removeOffer)
            }
            .buttonStyle(.secondary)
        } else {
            Button(action: startApplying) {
                ZStack {
                    Text(KitWords.apply)
                        .opacity(isChecking ? 0 : 1)
                    if isChecking {
                        ProgressView()
                    }
                }
            }
            .buttonStyle(.secondary)
            .disabled(isChecking || CouponFieldLook.trimmed(code.wrappedValue).isEmpty)
            .viewAccessibility(CouponFieldLook.applyAccessibility(isChecking: isChecking))
        }
    }

    /// Whether the app's `apply` is running.
    private var isChecking: Bool {
        checking != nil
    }

    /// Starts applying the typed code, where there is one and no check is running: to its end, whatever becomes of
    /// the field (``AwaitedWork/start(_:)``).
    private func startApplying() {
        let events = CouponFieldEvents(log: log)
        guard CouponFieldLook.tapApply(
            code: code.wrappedValue,
            isChecking: isChecking,
            events: events,
            locale: locale,
            announcer: announcer
        ) else { return }
        didFail = false
        isEdited = false
        let typed = CouponFieldLook.trimmed(code.wrappedValue)
        checking = AwaitedWork.start { [apply] in
            await CouponFieldLook.run(apply, code: typed, events: events)
        }
    }
}

/// The line under a coupon field: the app's message for an applied code, the reason a code was refused, or that the
/// check failed, each beside a symbol, so it shows by more than colour; a refusal or failure goes as the person edits.
private struct CouponFieldOutcome: View {
    let status: CouponField.Status
    let didFail: Bool
    let isEdited: Bool
    let tokens: CouponFieldTokens

    @Environment(\.resolvedTheme) private var theme

    var body: some View {
        if let outcome = CouponFieldLook.outcome(status: status, didFail: didFail, isEdited: isEdited) {
            HStack(alignment: .firstTextBaseline, spacing: theme.spacing.xSmall) {
                Icon(
                    systemImage: outcome.isSuccess
                        ? tokens.appliedSymbol ?? CouponFieldLook.appliedSymbol
                        : tokens.rejectedSymbol ?? CouponFieldLook.rejectedSymbol,
                    coloring: .tone(outcome.tone)
                )
                outcome.words
                    .textLook(outcome.look)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .textMarkRoom(.vertical)
            .viewAccessibility(outcome.accessibility)
        }
    }
}

extension View {
    /// Asks the keyboard for a code: letters in capitals, no suggestions, where the platform offers them.
    @ViewBuilder
    fileprivate func couponEntry() -> some View {
        #if os(iOS)
        textInputAutocapitalization(.characters)
            .keyboardType(.asciiCapable)
        #else
        self
        #endif
    }
}

#Preview("Coupon field") {
    ThemesPreview {
        VStack(spacing: 16) {
            CouponField(code: .constant(""), status: .unapplied) { _ in } remove: {}
            CouponField(
                code: .constant("SAVE10"),
                status: .applied(message: Text(verbatim: "₹100 off"))
            ) { _ in } remove: {}
            CouponField(code: .constant("OLD50"), status: .rejected(.expired)) { _ in } remove: {}
        }
        .frame(width: 300)
    }
}
