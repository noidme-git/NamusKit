import SwiftUI

/// The symbol a cart row's offers note draws.
extension CartRowLook {
    /// The symbol before a line's offers note: an offer's, the one the offers list draws before each offer.
    static let offersSymbol = PromotionListLook.symbol
}

/// A cart row's words: everything its line says, from the leading edge, as one element that VoiceOver reads in the
/// order drawn, before the row's controls.
///
/// The name; the line's highlights, in the app's order, wrapping as they need; the options, unless their chip shows
/// them; who provides it; when and for how much it can be delivered, in the compact style, with no time left to a
/// cut-off, so a cart stays still; in a summary, how many; the price, with the app's words before the original price;
/// what the app says of its offers, after an offer's symbol, in the success tone; the stock where it isn't plainly in
/// stock; how the price changed since the line was added; the extras attached to it, indented, where the row doesn't
/// draw them with their own "Remove"; what stops the line being ordered, after a warning's symbol, in the warning tone;
/// and, among an order's lines, why the line can't be chosen. Each shows only where the app gives it.
/// Among an order's lines, which say nothing about buying, the delivery, the offers, the stock, the price's change and
/// what stops the line being ordered stay out.
///
/// Where their chip shows the options, they aren't among the words: the chip is a control, drawn after all of them, so
/// the options come after everything else the line says, who provides it, its delivery and its price among them. So do
/// extras the row draws with their own "Remove": what stops the line being ordered, the last of the words, shows over
/// them, as it shows under extras drawn among the words.
///
/// It makes itself one element, so every form that draws it reads it as one: none of its parts is an element or an
/// action of its own. The delivery writes what it shows to the log; the rest only draw.
struct CartRowWords: View {
    /// What the row shows.
    let line: CartLine
    /// The space between its lines.
    let spacing: CGFloat
    /// Whether the options show among the words: they do unless their chip shows them.
    let showsDetails: Bool
    /// Whether the words say what buying the line needs: its delivery, its offers, its stock, its price's change and
    /// what stops it being ordered. Among an order's lines, they don't.
    let showsBuying: Bool
    /// How many of the line a summary's order holds, said before the price; nil outside a summary, where the stepper
    /// says it.
    let quantity: Int?
    /// The extras attached to the line that show among the words, before what stops it being ordered: none where the
    /// row draws them with their own "Remove".
    let addOns: [CartLine.AddOn]
    /// Why the line can't be chosen among an order's lines, shown last; nil where it can be, or the row isn't choosing.
    let reason: Text?

    @Environment(\.resolvedTheme) private var theme

    var body: some View {
        VStack(alignment: .leading, spacing: spacing) {
            line.title
                .textRole(.body)
                .lineLimit(theme.stacksContent ? nil : 2)
                .fixedSize(horizontal: false, vertical: true)
            if !line.highlights.isEmpty {
                FlowStack(lineSpacing: \.xSmall) {
                    // Placed by their order: a line's highlights are drawn as one list, never moved, added to or
                    // animated one by one, and a highlight has no key of its own.
                    ForEach(line.highlights.enumerated(), id: \.offset) { _, highlight in
                        HighlightLabel(highlight: highlight)
                    }
                }
            }
            if showsDetails, let details = line.details {
                details
                    .textRole(.secondary)
                    .lineLimit(theme.labelLineLimit)
            }
            if let provider = line.provider {
                provider
                    .textRole(.caption)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if showsBuying, let delivery = line.delivery {
                DeliveryPromiseLine(delivery, style: .compact)
            }
            if let quantity {
                CartRowQuantityLine(quantity: quantity)
            }
            if let price = line.price {
                PriceLabel(price, original: line.originalPrice, originalCaption: line.originalCaption)
            }
            if showsBuying, let offersNote = line.offersNote {
                Label {
                    offersNote
                } icon: {
                    Icon(systemImage: CartRowLook.offersSymbol, coloring: .inherited)
                }
                .labelStyle(CaptionLabelStyle(tone: .success))
            }
            if showsBuying, line.stock.resolved != .inStock {
                StockStatusText(line.stock)
            }
            if showsBuying, let change = CartRowLook.priceChange(of: line) {
                Label {
                    Text(CartRowLook.priceChangeWords(change, style: PriceFormat.shownStyle(for: change.previous)))
                } icon: {
                    Icon(systemImage: change.systemImage, coloring: .inherited)
                }
                .labelStyle(CaptionLabelStyle(tone: change.tone))
                .viewAccessibility(CartRowLook.priceChangeAccessibility(change))
            }
            if !addOns.isEmpty {
                CartRowAddOnLines(addOns: addOns)
            }
            if showsBuying, let issue = line.issue {
                Label {
                    issue
                } icon: {
                    Icon(systemImage: CartRowLook.issueSymbol, coloring: .inherited)
                }
                .labelStyle(CaptionLabelStyle(tone: .warning))
            }
            if let reason {
                reason
                    .textRole(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .viewAccessibility(CartRowLook.wordsAccessibility)
    }
}
