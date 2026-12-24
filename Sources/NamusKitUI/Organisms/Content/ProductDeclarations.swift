import SwiftUI

/// The four declarations a listing of packaged goods shows, which some markets' rules require, as a titled card of
/// facts: how much the pack holds, where it comes from, who made, packed or imported it, and how to reach their
/// customer care, then any other details the app adds, such as how returns work or when it's best before.
///
/// Its initialiser asks for each of the four, so none is forgotten, and each is shown, never concealed: a declaration
/// is for everyone who looks. The words are all the app's: what it calls each declaration, in its own
/// language and its market's terms, and each value, formatted. The price, its tax-inclusive caption and the price per
/// unit belong to the price itself: give them to the ``PriceLabel``.
///
/// ```swift
/// ProductDeclarations(
///     "Product details",
///     netQuantity: .init(Text("Net quantity"), value: Text(netWeight, format: .measurement(width: .abbreviated))),
///     origin: .init(Text("Country of origin"), value: Text(origin)),
///     maker: .init(Text("Packed by"), value: Text(packer)),
///     customerCare: .init(Text("Customer care"), value: Text(careContact)),
///     more: [returnsFact],
///     collapsedCount: 4
/// )
/// ```
///
/// - States: every fact shown; folded, with Show All, after the four declarations.
/// - Interactions: Show All, the list's, reveals the app's other facts.
///
/// The four come first, in that order, then the app's other facts, in its order. Folded with a `collapsedCount`, it
/// still shows all four: only the app's other facts wait for Show All. VoiceOver reads the title as a heading, then
/// each declaration as one element, its label then its value, as any fact list's facts read. It writes nothing of its
/// own: its fact list writes Show All, under "ui.fact-list".
///
/// Don't use it for a product's specifications, which are a ``FactList`` of their own, or for the price.
///
/// - Made of: a ``FactList`` of the declarations, then the app's facts.
/// - Used by: an app's product pages and listings of packaged goods.
public struct ProductDeclarations: View {
    /// One declaration: what the app calls it and its value, both in the app's words, as a listing shows them.
    public struct Declaration: Sendable, Equatable {
        /// What the declaration is, such as "Net quantity".
        public var label: Text
        /// Its value, formatted by the app, such as "500 g".
        public var value: Text

        /// Creates a declaration.
        ///
        /// - Parameters:
        ///   - label: What the declaration is, in the app's words.
        ///   - value: Its value, formatted by the app.
        public init(_ label: Text, value: Text) {
            self.label = label
            self.value = value
        }
    }

    private let title: Text
    private let facts: [Fact]
    private let collapsedCount: Int?

    /// Creates a listing's declarations titled by a localized string from the app's main bundle.
    public init(
        _ titleKey: LocalizedStringKey,
        netQuantity: Declaration,
        origin: Declaration,
        maker: Declaration,
        customerCare: Declaration,
        more: [Fact] = [],
        collapsedCount: Int? = nil
    ) {
        self.init(
            Text(titleKey),
            netQuantity: netQuantity,
            origin: origin,
            maker: maker,
            customerCare: customerCare,
            more: more,
            collapsedCount: collapsedCount
        )
    }

    /// Creates a listing's declarations titled by a localized string resource.
    @_disfavoredOverload
    public init(
        _ titleResource: LocalizedStringResource,
        netQuantity: Declaration,
        origin: Declaration,
        maker: Declaration,
        customerCare: Declaration,
        more: [Fact] = [],
        collapsedCount: Int? = nil
    ) {
        self.init(
            Text(titleResource),
            netQuantity: netQuantity,
            origin: origin,
            maker: maker,
            customerCare: customerCare,
            more: more,
            collapsedCount: collapsedCount
        )
    }

    /// Creates a listing's declarations titled by a string shown as it is.
    @_disfavoredOverload
    public init<Title: StringProtocol>(
        _ title: Title,
        netQuantity: Declaration,
        origin: Declaration,
        maker: Declaration,
        customerCare: Declaration,
        more: [Fact] = [],
        collapsedCount: Int? = nil
    ) {
        self.init(
            Text(title),
            netQuantity: netQuantity,
            origin: origin,
            maker: maker,
            customerCare: customerCare,
            more: more,
            collapsedCount: collapsedCount
        )
    }

    /// Creates a listing's declarations titled by a `Text` you have formatted or styled.
    ///
    /// - Parameters:
    ///   - title: What the details are, such as "Product details".
    ///   - netQuantity: How much the pack holds, by weight, volume or count.
    ///   - origin: The country the goods come from.
    ///   - maker: Who made, packed or imported the goods, with their address, as the label says.
    ///   - customerCare: How to reach the customer care of whoever answers for the goods.
    ///   - more: Other details, after the four, in order, such as returns or a best-before date; none by default.
    ///     Their identifiers are the app's, unique among them.
    ///   - collapsedCount: How many show until a person asks for all, never fewer than the four declarations; nil,
    ///     the default, for all of them.
    public init(
        _ title: Text,
        netQuantity: Declaration,
        origin: Declaration,
        maker: Declaration,
        customerCare: Declaration,
        more: [Fact] = [],
        collapsedCount: Int? = nil
    ) {
        self.title = title
        self.facts = ProductDeclarationsLook.facts(
            netQuantity: netQuantity,
            origin: origin,
            maker: maker,
            customerCare: customerCare,
            more: more
        )
        self.collapsedCount = ProductDeclarationsLook.collapsedCount(collapsedCount)
    }

    /// The declarations, as a list of facts.
    public var body: some View {
        FactList(title, facts: facts, collapsedCount: collapsedCount)
    }
}

/// How a listing's declarations become a list of facts, and how far it folds: pure value code.
enum ProductDeclarationsLook {
    /// How many declarations every listing shows, so a folded list never hides one.
    static let declarationCount = 4

    /// The facts a list of declarations shows: the four, each shown, under identifiers of the kit's own, then the app's
    /// other facts, as given.
    static func facts(
        netQuantity: ProductDeclarations.Declaration,
        origin: ProductDeclarations.Declaration,
        maker: ProductDeclarations.Declaration,
        customerCare: ProductDeclarations.Declaration,
        more: [Fact]
    ) -> [Fact] {
        let declarations = [
            ("product-declarations.net-quantity", netQuantity),
            ("product-declarations.origin", origin),
            ("product-declarations.maker", maker),
            ("product-declarations.customer-care", customerCare)
        ]
        return declarations.map { id, declaration in
            Fact(id: id, label: declaration.label, value: .shown(declaration.value))
        } + more
    }

    /// How many facts show folded, from the app's `collapsedCount`: never fewer than the declarations; nil for all.
    static func collapsedCount(_ collapsedCount: Int?) -> Int? {
        collapsedCount.map { max($0, declarationCount) }
    }
}

#Preview("Product declarations") {
    ThemesPreview {
        ProductDeclarations(
            String("Product details"),
            netQuantity: .init(Text(verbatim: "Net quantity"), value: Text(verbatim: "500 g")),
            origin: .init(Text(verbatim: "Country of origin"), value: Text(verbatim: "India")),
            maker: .init(Text(verbatim: "Packed by"), value: Text(verbatim: "A packer, Pune")),
            customerCare: .init(Text(verbatim: "Customer care"), value: Text(verbatim: "care@example.com")),
            more: [Fact(id: "returns", label: Text(verbatim: "Returns"), value: .shown(Text(verbatim: "7 days")))],
            collapsedCount: 4
        )
        .frame(width: 340)
    }
}
