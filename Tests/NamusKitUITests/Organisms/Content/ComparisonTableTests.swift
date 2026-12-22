import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

/// A comparison of a few things side by side: a column for each, a row for each attribute the app compares, drawn by a
/// data table, with the things kept and removed by their identities.
@MainActor
struct ComparisonTableTests {
    static let items = [
        ComparisonTable.Item(id: "basic", title: Text(verbatim: "Basic"), image: ImageReference(id: "b")),
        ComparisonTable.Item(id: "plus", title: Text(verbatim: "Plus"), image: ImageReference(id: "p")),
        ComparisonTable.Item(id: "pro", title: Text(verbatim: "Pro"))
    ]
    static let attributes = [
        ComparisonTable.Attribute(id: "battery", title: Text(verbatim: "Battery"), values: [
            "basic": 4000, "plus": 5000, "pro": 5000
        ]) { Text(verbatim: "\($0) mAh") },
        ComparisonTable.Attribute(id: "storage", title: Text(verbatim: "Storage"), values: ["pro": 256, "basic": 64]) {
            Text(verbatim: "\($0) GB")
        }
    ]
    static let attributesTitle = Text(verbatim: "Features")
    /// An attribute every thing has the same value for.
    static let sameEverywhere = ComparisonTable.Attribute(id: "warranty", title: Text(verbatim: "Warranty"), values: [
        "basic": "1 year", "plus": "1 year", "pro": "1 year"
    ]) { Text(verbatim: $0) }

    @Test("The attributes' column comes first, in the app's words, then a column for each thing, in the app's order")
    func columns() {
        let columns = ComparisonTableLook.columns(Self.items, attributesTitle: Self.attributesTitle)
        #expect(columns.map(\.title) == [
            Text(verbatim: "Features"), Text(verbatim: "Basic"), Text(verbatim: "Plus"), Text(verbatim: "Pro")
        ])
        #expect(columns.map(\.image) == [nil, ImageReference(id: "b"), ImageReference(id: "p"), nil])
        #expect(Set(columns.map(\.id)).count == 4)
    }

    @Test("A thing whose identity is the attributes' column's own still gets a column of its own")
    func identitiesNeverClash() {
        let items = [
            ComparisonTable.Item(id: "attributes", title: Text(verbatim: "A")),
            ComparisonTable.Item(id: "", title: Text(verbatim: "B"))
        ]
        let ids = ComparisonTableLook.columns(items, attributesTitle: Self.attributesTitle).map(\.id)
        #expect(Set(ids).count == 3, "\(ids)")
    }

    @Test("Each attribute is a row, its values in the things' order, and a thing it has no value for is empty")
    func rows() {
        let rows = ComparisonTableLook.rows(Self.attributes, items: Self.items, highlightsDifferences: false)
        #expect(rows.map(\.id) == ["battery", "storage"])
        #expect(rows.map(\.header) == [Text(verbatim: "Battery"), Text(verbatim: "Storage")])
        #expect(rows[0].cells == [
            Text(verbatim: "4000 mAh"), Text(verbatim: "5000 mAh"), Text(verbatim: "5000 mAh")
        ])
        #expect(rows[1].cells == [Text(verbatim: "64 GB"), nil, Text(verbatim: "256 GB")])
    }

    @Test("An attribute whose values differ is set apart, in the kit's words; one the same for every thing isn't")
    func differences() {
        let rows = ComparisonTableLook.rows(
            Self.attributes + [Self.sameEverywhere],
            items: Self.items,
            highlightsDifferences: true
        )
        #expect(rows.map { $0.emphasis != nil } == [true, true, false], "Battery and Storage differ, Warranty doesn't")
        #expect(rows[0].emphasis?.spokenWords == "Values differ")
        let off = ComparisonTableLook.rows(Self.attributes, items: Self.items, highlightsDifferences: false)
        #expect(off.allSatisfy { $0.emphasis == nil }, "where the app turns it off")
    }

    @Test("Only the things shown count: a missing value differs from a present one; one thing alone differs from none")
    func differencesAmongShown() {
        let plusAndPro = Array(Self.items.dropFirst())
        let rows = ComparisonTableLook.rows(Self.attributes, items: plusAndPro, highlightsDifferences: true)
        #expect(rows[0].emphasis == nil, "Plus and Pro have the same battery once Basic is gone")
        #expect(rows[1].emphasis != nil, "Plus has no storage value and Pro has one")
        let alone = ComparisonTableLook.rows(Self.attributes, items: [Self.items[0]], highlightsDifferences: true)
        #expect(alone.allSatisfy { $0.emphasis == nil })
        #expect(!ComparisonTableLook.differ([nil, nil, nil]), "no thing has a value: nothing to tell apart")
        #expect(!ComparisonTableLook.differ([]))
        #expect(ComparisonTableLook.differ([0, nil]))
        #expect(ComparisonTableLook.differ([nil, 0]))
        #expect(!ComparisonTableLook.differ([0, 0]))
    }

    @Test("A thing the app highlights is its column; one it doesn't show highlights nothing")
    func highlightedColumn() {
        #expect(ComparisonTableLook.highlightedColumn(of: "plus", in: Self.items) == 2)
        #expect(ComparisonTableLook.highlightedColumn(of: "basic", in: Self.items) == 1)
        #expect(ComparisonTableLook.highlightedColumn(of: "gone", in: Self.items) == nil)
        #expect(ComparisonTableLook.highlightedColumn(of: nil, in: Self.items) == nil)
    }

    @Test("A column removed is the thing in it; the attributes' column, or one past the things, is none")
    func itemInColumn() {
        #expect(ComparisonTableLook.item(inColumn: 1, of: Self.items) == "basic")
        #expect(ComparisonTableLook.item(inColumn: 3, of: Self.items) == "pro")
        #expect(ComparisonTableLook.item(inColumn: 0, of: Self.items) == nil)
        #expect(ComparisonTableLook.item(inColumn: 4, of: Self.items) == nil)
    }

    /// The table of ``items`` and `attributes`, with Plus highlighted, whose removals go to `removed`.
    static func table(
        attributes: [ComparisonTable.Attribute] = Self.attributes,
        highlightsDifferences: Bool = true,
        removed: HeldValue<[String]>? = nil
    ) -> ComparisonTable {
        ComparisonTable(
            Self.items,
            attributes: attributes,
            attributesTitle: Self.attributesTitle,
            highlightedItem: "plus",
            highlightsDifferences: highlightsDifferences,
            onRemove: removed.map { removed in { removed.value.append($0) } }
        )
    }

    @Test("VoiceOver reads a table, then each attribute with every thing's value, the highlighted one said so")
    func words() {
        let table = Self.table(attributes: Self.attributes + [Self.sameEverywhere])
        let applied = AppliedAccessibilityReading.values(in: table.frame(width: 360))
        #expect(applied.contains(DataTableLook.accessibility(rows: 3)))
        let rows = applied.filter { $0.element == .ignoringParts }.map(AccessibilityWords.init)
        #expect(rows.compactMap(\.label).sorted() == [
            "Features: Battery, Values differ", "Features: Storage, Values differ", "Features: Warranty"
        ], "an attribute whose values differ says so after its title")
        let battery = rows.first { $0.label?.hasPrefix("Features: Battery") == true }
        #expect(battery?.value == "Basic: 4000 mAh, Plus: 5000 mAh, highlighted, Pro: 5000 mAh")
        let storage = rows.first { $0.label?.hasPrefix("Features: Storage") == true }
        #expect(storage?.value == "Basic: 64 GB, Pro: 256 GB", "a thing with no value isn't read")
    }

    /// An app words a value in its catalogue, a number in a phrase, as `Text("\(battery) mAh")`: two such texts of
    /// one number needn't compare equal, so whether values differ is the app's values' answer, never their words'.
    @Test("Equal values read as the same, however the app words them; values the app tells apart differ")
    func sameByValue() {
        let battery = ComparisonTable.Attribute(id: "battery", title: Text(verbatim: "Battery"), values: [
            "basic": 5000, "plus": 5000, "pro": 5000
        ]) { Text("\($0) mAh") }
        let rows = ComparisonTableLook.rows([battery], items: Self.items, highlightsDifferences: true)
        #expect(rows[0].emphasis == nil, "every thing's battery is 5000 mAh")
        let applied = AppliedAccessibilityReading.values(in: Self.table(attributes: [battery]).frame(width: 360))
        let labels = applied.filter { $0.element == .ignoringParts }.compactMap { AccessibilityWords($0).label }
        #expect(labels == ["Features: Battery"])
        let rounded = ComparisonTable.Attribute(id: "rating", title: Text(verbatim: "Rating"), values: [
            "basic": 4.4, "plus": 4.6
        ]) { _ in Text(verbatim: "4.5") }
        let basicAndPlus = Array(Self.items.prefix(2))
        let roundedRows = ComparisonTableLook.rows([rounded], items: basicAndPlus, highlightsDifferences: true)
        #expect(roundedRows[0].emphasis != nil, "the app's values differ, though its words for them match")
    }

    @Test("Where the app doesn't highlight differences, every attribute reads by its title alone")
    func differencesOff() {
        let applied = AppliedAccessibilityReading.values(
            in: Self.table(highlightsDifferences: false).frame(width: 360)
        )
        let labels = applied.filter { $0.element == .ignoringParts }.compactMap { AccessibilityWords($0).label }
        #expect(labels.sorted() == ["Features: Battery", "Features: Storage"])
    }

    @Test("Without the app's removal there's nothing to remove; with it, each thing has its own Remove button")
    func removeButtons() {
        func removeLabels(_ table: ComparisonTable) -> [String] {
            AppliedAccessibilityReading.values(in: table.frame(width: 360))
                .compactMap { AccessibilityWords($0).label }
                .filter { $0.hasPrefix("Remove") }
        }
        #expect(removeLabels(Self.table()).isEmpty)
        #expect(removeLabels(Self.table(removed: HeldValue([]))) == ["Remove Basic", "Remove Plus", "Remove Pro"])
    }

    @Test("Removing a thing tells the app its identity, and the log only its column's place")
    func removing() throws {
        let log = ComponentLog()
        let removed = HeldValue<[String]>([])
        let drawn = DrawnAccessibility(Self.table(removed: removed).frame(width: 360).log(log.log))
        try drawn.activate(named: "Remove Plus")
        #expect(removed.value == ["plus"])
        let removals = log.sink.entries.filter { $0.message.hasPrefix("columnRemoved") }
        let written = removals.map { LogCoverageTests.Written($0) }
        #expect(written == [LogCoverageTests.Written(.info, "columnRemoved index=2")])
        #expect(removals.allSatisfy { $0.category == DataTableEvents.category })
        #expect(log.sink.entries.allSatisfy { !$0.message.contains("plus") && !$0.message.contains("Plus") })
    }

    @Test("It writes nothing of its own: the data table writes what it shows and what's removed")
    func logs() {
        let log = ComponentLog()
        _ = Stage(Self.table().frame(width: 360).log(log.log))
        let categories = Set(log.sink.entries.map(\.category))
        #expect(categories.contains(DataTableEvents.category))
        #expect(log.sink.entries.contains { $0.message == "shown rows=2 columns=4" })
        #expect(!categories.contains { $0.contains("comparison") })
    }

    @Test(
        "The attributes lead the things' values: on the left left to right, the right right to left, in every theme",
        arguments: Theme.Family.allCases, ComponentDirection.directions
    )
    func rightToLeft(family: Theme.Family, direction: LayoutDirection) throws {
        let item = ComparisonTable.Item(id: "a", title: Text(verbatim: "A"))
        let attribute = ComparisonTable.Attribute(
            id: "probe",
            title: ComponentDirection.probe(ComponentDirection.red),
            values: ["a": 0]
        ) { _ in
            ComponentDirection.probe(ComponentDirection.blue)
        }
        let table = ComparisonTable([item], attributes: [attribute], attributesTitle: Text(verbatim: "F")) { _ in }
            .frame(width: 300)
        try ComponentDirection.expect(
            ComponentDirection.red,
            before: ComponentDirection.blue,
            in: table,
            family: family,
            direction: direction
        )
    }

    /// An attribute's title is a few words, as a table's cells are: below the accessibility sizes the attributes'
    /// column doesn't wrap, so a long title makes it wider than a phone, as any table's first column does. The things'
    /// columns scroll sideways, so a thing's title may be longer.
    @Test(
        "Its things and attributes in each script show inside a narrow phone, at the default size and the largest",
        arguments: ScriptSample.all, ScriptRenderingTests.textSizes
    )
    func scripts(sample: ScriptSample, textSize: DynamicTypeSize) throws {
        let items = [
            ComparisonTable.Item(id: "a", title: Text(verbatim: sample.title), image: ImageReference(id: "a")),
            ComparisonTable.Item(id: "b", title: Text(verbatim: sample.name))
        ]
        let attribute = ComparisonTable.Attribute(id: "t", title: Text(verbatim: sample.label), values: [
            "a": sample.label, "b": sample.seven
        ]) { Text(verbatim: $0) }
        try ComponentScripts.expectInside(
            ComparisonTable(
                items,
                attributes: [attribute],
                attributesTitle: Text(verbatim: sample.label),
                highlightedItem: "b"
            ) { _ in },
            textSize: textSize,
            locale: sample.nativeDigits,
            width: ComponentScripts.narrowWidth
        )
    }
}
