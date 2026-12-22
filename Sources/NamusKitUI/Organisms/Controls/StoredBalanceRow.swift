import NamusKitCore
import SwiftUI

/// A stored balance the person can put towards this order, such as a gift card's, points, a wallet or store credit:
/// one checkbox toggle with the balance's name and what there is to use, and, while it's on, what it pays and what's
/// left to pay another way.
///
/// Every line is the app's words, amounts and all, such as "₹500 available", "₹200 applied" and "Pay ₹300 another
/// way": the row works out none of them, so it never shows a balance or a sum the app didn't give. Where the balance
/// covers the whole order, the app gives no `remainder`, and its `applied` line can say so. The row shows the app's
/// `isOn` as it is, off unless the app knows the person chose the balance before, and only a person's tap changes it.
/// While the balance can't be used, the app's `unavailableReason` shows under the lines and the toggle takes no tap,
/// unless it's on, so the person can still turn it off. While the app updates the order with it, the toggle waits, a
/// spinner shows in place of what there is to use, and VoiceOver announces "In progress".
///
/// ```swift
/// StoredBalanceRow(
///     "Gift card balance",
///     available: Text("\(balance, format: .currency(code: "INR")) available"),
///     applied: Text("\(applied, format: .currency(code: "INR")) applied"),
///     remainder: Text("Pay \(rest, format: .currency(code: "INR")) another way"),
///     isOn: $usesGiftCard,
///     isUpdating: checkout.isRepricing
/// )
/// ```
///
/// - States: off; on, with what it pays and what's left; on, covering the order; can't be used, with the app's
///   reason; updating.
/// - Interactions: a tap anywhere on the row turns it on or off.
///
/// VoiceOver reads it as one toggle, by its name and what there is to use, then, while it's on, what it pays and
/// what's left, selected while it's on. While the balance can't be used, the app's reason is its value; while the app
/// updates it, "In progress" is. The name and the balance sit side by side, the balance at the trailing end, and
/// stack at accessibility sizes; every line wraps and starts at the leading edge, so it mirrors in right-to-left
/// languages. Its spacing and its text come from the theme.
///
/// It writes to the log under "ui.stored-balance-row": at info, a person turning it on or off; at debug, that it
/// showed a balance that can't be used. Never an amount, a balance or the app's words. Its toggle writes its own taps.
///
/// Don't use it for a way to pay: that's a ``PaymentMethodRow``. Don't use it for an offer's code: that's a
/// ``CouponField``.
///
/// - Made of: a `Toggle` in the ``SelectionMarkToggleStyle`` whose label holds the name and the app's lines in text
///   roles, the name and the balance side by side as the theme lays them out, and a `ProgressView`.
/// - Used by: an app's checkout, where a balance pays for some or all of an order.
public struct StoredBalanceRow: View {
    private let title: Text
    private let available: Text
    private let applied: Text?
    private let remainder: Text?
    private let isOn: Binding<Bool>
    private let unavailableReason: Text?
    private let isUpdating: Bool

    /// Creates a stored balance's row named by a localized string from the app's main bundle.
    ///
    /// - Parameters:
    ///   - titleKey: The balance's name, such as "Gift card balance".
    ///   - available: The app's line for what there is to use, such as "₹500 available".
    ///   - applied: The app's line for what the balance pays on this order, shown while it's on; none by default.
    ///   - remainder: The app's line for what's left to pay another way, shown while it's on; none by default.
    ///   - isOn: Whether the person puts the balance towards the order, which the toggle changes.
    ///   - unavailableReason: The app's reason the balance can't be used now; nil, the default, while it can.
    ///   - isUpdating: Whether the app is updating the order with the balance: the toggle waits. False by default.
    public init(
        _ titleKey: LocalizedStringKey,
        available: Text,
        applied: Text? = nil,
        remainder: Text? = nil,
        isOn: Binding<Bool>,
        unavailableReason: Text? = nil,
        isUpdating: Bool = false
    ) {
        self.init(
            Text(titleKey),
            available: available,
            applied: applied,
            remainder: remainder,
            isOn: isOn,
            unavailableReason: unavailableReason,
            isUpdating: isUpdating
        )
    }

    /// Creates a stored balance's row named by a localized string resource.
    @_disfavoredOverload
    public init(
        _ titleResource: LocalizedStringResource,
        available: Text,
        applied: Text? = nil,
        remainder: Text? = nil,
        isOn: Binding<Bool>,
        unavailableReason: Text? = nil,
        isUpdating: Bool = false
    ) {
        self.init(
            Text(titleResource),
            available: available,
            applied: applied,
            remainder: remainder,
            isOn: isOn,
            unavailableReason: unavailableReason,
            isUpdating: isUpdating
        )
    }

    /// Creates a stored balance's row named by a string shown as it is.
    @_disfavoredOverload
    public init<Title: StringProtocol>(
        _ title: Title,
        available: Text,
        applied: Text? = nil,
        remainder: Text? = nil,
        isOn: Binding<Bool>,
        unavailableReason: Text? = nil,
        isUpdating: Bool = false
    ) {
        self.init(
            Text(title),
            available: available,
            applied: applied,
            remainder: remainder,
            isOn: isOn,
            unavailableReason: unavailableReason,
            isUpdating: isUpdating
        )
    }

    /// Creates a stored balance's row named by a `Text` you have formatted or styled.
    ///
    /// - Parameters:
    ///   - title: The balance's name, such as "Gift card balance".
    ///   - available: The app's line for what there is to use, such as "₹500 available".
    ///   - applied: The app's line for what the balance pays on this order, shown while it's on; none by default.
    ///   - remainder: The app's line for what's left to pay another way, shown while it's on; none by default, as
    ///     where the balance covers the whole order.
    ///   - isOn: Whether the person puts the balance towards the order, which the toggle changes.
    ///   - unavailableReason: The app's reason the balance can't be used now; nil, the default, while it can.
    ///   - isUpdating: Whether the app is updating the order with the balance: the toggle waits. False by default.
    public init(
        _ title: Text,
        available: Text,
        applied: Text? = nil,
        remainder: Text? = nil,
        isOn: Binding<Bool>,
        unavailableReason: Text? = nil,
        isUpdating: Bool = false
    ) {
        self.title = title
        self.available = available
        self.applied = applied
        self.remainder = remainder
        self.isOn = isOn
        self.unavailableReason = unavailableReason
        self.isUpdating = isUpdating
    }

    @Environment(\.resolvedTheme) private var theme
    @Environment(\.locale) private var locale
    @Environment(\.announcer) private var announcer
    @EnvironmentLog private var log

    /// The row.
    public var body: some View {
        let events = StoredBalanceRowEvents(log: log)
        let isUsable = unavailableReason == nil
        Toggle(isOn: StoredBalanceRowLook.isOn(isOn, events: events)) {
            lines
        }
        .toggleStyle(.selectionMark)
        .disabled(
            !StoredBalanceRowLook.isTakingTaps(isOn: isOn.wrappedValue, isUsable: isUsable, isUpdating: isUpdating)
        )
        .viewAccessibility(StoredBalanceRowLook.accessibility(reason: unavailableReason, isUpdating: isUpdating))
        .onAppear {
            if !isUsable {
                events.unavailable()
            }
        }
        .onChange(of: isUsable) { _, isUsable in
            if !isUsable {
                events.unavailable()
            }
        }
        .onChange(of: isUpdating) { _, isUpdating in
            StoredBalanceRowLook.updatingChanged(isUpdating, locale: locale, announcer: announcer)
        }
    }

    /// The toggle's label: the name and the balance, side by side or stacked; while it's on, what it pays and what's
    /// left; and the app's reason while it can't be used, which VoiceOver hears as the toggle's value instead.
    private var lines: some View {
        VStack(alignment: .leading, spacing: theme.spacing.xxSmall) {
            let layout = theme.sideBySideLayout(
                alignment: .firstTextBaseline,
                spacing: theme.spacing.small,
                stackedSpacing: theme.spacing.xxSmall
            )
            layout {
                title
                    .frame(maxWidth: .infinity, alignment: .leading)
                balance
            }
            if isOn.wrappedValue {
                if let applied {
                    applied
                        .textRole(.secondary)
                }
                if let remainder {
                    remainder
                        .textRole(.secondary)
                }
            }
            if let unavailableReason {
                unavailableReason
                    .textRole(.secondary)
                    .viewAccessibility(.hidden)
            }
        }
    }

    /// What there is to use, or, while the app updates the order, a spinner in its place, which keeps its room so the
    /// lines around it stay where they are.
    private var balance: some View {
        ZStack(alignment: theme.stacksContent ? .leading : .trailing) {
            available
                .textRole(.secondary)
                .opacity(isUpdating ? 0 : 1)
            if isUpdating {
                ProgressView()
                    .controlSize(.small)
                    .viewAccessibility(.hidden)
            }
        }
    }
}

/// What a stored balance's row takes taps for, what VoiceOver hears of it besides its toggle's own reading, what its
/// toggle writes, and its announcement.
enum StoredBalanceRowLook {
    /// Whether the row's toggle takes taps: never while the app updates the order with the balance; while the balance
    /// can't be used, only while it's on, so a person can turn it off, though not on again.
    static func isTakingTaps(isOn: Bool, isUsable: Bool, isUpdating: Bool) -> Bool {
        !isUpdating && (isUsable || isOn)
    }

    /// The toggle's value: "In progress" while the app updates the order with the balance, else the app's `reason` the
    /// balance can't be used, else none, so the toggle reads as on or off.
    static func accessibility(reason: Text?, isUpdating: Bool) -> ViewAccessibility {
        ViewAccessibility(value: isUpdating ? InProgressAnnouncement.value : reason.map(ViewAccessibility.Words.given))
    }

    /// `isOn`, as the row's toggle changes it: each change a person makes is written to `events` before the app's
    /// binding takes it; a set to the value it holds writes nothing.
    static func isOn(_ isOn: Binding<Bool>, events: StoredBalanceRowEvents) -> Binding<Bool> {
        Binding {
            isOn.wrappedValue
        } set: { newValue in
            guard newValue != isOn.wrappedValue else { return }
            events.toggled(isOn: newValue)
            isOn.wrappedValue = newValue
        }
    }

    /// The app started or stopped updating the order with the balance: announced in `locale` through `announcer` as
    /// it starts.
    @MainActor
    static func updatingChanged(_ isUpdating: Bool, locale: Locale, announcer: Announcer) {
        guard isUpdating else { return }
        InProgressAnnouncement.announce(in: locale, through: announcer)
    }
}

/// What a stored balance's row writes to the log, under "ui.stored-balance-row": a person turning it on or off, and
/// that it showed a balance that can't be used. Never an amount, a balance or the app's words.
struct StoredBalanceRowEvents {
    private let log: Log

    /// The category its entries carry.
    static let category = "ui.stored-balance-row"

    /// Events written to `log`, under the row's category.
    init(log: Log) {
        self.log = log.component(Self.category)
    }

    /// A person put the balance towards the order, `isOn`, or took it off.
    func toggled(isOn: Bool) {
        log.info("toggled isOn=\(isOn)")
    }

    /// The row showed a balance that can't be used now.
    func unavailable() {
        log.debug("unavailable")
    }
}

#Preview("Stored balance row") {
    @Previewable @State var isOn = true
    ThemesPreview {
        VStack(alignment: .leading) {
            StoredBalanceRow(
                Text(verbatim: "Gift card balance"),
                available: Text(verbatim: "₹500 available"),
                applied: Text(verbatim: "₹200 applied"),
                remainder: Text(verbatim: "Pay ₹300 another way"),
                isOn: $isOn
            )
            StoredBalanceRow(
                Text(verbatim: "Store credit"),
                available: Text(verbatim: "₹80 available"),
                isOn: .constant(false),
                unavailableReason: Text(verbatim: "Can't be used with pay on delivery")
            )
            StoredBalanceRow(
                Text(verbatim: "Wallet"),
                available: Text(verbatim: "₹1,200 available"),
                applied: Text(verbatim: "Covers your whole order"),
                isOn: .constant(true),
                isUpdating: true
            )
        }
        .frame(width: 320)
    }
}
