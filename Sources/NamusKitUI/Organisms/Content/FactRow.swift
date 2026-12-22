import SwiftUI

/// A label and its value on one line, such as "Height  5′ 8″" on a profile or "Delivery  Free" in a price
/// breakdown, with the value hidden until the person may see it, or emphasised as a total.
///
/// ```swift
/// FactRow(Fact(id: "height", label: Text("Height"), value: .shown(Text(height, format: .measurement(width: .wide)))))
/// FactRow(Fact(id: "income", label: Text("Income"), value: .concealed))
/// FactRow(Fact(id: "total", label: Text("Total"), value: .shown(Text(total, format: .currency(code: "INR")))),
///         isEmphasized: true)
/// ```
///
/// The label is at the leading edge in the secondary role and the value at the trailing edge in the body role, or both
/// in the emphasis role for a total, unless the ``FactRowTokens`` say otherwise. A concealed value shows only a lock
/// over a blurred stand-in: the fact carries no value, so nothing hidden reaches the screen (``Fact``). At
/// accessibility text sizes the value goes under the label, so neither is squeezed, and both wrap rather than being
/// cut short. It's laid out by the theme, as the kit's other rows are, rather than by `LabeledContent`, whose styles
/// don't stack at those sizes: in a `Form` that should look like the system's, use `LabeledContent` itself.
///
/// It keeps room at its edges, the theme's smallest spacing grown with the text, so the marks Devanagari, Tamil and
/// Telugu draw above and below the line, and an emphasized row's side bearings, stay inside it. So its label and
/// value start that far in from its frame, ``Spacing/xxSmall`` (2 points at the regular density and text size, more
/// at larger sizes): to line it up with content beside it, give the row that much less inset.
///
/// VoiceOver reads the row as one element, the label then the value, or the label then "Hidden" while it's concealed,
/// never the stand-in. A row of an amount the kit works out the words of, such as a breakdown's total, reads the amount
/// as ``PriceText`` does, "Total, 1,240 Indian rupees", never as the symbol drawn. The row only draws; the concealment
/// it draws writes to the log under "ui.concealed", at debug, as the value is hidden or shown again, never the label
/// or the value.
///
/// Don't put a control in the value: a row people act on is a ``ListRow``. Don't conceal a value by giving the fact a
/// placeholder of your own: conceal it, so the kit says it's hidden.
///
/// - Made of: the label and value in text roles, in the theme's side-by-side layout inside room for script marks, and
///   `concealed(_:label:)` over a stand-in while the value is hidden.
/// - Used by: ``DeliveryCheck``, ``FactList``, ``InstallmentPlanPicker``, ``PriceBreakdown``, ``ProfileCard``, and an
///   app's profiles, product details and order summaries,
///   and ``ProviderCard``.
public struct FactRow: View {
    private let fact: Fact
    private let isEmphasized: Bool
    /// The amount of money the value shows, which VoiceOver reads in words; nil for a value read as it's drawn.
    private let amount: Price?

    /// Creates a row for a fact.
    ///
    /// - Parameters:
    ///   - fact: The label and its value, shown or concealed.
    ///   - isEmphasized: Whether the row stands out, as a total does; `false` by default.
    public init(_ fact: Fact, isEmphasized: Bool = false) {
        self.fact = fact
        self.isEmphasized = isEmphasized
        amount = nil
    }

    /// Creates a row of an amount of money the kit shows: labelled `label`, its value `price` as ``PriceFormat`` shows
    /// one, "₹1,240", or "Free" where `zero` says so, and read by VoiceOver in words, "1,240 Indian rupees".
    init(id: String, label: Text, price: Price, zero: PriceText.Zero, isEmphasized: Bool = false) {
        fact = Fact(id: id, label: label, value: .shown(PriceFormat.shownValue(price, zero: zero)))
        self.isEmphasized = isEmphasized
        amount = PriceFormat.showsFree(price, zero: zero) ? nil : price
    }

    @Environment(\.resolvedTheme) private var theme

    /// The row.
    public var body: some View {
        let tokens = theme.components.factRow
        let roles = tokens.roles(isEmphasized: isEmphasized)
        let layout = theme.sideBySideLayout(
            alignment: .firstTextBaseline,
            spacing: tokens.spacing(in: theme),
            stackedSpacing: theme.spacing.xxSmall
        )
        layout {
            fact.label
                .textRole(roles.label)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: theme.stacksContent ? nil : .infinity, alignment: .leading)
            FactValue(value: fact.value, amount: amount)
                .textRole(roles.value)
                .multilineTextAlignment(theme.stacksContent ? .leading : .trailing)
                .fixedSize(horizontal: false, vertical: true)
        }
        .textMarkRoom()
        .viewAccessibility(FactRowLook.accessibility)
    }
}

/// A fact's value as it's shown, or a stand-in concealed behind a lock: the same view either way, so the change between
/// them is written as content hidden or shown. An amount of money shown reads in words, by ``PriceFormat``'s rule.
private struct FactValue: View {
    let value: Fact.Value
    /// The amount the value shows, read in words; nil for a value read as it's drawn.
    let amount: Price?

    var body: some View {
        Group {
            switch value {
            case .shown(let text):
                if let amount {
                    text
                        .viewAccessibility(PriceFormat.amountAccessibility(amount))
                } else {
                    text
                }
            case .concealed:
                Text(verbatim: FactRowLook.standIn)
            }
        }
        .concealed(value == .concealed, label: Text(ConcealedLook.hidden))
    }
}

/// What a fact row draws in place of a hidden value, and what VoiceOver hears of it: pure value code, which writes
/// nothing to the log. The lock's "Hidden" is the concealed content's own (``ConcealedLook/hidden``).
enum FactRowLook {
    /// What a concealed value's lock covers: a few dots, never the value, which the fact doesn't carry.
    static let standIn = "••••••"

    /// What VoiceOver hears of the row: one element, the label then the value, or then "Hidden".
    static let accessibility = ViewAccessibility(element: .combined)
}

#Preview("Fact row") {
    ThemesPreview {
        VStack {
            FactRow(Fact(id: "height", label: Text(verbatim: "Height"), value: .shown(Text(verbatim: "5′ 8″"))))
            FactRow(Fact(id: "income", label: Text(verbatim: "Income"), value: .concealed))
            FactRow(Fact(id: "total", label: Text(verbatim: "Total"), value: .shown(Text(verbatim: "₹1,499"))),
                    isEmphasized: true)
        }
        .frame(width: 280)
    }
}
