import SwiftUI

/// A way to pay, as the content of a row people choose in a ``ChoiceGroup``: its logo, its name, a line about it, any
/// fee it adds, and a badge, such as "Popular".
///
/// The app passes everything it shows: the logo as an image of its own, the words, and the fee as a ``Price``; the kit
/// draws them and takes no payment. The fee shows beside the name, "₹40 fee", in the person's locale, so a cost is seen
/// before the method is chosen; a fee of zero adds nothing, so it shows as no fee. The ``ChoiceGroup`` around the row
/// draws its mark, takes the tap, and shows why it can't be chosen where the app gives a reason; with
/// ``ChoiceGroup/expandedContent(_:)``, it opens the app's content under the chosen method, such as the apps to pay
/// from or a card's security code. The logo grows with the text, up to twice its size, and at the accessibility text
/// sizes the badge and the fee go under the name.
///
/// ```swift
/// ChoiceGroup("Pay with", options: methods, selection: $methodID) { method in
///     PaymentMethodRow(
///         Text(method.name),
///         logo: Image(method.logoName),
///         detail: method.detail.map(Text.init),
///         fee: method.fee,
///         badge: method.isPopular ? Text("Popular") : nil
///     )
/// }
/// ```
///
/// - States: with or without a logo, a detail, a fee and a badge.
///
/// VoiceOver reads it as one element: the name, the detail, the badge, then the fee in words, "40 Indian rupees fee";
/// the logo is skipped, since the name says what it shows. In a ``ChoiceGroup`` it's the content of the row's one
/// button, "Bank app, Selected", then "Expanded" while the group shows content under it. Its logo's side and its
/// badge's tone come from ``PaymentMethodRowTokens``.
///
/// It writes nothing to the log: the ``ChoiceGroup`` around it writes the choice, the rows shown disabled, and the
/// content it opens under the chosen method.
///
/// Don't use it to take a payment or a card's number: that's the app's payment provider's own screen.
///
/// - Made of: a ``ListRow`` with the app's logo at its leading edge, and a ``Badge`` and the fee in a text role at its
///   trailing edge.
/// - Used by: an app's checkout, inside a ``ChoiceGroup``.
public struct PaymentMethodRow: View {
    private let title: Text
    private let logo: Image?
    private let detail: Text?
    private let fee: Price?
    private let badge: Text?

    /// Creates a payment method's row named by a localized string from the app's main bundle.
    ///
    /// - Parameters:
    ///   - titleKey: The method's name, such as "Bank app".
    ///   - logo: Its logo, from the app; none by default.
    ///   - detail: A line about it, such as "Pay from any bank app"; none by default.
    ///   - fee: What choosing it adds to the price; none by default. A fee of zero shows as none.
    ///   - badge: A word set apart beside it, such as "Popular"; none by default.
    public init(
        _ titleKey: LocalizedStringKey,
        logo: Image? = nil,
        detail: Text? = nil,
        fee: Price? = nil,
        badge: Text? = nil
    ) {
        self.init(Text(titleKey), logo: logo, detail: detail, fee: fee, badge: badge)
    }

    /// Creates a payment method's row named by a localized string resource.
    @_disfavoredOverload
    public init(
        _ titleResource: LocalizedStringResource,
        logo: Image? = nil,
        detail: Text? = nil,
        fee: Price? = nil,
        badge: Text? = nil
    ) {
        self.init(Text(titleResource), logo: logo, detail: detail, fee: fee, badge: badge)
    }

    /// Creates a payment method's row named by a string shown as it is.
    @_disfavoredOverload
    public init<Title: StringProtocol>(
        _ title: Title,
        logo: Image? = nil,
        detail: Text? = nil,
        fee: Price? = nil,
        badge: Text? = nil
    ) {
        self.init(Text(title), logo: logo, detail: detail, fee: fee, badge: badge)
    }

    /// Creates a payment method's row named by a `Text` you have formatted or styled.
    ///
    /// - Parameters:
    ///   - title: The method's name.
    ///   - logo: Its logo, from the app; none by default.
    ///   - detail: A line about it; none by default.
    ///   - fee: What choosing it adds to the price; none by default. A fee of zero shows as none.
    ///   - badge: A word set apart beside it; none by default.
    public init(_ title: Text, logo: Image? = nil, detail: Text? = nil, fee: Price? = nil, badge: Text? = nil) {
        self.title = title
        self.logo = logo
        self.detail = detail
        self.fee = PaymentMethodRowLook.shownFee(fee)
        self.badge = badge
    }

    @Environment(\.resolvedTheme) private var theme
    @TextScale(relativeTo: .body) private var textScale

    /// The row.
    public var body: some View {
        let tokens = theme.components.paymentMethodRow
        let side = DynamicTypeGrowth.twice.scaled(tokens.logoSide(in: theme), textScale: textScale)
        ListRow(title, subtitle: detail) {
            if let logo {
                logo
                    .resizable()
                    .scaledToFit()
                    .frame(width: side, height: side)
                    .viewAccessibility(.hidden)
            }
        } trailing: {
            if badge != nil || fee != nil {
                VStack(alignment: .trailing, spacing: theme.spacing.xxSmall) {
                    if let badge {
                        Badge(badge, tone: tokens.resolvedBadgeTone)
                    }
                    if let fee {
                        Text(PaymentMethodRowLook.feeWords(fee, style: PriceFormat.shownStyle(for: fee)))
                            .monospacedDigit()
                            .textRole(.secondary)
                            .viewAccessibility(PaymentMethodRowLook.feeAccessibility(fee))
                    }
                }
            }
        }
    }
}

/// What a payment method's row says of its fee.
enum PaymentMethodRowLook {
    /// The fee a row shows: `fee`, or none where it's zero, since a method that adds nothing has no cost to see before
    /// it's chosen, and "₹0 fee" would read as one.
    static func shownFee(_ fee: Price?) -> Price? {
        guard let fee, fee.amount != 0 else { return nil }
        return fee
    }

    /// "₹40 fee": what choosing a method adds, its amount written in `style`.
    static func feeWords(_ fee: Price, style: Decimal.FormatStyle.Currency) -> LocalizedStringResource {
        LocalizedStringResource(
            "\(PriceFormat.shownAmount(of: fee), format: style) fee",
            bundle: #bundle,
            comment: "Beside a way to pay, what choosing it adds to the price: ₹40 fee."
        )
    }

    /// What VoiceOver hears of the fee: "40 Indian rupees fee", the amount in words.
    static func feeAccessibility(_ fee: Price) -> ViewAccessibility {
        ViewAccessibility(label: .words(.kit(feeWords(fee, style: PriceFormat.spokenStyle(for: fee)))))
    }
}

#Preview("Payment method row") {
    @Previewable @State var method: String? = "bankApp"
    struct Method: Identifiable {
        let id: String
    }
    return ThemesPreview {
        let methods = [Method(id: "bankApp"), Method(id: "cash")]
        ChoiceGroup(String("Pay with"), options: methods, selection: $method) { method in
            if method.id == "bankApp" {
                PaymentMethodRow(
                    String("Bank app"), detail: Text(verbatim: "Any bank app"), badge: Text(verbatim: "Popular")
                )
            } else {
                PaymentMethodRow(String("Cash"), fee: Price(amount: 40, currencyCode: "INR"))
            }
        } disabledReason: { method in
            method.id == "cash" ? Text(verbatim: "Not for this order") : nil
        }
        .frame(width: 300)
    }
}
