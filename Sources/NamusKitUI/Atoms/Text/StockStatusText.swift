import SwiftUI

/// Whether something can be bought, in words: "In stock", "Only 3 left", "Out of stock", "Not available here".
///
/// The words carry the status, so it never shows by colour alone; each status also takes its tone's text colour:
/// success in stock, a warning for a few left, danger when it's out, and the quieter text colour where it isn't sold.
/// The view shows only the status the app gives: it never makes up a count to hurry anyone, and a count of none or
/// less reads "Out of stock". It only draws, and writes nothing to the log.
///
/// ```swift
/// StockStatusText(product.stock)
/// ```
///
/// VoiceOver reads its words, which say the status, so its colour adds to them and never stands alone. Don't use it for
/// where an order is: that's the app's step bar or its own words.
///
/// - Made of: the status's words in a text role and its tone's colour.
/// - Used by: ``CartRow``, ``DeliveryCheck``, ``ProductCard``, ``VariantPicker``,
///   ``BundlePicker``'s rows, and an app's products.
public struct StockStatusText: View {
    private let status: StockStatus

    /// Creates the text of a stock status.
    ///
    /// - Parameter status: Whether it can be bought now, as the app knows it.
    public init(_ status: StockStatus) {
        self.status = status
    }

    @Environment(\.resolvedTheme) private var theme

    /// The status.
    public var body: some View {
        let phrase = StockPhrase(status)
        phrase.text
            .foregroundStyle(phrase.color(in: theme.palette))
            .textRole(.secondary)
    }
}

/// What a stock status says.
enum StockPhrase: Hashable {
    /// "In stock".
    case inStock
    /// "Only 3 left".
    case onlyLeft(Int)
    /// "Out of stock".
    case outOfStock
    /// "Not available here".
    case unavailableHere

    /// What `status` says, once a limited stock with none left counts as out of stock.
    init(_ status: StockStatus) {
        switch status.resolved {
        case .inStock: self = .inStock
        case .limited(let remaining): self = .onlyLeft(remaining)
        case .outOfStock: self = .outOfStock
        case .unavailableHere: self = .unavailableHere
        }
    }

    /// The phrase's colour in `palette`: a text colour, so it reads on every surface.
    func color<Value>(in palette: Palette<Value>) -> Value {
        switch self {
        case .inStock: palette.success.text
        case .onlyLeft: palette.warning.text
        case .outOfStock: palette.danger.text
        case .unavailableHere: palette.secondaryText
        }
    }

    /// The phrase's words.
    var text: Text {
        Text(words)
    }

    /// The phrase's words in the kit's String Catalog, where a count takes the form its language gives that number.
    var words: LocalizedStringResource {
        switch self {
        case .inStock:
            LocalizedStringResource("In stock", bundle: #bundle, comment: "A product's stock: it can be bought now.")
        case .onlyLeft(let remaining):
            LocalizedStringResource(
                "Only \(remaining) left",
                bundle: #bundle,
                comment: """
                    A product's stock when the shop has only a few left, such as Only 3 left. The one form is for a \
                    single item.
                    """
            )
        case .outOfStock:
            LocalizedStringResource(
                "Out of stock",
                bundle: #bundle,
                comment: "A product's stock: sold out, so it can't be bought now."
            )
        case .unavailableHere:
            LocalizedStringResource(
                "Not available here",
                bundle: #bundle,
                comment: "A product's stock: it's sold, but not where the person is, such as outside the delivery area."
            )
        }
    }
}

#Preview {
    ThemesPreview {
        VStack(alignment: .leading) {
            StockStatusText(.inStock)
            StockStatusText(.limited(remaining: 3))
            StockStatusText(.outOfStock)
            StockStatusText(.unavailableHere)
        }
    }
}
