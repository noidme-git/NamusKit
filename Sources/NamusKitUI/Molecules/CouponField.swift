import NamusKitCore
import SwiftUI

/// A field to enter a coupon or promo code and apply it, which shows whether it applied and why not.
///
/// People type a code and tap Apply, or press Return: the app's `apply` checks it, and while it runs the button gives
/// way to a spinner, the field waits, and VoiceOver announces "In progress". The app then gives the code's status:
/// applied, and the field shows the code with a check and a Remove button, with the app's message under it, such as
/// "₹100 off"; or refused, and the field takes danger's edge, with the reason under it beside a symbol, in the kit's
/// words for the reason, "This code has expired", or the app's own. VoiceOver announces the outcome as it comes: "Code
/// applied", or the reason. Where `apply` throws, as when the network fails, the field says "Couldn't apply the code"
/// and VoiceOver announces it. At the accessibility text sizes the button goes under the field. The spacing, the
/// buttons' size and the symbols come from ``CouponFieldTokens``.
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
/// as a check starts and as a code applies; at warning a refused code, with the kit's reason; and at error an `apply`
/// that threw, with the error's summary. Never the code or the app's message.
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
    ///     check it, as when the network fails. The app then sets `status`.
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
    /// Whether the app's `apply` is running.
    @State private var isChecking = false
    /// Whether the last `apply` threw.
    @State private var didFail = false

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
            CouponFieldOutcome(status: status, didFail: didFail, tokens: tokens)
        }
        .task(id: isChecking) {
            guard isChecking else { return }
            didFail = await CouponFieldLook.run(
                apply,
                code: CouponFieldLook.trimmed(code.wrappedValue),
                events: CouponFieldEvents(log: log),
                locale: locale,
                announcer: announcer
            )
            isChecking = false
        }
        .onChange(of: status) { _, status in
            CouponFieldLook.statusChanged(
                to: status,
                events: CouponFieldEvents(log: log),
                locale: locale,
                announcer: announcer
            )
        }
        .onChange(of: code.wrappedValue) {
            didFail = false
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
            .fieldSurface(isFocused: isFocused, isInvalid: CouponFieldLook.isRejected(status))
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
                Text(CouponFieldLook.removeWords)
            }
            .buttonStyle(.secondary)
        } else {
            Button(action: startApplying) {
                ZStack {
                    Text(CouponFieldLook.applyWords)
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

    /// Starts applying the typed code, where there is one and no check is running.
    private func startApplying() {
        if CouponFieldLook.tapApply(
            code: code.wrappedValue,
            isChecking: isChecking,
            events: CouponFieldEvents(log: log),
            locale: locale,
            announcer: announcer
        ) {
            didFail = false
            isChecking = true
        }
    }
}

/// The line under a coupon field: the app's message for an applied code, the reason a code was refused, or that the
/// check failed, each beside a symbol, so it shows by more than colour.
private struct CouponFieldOutcome: View {
    let status: CouponField.Status
    let didFail: Bool
    let tokens: CouponFieldTokens

    @Environment(\.resolvedTheme) private var theme

    var body: some View {
        if let outcome = CouponFieldLook.outcome(status: status, didFail: didFail) {
            HStack(alignment: .firstTextBaseline, spacing: theme.spacing.xSmall) {
                Icon(
                    systemImage: outcome.isSuccess
                        ? tokens.appliedSymbol ?? CouponFieldLook.appliedSymbol
                        : tokens.rejectedSymbol ?? CouponFieldLook.rejectedSymbol,
                    coloring: outcome.isSuccess ? .success : .danger
                )
                outcome.words
                    .foregroundStyle(outcome.isSuccess ? theme.palette.success.text : theme.palette.danger.text)
                    .textRole(.footnote)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .textMarkRoom(.vertical)
            .viewAccessibility(ViewAccessibility(element: .combined))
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

/// What a coupon field says, what VoiceOver hears of it, and what its buttons and the app's check do.
enum CouponFieldLook {
    /// The symbol before an applied code and its message, unless the tokens give another.
    static let appliedSymbol = "checkmark.circle.fill"
    /// The symbol before why a code was refused, or that the check failed, unless the tokens give another.
    static let rejectedSymbol = "exclamationmark.circle.fill"

    /// What the line under the field says: the words, and whether they're good news.
    struct Outcome {
        /// The words.
        let words: Text
        /// Whether a code applied, rather than was refused or couldn't be checked.
        let isSuccess: Bool
    }

    /// `code` less the spaces and line breaks at either end, as the app's `apply` is given it.
    static func trimmed(_ code: String) -> String {
        code.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Whether `status` is a refused code.
    static func isRejected(_ status: CouponField.Status) -> Bool {
        if case .rejected = status { true } else { false }
    }

    /// The line under the field for `status`, or that the check failed (`didFail`), which a refusal outranks; nil for
    /// none.
    static func outcome(status: CouponField.Status, didFail: Bool) -> Outcome? {
        switch status {
        case .applied(let message?):
            Outcome(words: message, isSuccess: true)
        case .rejected(let reason, let message):
            Outcome(words: message ?? Text(words(for: reason)), isSuccess: false)
        case .applied(nil), .unapplied:
            didFail ? Outcome(words: Text(failedWords), isSuccess: false) : nil
        }
    }

    /// What a tap on Apply, or Return, does: nothing while a check runs or with no code typed; else writes the tap,
    /// and that the check starts, and announces "In progress" in `locale` through `announcer`. Returns whether the
    /// check starts.
    @MainActor
    static func tapApply(
        code: String,
        isChecking: Bool,
        events: CouponFieldEvents,
        locale: Locale,
        announcer: Announcer
    ) -> Bool {
        guard !isChecking, !trimmed(code).isEmpty else { return false }
        events.applyTapped()
        events.status(.checking)
        InProgressAnnouncement.announce(in: locale, through: announcer)
        return true
    }

    /// Runs the app's `apply` with `code`. Where it throws, writes the failure to `events` and announces it in `locale`
    /// through `announcer`; a check cancelled because the field went away is neither. Returns whether it failed.
    @MainActor
    static func run(
        _ apply: @MainActor (String) async throws -> Void,
        code: String,
        events: CouponFieldEvents,
        locale: Locale,
        announcer: Announcer
    ) async -> Bool {
        do {
            try await apply(code)
            return false
        } catch is CancellationError {
            return false
        } catch {
            events.applyFailed(error)
            announcer.announce(SpokenTitle.resource(failedWords).resolved(in: locale))
            return true
        }
    }

    /// The app set `status`: an applied code is written and announced, and a refused one written at warning with its
    /// reason and announced in the kit's words for it, in `locale` through `announcer`.
    @MainActor
    static func statusChanged(
        to status: CouponField.Status,
        events: CouponFieldEvents,
        locale: Locale,
        announcer: Announcer
    ) {
        switch status {
        case .applied:
            events.status(.applied)
            announcer.announce(SpokenTitle.resource(codeAppliedWords).resolved(in: locale))
        case .rejected(let reason, _):
            events.rejected(reason)
            announcer.announce(SpokenTitle.resource(words(for: reason)).resolved(in: locale))
        case .unapplied:
            break
        }
    }

    /// Writes the tap on Remove to `events`, then removes the code.
    static func remove(events: CouponFieldEvents, remove: () -> Void) {
        events.removeTapped()
        remove()
    }

    /// What VoiceOver hears of the text field: the system's reading, by the app's label or "Coupon code"; Voice
    /// Control answers to it.
    static func fieldAccessibility(label: Text?) -> ViewAccessibility {
        let name = label.map(ViewAccessibility.Words.given) ?? .kit(couponCodeWords)
        return ViewAccessibility(inputLabels: [name])
    }

    /// What VoiceOver hears of an applied code: one element, the field's label, with the code and "Applied" as its
    /// value.
    static func appliedAccessibility(code: String, label: Text?) -> ViewAccessibility {
        let name = label.map(ViewAccessibility.Words.given) ?? .kit(couponCodeWords)
        let value = SpokenList.joined([Text(verbatim: code), Text(appliedWords)]) ?? Text(appliedWords)
        return ViewAccessibility(element: .ignoringParts, label: .words(name), value: .given(value))
    }

    /// What VoiceOver hears of Apply: its title, as the system reads a button, with "In progress" as its value while
    /// the app checks the code.
    static func applyAccessibility(isChecking: Bool) -> ViewAccessibility {
        ViewAccessibility(value: isChecking ? InProgressAnnouncement.value : nil)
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
