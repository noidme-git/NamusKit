import Foundation

/// The marketplace's catalogue as one tree: its categories in the backend's order, each found by its identifier, with
/// its children and its path from the top.
///
/// The catalogue comes from the backend, so the tree checks it whole before an app uses it, and refuses it with
/// ``ListingsError/malformed`` when it finds:
///
/// - two categories with one identifier, a parent the catalogue doesn't have, or a cycle;
/// - a tree more than 16 categories deep, or a condition nested more than 16 levels deep;
/// - two attributes with one key in a schema, or two options with one identifier in an attribute;
/// - a condition, on an attribute or on one of its options, naming an attribute that isn't before that one in the
///   schema, so one pass in the schema's order settles which values count.
///
/// ```swift
/// let tree = try CategoryTree(categories)
/// let path = tree.path(to: listing.categoryID)   // from the top down to the listing's category
/// ```
///
/// It's kept as the flat list of its categories, and reading one back runs the same checks.
public struct CategoryTree: Sendable, Hashable, Codable {
    /// The most categories a path from the top may hold.
    static let maximumDepth = 16
    /// The most levels a condition may nest.
    static let maximumConditionDepth = 16

    /// Every category, in the backend's order.
    public let categories: [ListingCategory]
    /// Each category's place in ``categories``.
    private let positions: [ListingCategory.ID: Int]
    /// The places of each category's children in ``categories``, in the backend's order.
    private let childPositions: [ListingCategory.ID: [Int]]
    /// The places of the categories at the top, in the backend's order.
    private let rootPositions: [Int]

    /// Creates a tree from the backend's catalogue, after checking it whole.
    ///
    /// - Parameter categories: Every category, in the backend's order.
    /// - Throws: ``ListingsError/malformed`` when the catalogue isn't one tree the kit takes.
    public init(_ categories: [ListingCategory]) throws(ListingsError) {
        var positions: [ListingCategory.ID: Int] = [:]
        for (position, category) in categories.enumerated() {
            guard positions.updateValue(position, forKey: category.id) == nil else { throw .malformed }
        }
        var childPositions: [ListingCategory.ID: [Int]] = [:]
        var rootPositions: [Int] = []
        for (position, category) in categories.enumerated() {
            if let parentID = category.parentID {
                guard positions[parentID] != nil else { throw .malformed }
                childPositions[parentID, default: []].append(position)
            } else {
                rootPositions.append(position)
            }
        }
        // Every category reaches the top within the deepest path allowed; one in a cycle never does.
        for category in categories {
            var depth = 1
            var parentID = category.parentID
            while let id = parentID, let position = positions[id] {
                depth += 1
                guard depth <= Self.maximumDepth else { throw .malformed }
                parentID = categories[position].parentID
            }
        }
        for schema in categories.lazy.compactMap(\.schema) where Self.isWellFormed(schema) == false {
            throw .malformed
        }
        self.categories = categories
        self.positions = positions
        self.childPositions = childPositions
        self.rootPositions = rootPositions
    }

    /// Creates a tree from the flat list of its categories, after the same checks as ``init(_:)``.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        let categories = try container.decode([ListingCategory].self)
        guard let tree = try? CategoryTree(categories) else {
            throw DecodingError.dataCorruptedError(
                in: container,
                debugDescription: "The categories aren't one tree the kit takes."
            )
        }
        self = tree
    }

    /// Writes the tree as the flat list of its categories.
    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(categories)
    }

    /// The categories at the top, in the backend's order.
    public var roots: [ListingCategory] {
        rootPositions.map { categories[$0] }
    }

    /// The category with the identifier `id`; nil when the catalogue has none.
    public subscript(id: ListingCategory.ID) -> ListingCategory? {
        positions[id].map { categories[$0] }
    }

    /// The categories directly inside the one identified by `id`, in the backend's order; empty for an unknown one.
    public func children(of id: ListingCategory.ID) -> [ListingCategory] {
        childPositions[id, default: []].map { categories[$0] }
    }

    /// The categories from the top down to the one identified by `id`, ending with it; empty for an unknown one.
    public func path(to id: ListingCategory.ID) -> [ListingCategory] {
        var path: [ListingCategory] = []
        var next: ListingCategory.ID? = id
        while let id = next, let category = self[id] {
            path.append(category)
            next = category.parentID
        }
        return path.reversed()
    }

    /// Whether the category identified by `id` is the one identified by `ancestor` or inside it, at any depth; false
    /// when the catalogue has no category `id`.
    public func isWithin(_ id: ListingCategory.ID, _ ancestor: ListingCategory.ID) -> Bool {
        path(to: id).contains { $0.id == ancestor }
    }

    /// Whether `schema` passes the tree's checks: one key an attribute, one identifier an option, and each condition
    /// well formed for the attributes before the one it's on.
    private static func isWellFormed(_ schema: ListingSchema) -> Bool {
        var keysBefore: Set<ListingAttribute.Key> = []
        for attribute in schema.attributes {
            guard isWellFormed(attribute.condition, before: keysBefore) else { return false }
            if case .choice(let choice) = attribute.kind, case .listed(let options) = choice.options {
                var ids: Set<String> = []
                for option in options {
                    guard ids.insert(option.id).inserted, isWellFormed(option.condition, before: keysBefore) else {
                        return false
                    }
                }
            }
            guard keysBefore.insert(attribute.key).inserted else { return false }
        }
        return true
    }

    /// Whether `condition` nests no more levels than a condition may, and names only attributes among `keysBefore`;
    /// true for no condition.
    private static func isWellFormed(
        _ condition: ListingAttribute.Condition?,
        before keysBefore: Set<ListingAttribute.Key>
    ) -> Bool {
        guard let condition else { return true }
        return condition.nests(deeperThan: maximumConditionDepth) == false && condition.names(onlyAmong: keysBefore)
    }
}
