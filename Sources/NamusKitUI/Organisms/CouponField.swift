import NamusKitCore
import SwiftUI

/// A field to enter a coupon or promo code and apply it, which shows whether it applied and why not.
///
/// It's a ``CheckedField`` whose answer is the app's `status`. People type a code under the field's label, "Coupon
/// code" or the app's own, and tap Apply, or press Return: the app's `apply` checks it, and while it runs the button
/// gives way to a spinner, the field waits, and VoiceOver announces "In progress". It runs to its end even where the
/// field goes first, and the field tells the outcome only while it's there. The app then gives the code's status:
/// applied, and the field shows the code with a check and a Remove button, with the app's message under it, such as
/// "₹100 off"; or refused, and the field takes danger's edge, with the reason under it beside a symbol, in the kit's
/// words for the reason, "This code has expired", or the app's own, and plays the theme's warning haptic. Once each
/// check ends, and whenever the app changes the status outside one, VoiceOver hears the outcome: "Code applied", or
/// the reason, announced; where the app gives its own message, VoiceOver moves to the line, which reads it. As the
/// person edits the code, a refusal shown for the last one goes. Where `apply` throws, as when the network fails, the
/// field says "Couldn't apply the code" and VoiceOver announces it. At the accessibility text sizes the button goes
/// under the field. The spacing comes from ``CouponFieldTokens``; the lines' symbols and the buttons are a checked
/// field's, and an applied code keeps the filled check a ``PromotionTile`` shows for an offer in use.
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
/// "Coupon code", with the code and "Applied" as its value; and the Apply and Remove buttons by their titles. The label
/// above is drawn only. Voice Control answers to the same names, and each button takes the keyboard's focus ring.
///
/// It writes to the log under "ui.coupon-field": at info Remove when a person taps it; at debug a code that applies;
/// at warning a refused code, with the kit's reason, as the app's status says so. Its field writes the checks under
/// "ui.checked-field": Apply, a code refused and an `apply` that threw, with the error's summary. Never the code or
/// the app's message.
///
/// Don't check the code inside the app's view of it: the app's `apply` checks it, and its status says the outcome.
/// Don't hide why a code was refused.
///
/// - Made of: a ``CheckedField`` for the code, with the app's status as its answer; once applied, the code in a
///   field's layout with Remove in ``SecondaryButtonStyle``, in a ``LabelledInput``, and the app's message in a checked
///   field's line.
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
    ///   - label: What the field is called, shown above it and read by VoiceOver and Voice Control; "Coupon code" by
    ///     default.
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
        // A one-time seed: the status's changes keep it from then on.
        _hasShownAppliedCode = State(initialValue: CouponFieldLook.isApplied(status))
    }

    @Environment(\.resolvedTheme) private var theme
    @Environment(\.locale) private var locale
    @Environment(\.announcer) private var announcer
    @EnvironmentLog private var log
    /// Whether VoiceOver is on the app's message under an applied code, moved there to read it.
    @AccessibilityFocusState private var isReadingMessage: Bool
    /// Whether an applied code has shown. The field for a code appears after that only in its place, so the refusal
    /// it appears with is news, which it tells.
    @State private var hasShownAppliedCode: Bool

    /// The field.
    public var body: some View {
        let tokens = theme.components.couponField
        let spacing = TokenSafety.spacing(tokens.spacing, in: theme, standard: theme.spacing.small)
        let name = label ?? Text(CouponFieldLook.couponCodeWords)
        Group {
            if case .applied(let message) = status {
                LabelledInput(name, help: nil, error: nil, isRequired: false, naming: nil, count: 0, limit: nil) {
                    applied(message: message, spacing: spacing)
                }
            } else {
                CheckedField(
                    name,
                    text: code,
                    prompt: nil,
                    actionTitle: Text(KitWords.apply),
                    validate: { _ in nil },
                    failureWords: CouponFieldLook.failedWords,
                    spacing: spacing,
                    answers: .held(CouponFieldLook.refusal(status), tellsOnAppear: hasShownAppliedCode, work: apply)
                )
                .couponEntry()
            }
        }
        .onChange(of: status) { _, status in
            if CouponFieldLook.isApplied(status) {
                hasShownAppliedCode = true
            }
            isReadingMessage = CouponFieldLook.tell(
                status,
                events: CouponFieldEvents(log: log),
                locale: locale,
                announcer: announcer
            )
        }
    }

    /// The code applied, with a check, beside Remove, and the app's message under them.
    private func applied(message: Text?, spacing: CGFloat) -> some View {
        let line = theme.sideBySideLayout(spacing: spacing, stackedSpacing: spacing)
        return VStack(alignment: .leading, spacing: spacing) {
            line {
                HStack(spacing: theme.spacing.small) {
                    Icon(systemImage: CouponFieldLook.appliedSymbol, coloring: .success)
                    Text(verbatim: code.wrappedValue)
                        .textRole(.label)
                        .monospaced()
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .fieldLayout(isFocused: false, isInvalid: false)
                .viewAccessibility(CouponFieldLook.appliedAccessibility(code: code.wrappedValue, label: label))
                .frame(maxWidth: .infinity)
                Button {
                    CouponFieldLook.remove(events: CouponFieldEvents(log: log), remove: remove)
                } label: {
                    Text(KitWords.removeOffer)
                }
                .buttonStyle(.secondary)
            }
            if let message {
                CheckedFieldLineView(line: .accepted(message))
                    .accessibilityFocused($isReadingMessage)
            }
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
