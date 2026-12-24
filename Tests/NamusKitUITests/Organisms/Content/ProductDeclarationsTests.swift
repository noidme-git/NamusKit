import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI

/// A listing's declarations: the four it shows, each asked for by the initialiser, in the app's words, drawn as a list
/// of facts that never folds them away.
@MainActor
struct ProductDeclarationsTests {
    static func declaration(_ label: String, _ value: String) -> ProductDeclarations.Declaration {
        ProductDeclarations.Declaration(Text(verbatim: label), value: Text(verbatim: value))
    }

    static let returns = Fact(id: "returns", label: Text(verbatim: "Returns"), value: .shown(Text(verbatim: "7 days")))
    static let bestBefore = Fact(
        id: "best-before",
        label: Text(verbatim: "Best before"),
        value: .shown(Text(verbatim: "9 months"))
    )

    static func declarations(more: [Fact] = [], collapsedCount: Int? = nil) -> ProductDeclarations {
        ProductDeclarations(
            Text(verbatim: "Product details"),
            netQuantity: declaration("Net quantity", "500 g"),
            origin: declaration("Country of origin", "India"),
            maker: declaration("Packed by", "A packer, Pune"),
            customerCare: declaration("Customer care", "care@example.com"),
            more: more,
            collapsedCount: collapsedCount
        )
    }

    @Test("The four declarations come first, in the app's words, then the app's other facts in its order")
    func order() {
        let facts = ProductDeclarationsLook.facts(
            netQuantity: Self.declaration("Net quantity", "500 g"),
            origin: Self.declaration("Country of origin", "India"),
            maker: Self.declaration("Packed by", "A packer, Pune"),
            customerCare: Self.declaration("Customer care", "care@example.com"),
            more: [Self.returns, Self.bestBefore]
        )
        #expect(facts.map(\.label) == [
            Text(verbatim: "Net quantity"), Text(verbatim: "Country of origin"), Text(verbatim: "Packed by"),
            Text(verbatim: "Customer care"), Text(verbatim: "Returns"), Text(verbatim: "Best before")
        ])
        #expect(facts.map(\.value) == [
            .shown(Text(verbatim: "500 g")), .shown(Text(verbatim: "India")), .shown(Text(verbatim: "A packer, Pune")),
            .shown(Text(verbatim: "care@example.com")), .shown(Text(verbatim: "7 days")),
            .shown(Text(verbatim: "9 months"))
        ])
        #expect(Set(facts.map(\.id)).count == 6, "each fact keeps an identity of its own")
        #expect(facts.suffix(2).map(\.id) == ["returns", "best-before"], "the app's facts keep theirs")
    }

    @Test("A declaration is never concealed: each of the four shows its value")
    func neverConcealed() {
        let facts = ProductDeclarationsLook.facts(
            netQuantity: Self.declaration("Net quantity", "1 L"),
            origin: Self.declaration("Origin", "Kenya"),
            maker: Self.declaration("Imported by", "An importer"),
            customerCare: Self.declaration("Care", SamplePhoneNumber.full),
            more: []
        )
        #expect(facts.allSatisfy { $0.value != .concealed })
    }

    @Test("Folded, it still shows all four declarations; only the app's other facts wait for Show All")
    func foldingKeepsTheDeclarations() {
        #expect(ProductDeclarationsLook.collapsedCount(nil) == nil)
        #expect(ProductDeclarationsLook.collapsedCount(0) == 4)
        #expect(ProductDeclarationsLook.collapsedCount(2) == 4)
        #expect(ProductDeclarationsLook.collapsedCount(-1) == 4)
        #expect(ProductDeclarationsLook.collapsedCount(5) == 5)
    }

    @Test("Drawn folded, it reads four facts and offers Show All; drawn whole, every fact and no button")
    func drawn() {
        let folded = AppliedAccessibilityReading.values(
            in: Self.declarations(more: [Self.returns, Self.bestBefore], collapsedCount: 1).frame(width: 340)
        )
        #expect(folded.filter { $0 == FactRowLook.accessibility }.count == 4)
        #expect(folded.contains(ButtonChromeLook.labelAccessibility), "Show All, for the app's two")
        let whole = AppliedAccessibilityReading.values(
            in: Self.declarations(more: [Self.returns]).frame(width: 340)
        )
        #expect(whole.filter { $0 == FactRowLook.accessibility }.count == 5)
        #expect(!whole.contains(ButtonChromeLook.labelAccessibility))
    }

    @Test("Drawn, it writes nothing of its own, and never the app's words: its list writes Show All")
    func writesNothingItself() {
        let log = ComponentLog()
        _ = Stage(Self.declarations(more: [Self.returns], collapsedCount: 4).frame(width: 340).log(log.log))
        #expect(log.sink.entries.isEmpty)
    }

    @Test(
        "Its title and each declaration's label start at the leading edge, in every theme and direction",
        arguments: Theme.Family.allCases, ComponentDirection.directions
    )
    func rightToLeft(family: Theme.Family, direction: LayoutDirection) throws {
        let titled = ProductDeclarations(
            ComponentDirection.probe(ComponentDirection.red),
            netQuantity: Self.declaration("Net", "1"),
            origin: Self.declaration("Origin", "2"),
            maker: Self.declaration("Maker", "3"),
            customerCare: Self.declaration("Care", "4")
        )
        .frame(width: 280)
        try ComponentDirection.expect(
            ComponentDirection.red,
            isLeading: true,
            in: titled,
            family: family,
            direction: direction
        )
        let labelled = ProductDeclarations(
            Text(verbatim: "Details"),
            netQuantity: ProductDeclarations.Declaration(
                ComponentDirection.probe(ComponentDirection.blue),
                value: Text(verbatim: "1")
            ),
            origin: Self.declaration("Origin", "2"),
            maker: Self.declaration("Maker", "3"),
            customerCare: Self.declaration("Care", "4")
        )
        .frame(width: 280)
        try ComponentDirection.expect(
            ComponentDirection.blue,
            isLeading: true,
            in: labelled,
            family: family,
            direction: direction
        )
    }

    @Test(
        "A title and a declaration in each script show whole, wrapping at the largest sizes, inside the list",
        arguments: ScriptSample.all, ScriptRenderingTests.textSizes
    )
    func scripts(sample: ScriptSample, textSize: DynamicTypeSize) throws {
        try ComponentScripts.checkNarrowTitle(sample.title, textSize: textSize) { title in
            ProductDeclarations(
                title,
                netQuantity: Self.declaration("Net", "1"),
                origin: Self.declaration("Origin", "2"),
                maker: Self.declaration("Maker", "3"),
                customerCare: Self.declaration("Care", "4")
            )
        }
        try ComponentScripts.checkNarrowTitle(sample.title, textSize: textSize) { label in
            ProductDeclarations(
                Text(verbatim: "Details"),
                netQuantity: ProductDeclarations.Declaration(label, value: Text(verbatim: sample.label)),
                origin: Self.declaration("Origin", "2"),
                maker: Self.declaration("Maker", "3"),
                customerCare: Self.declaration("Care", "4")
            )
        }
    }

    @Test("Its title takes the kit's four forms: a key, a resource, a string and a text")
    func titles() {
        let key = ProductDeclarations(
            LocalizedStringKey("Product details"),
            netQuantity: Self.declaration("Net", "1"),
            origin: Self.declaration("Origin", "2"),
            maker: Self.declaration("Maker", "3"),
            customerCare: Self.declaration("Care", "4")
        )
        let resource = ProductDeclarations(
            LocalizedStringResource("Product details"),
            netQuantity: Self.declaration("Net", "1"),
            origin: Self.declaration("Origin", "2"),
            maker: Self.declaration("Maker", "3"),
            customerCare: Self.declaration("Care", "4")
        )
        let string = ProductDeclarations(
            String("Product details"),
            netQuantity: Self.declaration("Net", "1"),
            origin: Self.declaration("Origin", "2"),
            maker: Self.declaration("Maker", "3"),
            customerCare: Self.declaration("Care", "4")
        )
        let text = ProductDeclarations(
            Text(verbatim: "Product details"),
            netQuantity: Self.declaration("Net", "1"),
            origin: Self.declaration("Origin", "2"),
            maker: Self.declaration("Maker", "3"),
            customerCare: Self.declaration("Care", "4")
        )
        let applied = AppliedAccessibilityReading.values(
            in: VStack { key; resource; string; text }.frame(width: 340)
        )
        #expect(applied.filter { $0 == FactRowLook.accessibility }.count == 16, "four declarations in each of four")
    }
}
