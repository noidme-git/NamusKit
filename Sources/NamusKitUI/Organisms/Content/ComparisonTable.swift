import SwiftUI

/// A few things side by side, a column each, with a row for each attribute the app compares them by: phones by their
/// battery and storage, plans by their price and screens, rooms by their beds and view.
///
/// ```swift
/// ComparisonTable(
///     phones.map { phone in
///         ComparisonTable.Item(id: phone.id, title: Text(verbatim: phone.name), image: phone.photo)
///     },
///     attributes: [
///         ComparisonTable.Attribute(id: "battery", title: Text("Battery"), values: batteries) { Text("\($0) mAh") },
///         ComparisonTable.Attribute(id: "storage", title: Text("Storage"), values: storage) { Text("\($0) GB") }
///     ],
///     attributesTitle: Text("Features"),
///     highlightedItem: viewedPhone.id
/// ) { id in
///     compared.removeAll { $0.id == id }
/// }
/// ```
///
/// It's a ``DataTable`` whose first column holds the attributes' titles under the app's `attributesTitle`, and whose
/// other columns are the things, in the app's order, each under its title and its picture. An attribute holds a value
/// for each thing by the thing's identity, so a thing removed takes its values with it, and a thing an attribute has
/// no value for shows the table's empty cell. Made for two to four things: more scroll sideways, as any table's
/// columns do, while the attributes stay put. The thing the app highlights, such as the one the person came from, is
/// its column's highlight; where the app gives `onRemove`, each thing's column has a button that removes it, and the
/// app takes it away. An attribute whose values differ among the things shown, a missing value differing from a
/// present one, is set apart: its values are drawn in the heavier words of the theme's emphasis text role, on no
/// surface, so the highlight stays the thing's. Values differ where the app's values do, whatever words show them:
/// two batteries of 5000 mAh are the same however the app words them. At the accessibility text sizes the table
/// stacks, as a data table does, starting with the things, each with its picture, title and remove button.
///
/// - States: two to four things; a thing highlighted; differences highlighted, or not, as the app chooses; values
///   missing; stacked at the accessibility text sizes; things that can be removed.
/// - Interactions: scroll sideways; remove a thing, when the app gives `onRemove`.
///
/// VoiceOver reads it as a data table does: a "Table" group with how many attributes it has, each thing's remove
/// button, named "Remove" and its title, then each attribute under the first column's title, "Features: Battery",
/// followed by "Values differ" where its values differ, with each thing's value under its title, "Basic: 4000 mAh,
/// Plus: 5000 mAh, highlighted", a missing value left out. It writes nothing of its own: the data table writes how
/// many rows and columns it shows, and each column removed by its place, never a title, a value or a thing's identity.
///
/// Don't use it for a single thing's details: that's a ``FactList``. Keep attribute titles and values to a few words:
/// below the accessibility sizes the attributes' column doesn't wrap, so a long title makes it wider than a phone,
/// and a long value makes a wide column. Give a price or a rating as the value, in words the app formats.
///
/// - Made of: a ``DataTable``, its columns' pictures and remove buttons included.
/// - Used by: an app's product comparisons, plan pickers and listings compared side by side.
public struct ComparisonTable: View {
    /// One of the things compared: a column of the table, under its title and its picture.
    public struct Item: Sendable, Identifiable {
        /// The thing's identity among those compared, which the attributes' values are keyed by. The log never writes
        /// it.
        public var id: String
        /// The thing's title over its column, such as a product's name.
        public var title: Text
        /// A picture over the title, such as the product's photo; nil for none.
        public var image: ImageReference?

        /// Creates a thing to compare.
        ///
        /// - Parameters:
        ///   - id: The thing's identity among those compared.
        ///   - title: The thing's title over its column.
        ///   - image: A picture over the title; none by default.
        public init(id: String, title: Text, image: ImageReference? = nil) {
            self.id = id
            self.title = title
            self.image = image
        }
    }

    /// One attribute the things are compared by: a row of the table, its title first, then each thing's value.
    ///
    /// The app gives each thing's value as its own, such as a battery's capacity, with the words that show it. The
    /// comparison tells whether the values differ by the values, never by their words.
    public struct Attribute: Sendable, Identifiable {
        /// The attribute's identity among the table's attributes.
        public var id: String
        /// The attribute's title, such as "Battery".
        public var title: Text
        /// Each thing's value in the app's words, by the thing's identity; a thing with none shows an empty cell.
        let values: [String: Text]
        /// Each thing's value's group, by the thing's identity: things whose values are equal share a group, and no
        /// others do.
        let valueGroups: [String: Int]

        /// Creates an attribute from the app's values, each shown in the words `text` gives it.
        ///
        /// ```swift
        /// ComparisonTable.Attribute(id: "battery", title: Text("Battery"), values: batteries) { Text("\($0) mAh") }
        /// ```
        ///
        /// - Parameters:
        ///   - id: The attribute's identity among the table's attributes.
        ///   - title: The attribute's title.
        ///   - values: Each thing's value, by the thing's identity, such as its battery's capacity: things whose
        ///     values are equal have the same value for the attribute. A thing with none shows an empty cell.
        ///   - text: The words that show a value, such as "5000 mAh".
        public init<Value: Hashable>(id: String, title: Text, values: [String: Value], text: (Value) -> Text) {
            self.id = id
            self.title = title
            self.values = values.mapValues(text)
            var groups: [Value: Int] = [:]
            self.valueGroups = values.mapValues { value in
                if let group = groups[value] {
                    return group
                }
                groups[value] = groups.count
                return groups.count - 1
            }
        }
    }

    private let items: [Item]
    private let attributes: [Attribute]
    private let attributesTitle: Text
    private let highlightedItem: String?
    private let highlightsDifferences: Bool
    private let onRemove: ((String) -> Void)?

    /// Creates a comparison.
    ///
    /// - Parameters:
    ///   - items: The things compared, in order, a column each.
    ///   - attributes: The attributes they're compared by, in order, a row each.
    ///   - attributesTitle: The title over the attributes' column, in the app's words, such as "Features"; VoiceOver
    ///     reads it before each attribute.
    ///   - highlightedItem: The identity of a thing to highlight, such as the one the person came from; none by
    ///     default.
    ///   - highlightsDifferences: Whether the attributes whose values differ among the things are set apart, by
    ///     weight on screen and in words for VoiceOver; true by default.
    ///   - onRemove: What removing a thing does, given its identity: the app takes it away. Nil, the default, for a
    ///     comparison people can't change.
    public init(
        _ items: [Item],
        attributes: [Attribute],
        attributesTitle: Text,
        highlightedItem: String? = nil,
        highlightsDifferences: Bool = true,
        onRemove: ((String) -> Void)? = nil
    ) {
        self.items = items
        self.attributes = attributes
        self.attributesTitle = attributesTitle
        self.highlightedItem = highlightedItem
        self.highlightsDifferences = highlightsDifferences
        self.onRemove = onRemove
    }

    /// The things and their attributes, as a data table.
    public var body: some View {
        let items = items
        DataTable(
            columns: ComparisonTableLook.columns(items, attributesTitle: attributesTitle),
            rows: ComparisonTableLook.rows(attributes, items: items, highlightsDifferences: highlightsDifferences),
            highlightedColumn: ComparisonTableLook.highlightedColumn(of: highlightedItem, in: items),
            onColumnRemove: onRemove.map { remove in
                { (column: Int) in
                    if let item = ComparisonTableLook.item(inColumn: column, of: items) {
                        remove(item)
                    }
                }
            }
        )
    }
}

/// How a comparison sets out its things and attributes as a data table's columns and rows, and which thing a column
/// holds: pure value code.
enum ComparisonTableLook {
    /// The attributes' column's identity. A thing's column's identity is its own behind a prefix this one lacks, so
    /// no thing's identity, whatever it is, is the attributes' column's or another thing's.
    static let attributesColumn = "attributes"

    /// The table's columns: the attributes' first, under `attributesTitle`, then one for each of `items`, in order,
    /// under its title and picture.
    static func columns(_ items: [ComparisonTable.Item], attributesTitle: Text) -> [DataTable.Column] {
        [DataTable.Column(id: attributesColumn, title: attributesTitle)] + items.map { item in
            DataTable.Column(id: "item.\(item.id)", title: item.title, image: item.image)
        }
    }

    /// The table's rows: one for each of `attributes`, in order, named by its title, with each of `items`' values in
    /// the things' order, nil where the attribute has none for a thing; where `highlightsDifferences`, an attribute
    /// whose values' groups ``differ(_:)`` among the things shown is set apart in the kit's words, "Values differ".
    static func rows(
        _ attributes: [ComparisonTable.Attribute],
        items: [ComparisonTable.Item],
        highlightsDifferences: Bool
    ) -> [DataTable.Row] {
        attributes.map { attribute in
            let differs = highlightsDifferences && differ(items.map { attribute.valueGroups[$0.id] })
            return DataTable.Row(
                id: attribute.id,
                header: attribute.title,
                cells: items.map { attribute.values[$0.id] },
                emphasis: differs ? Text(differsWords) : nil
            )
        }
    }

    /// Whether `groups`, the groups of an attribute's values for each thing shown, aren't all the same: a missing
    /// value differs from a present one.
    static func differ(_ groups: [Int?]) -> Bool {
        guard let first = groups.first else { return false }
        return groups.contains { $0 != first }
    }

    /// "Values differ": what VoiceOver reads after an attribute whose values differ among the things compared.
    static var differsWords: LocalizedStringResource {
        LocalizedStringResource(
            "comparison-table.differs",
            defaultValue: "Values differ",
            bundle: #bundle,
            comment: """
                What VoiceOver reads after an attribute in a comparison of a few products or plans side by side, such \
                as Battery, when the things compared don't all have the same value for it.
                """
        )
    }

    /// The column, counted from the first, of the thing whose identity is `item`; nil for none or one not compared.
    static func highlightedColumn(of item: String?, in items: [ComparisonTable.Item]) -> Int? {
        guard let item, let index = items.firstIndex(where: { $0.id == item }) else { return nil }
        return index + 1
    }

    /// The identity of the thing in the column at `column`, counted from the first; nil for the attributes' column or
    /// one past the things.
    static func item(inColumn column: Int, of items: [ComparisonTable.Item]) -> String? {
        let index = column - 1
        return items.indices.contains(index) ? items[index].id : nil
    }
}

#Preview("Comparison table") {
    ThemesPreview {
        ComparisonTable(
            ["Basic", "Plus", "Pro"].map { name in
                ComparisonTable.Item(id: name, title: Text(verbatim: name), image: ImageReference(id: name))
            },
            attributes: [
                ComparisonTable.Attribute(id: "battery", title: Text(verbatim: "Battery"), values: [
                    "Basic": 4000, "Plus": 5000, "Pro": 5000
                ]) { Text(verbatim: "\($0) mAh") },
                ComparisonTable.Attribute(id: "storage", title: Text(verbatim: "Storage"), values: [
                    "Basic": 64, "Pro": 256
                ]) { Text(verbatim: "\($0) GB") }
            ],
            attributesTitle: Text(verbatim: "Features"),
            highlightedItem: "Plus"
        ) { _ in }
        .frame(width: 340)
    }
}
