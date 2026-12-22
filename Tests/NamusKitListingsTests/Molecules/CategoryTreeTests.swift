import Foundation
import NamusKitListings
import Testing

/// The catalogue checked as one tree: the backend's order kept, and a catalogue that isn't one tree refused whole.
struct CategoryTreeTests {
    /// A category named `id`, inside `parent`, with `schema`.
    static func category(_ id: String, in parent: String? = nil, schema: ListingSchema? = nil) -> ListingCategory {
        ListingCategory(id: .sample(id), parentID: parent.map { .sample($0) }, title: id.capitalized, schema: schema)
    }

    /// A small catalogue in the backend's order: vehicles and homes, cars and bicycles in vehicles, flats in homes,
    /// and electric and road bicycles.
    static let catalogue = [
        category("vehicles"),
        category("homes"),
        category("cars", in: "vehicles", schema: ListingSchema()),
        category("bicycles", in: "vehicles"),
        category("flats", in: "homes", schema: ListingSchema(price: .init(periods: [.month]), requiresLocality: true)),
        category("electric", in: "bicycles", schema: ListingSchema()),
        category("road", in: "bicycles", schema: ListingSchema())
    ]

    /// A chain of `depth` categories, each inside the one before.
    static func chain(depth: Int) -> [ListingCategory] {
        (1...depth).map { level in category("level-\(level)", in: level == 1 ? nil : "level-\(level - 1)") }
    }

    /// A category whose second attribute, or that attribute's one option, is asked under a condition `depth` levels
    /// deep on the first.
    static func condition(depth: Int, onOption: Bool = false) -> [ListingCategory] {
        var condition = ListingAttribute.Condition.isOn(.sample("flag"))
        for _ in 1..<depth {
            condition = .not(condition)
        }
        return onOption
            ? schema([flag("flag"), choice("asked", options: ["one"], offering: condition)])
            : schema([flag("flag"), flag("asked", when: condition)])
    }

    /// A category whose schema has `attributes`.
    static func schema(_ attributes: [ListingAttribute]) -> [ListingCategory] {
        [category("things", schema: ListingSchema(attributes: attributes))]
    }

    /// A choice attribute keyed `key` with options identified by `ids`, each offered while `condition` holds.
    static func choice(
        _ key: String,
        options ids: [String],
        offering condition: ListingAttribute.Condition? = nil
    ) -> ListingAttribute {
        ListingAttribute(
            key: .sample(key),
            title: key,
            kind: .choice(.init(options: .listed(ids.map { .init(id: $0, title: $0, condition: condition) })))
        )
    }

    /// A flag attribute keyed `key`, asked while `condition` holds.
    static func flag(_ key: String, when condition: ListingAttribute.Condition? = nil) -> ListingAttribute {
        ListingAttribute(key: .sample(key), title: key, kind: .flag, condition: condition)
    }

    /// A condition naming the attribute `key` from inside an `all`, an `any` and a `not`.
    static func nested(_ key: String) -> ListingAttribute.Condition {
        .all([.isOn(.sample("first")), .any([.not(.chosen(.sample(key), anyOf: ["one"]))])])
    }

    /// Catalogues that aren't one tree the kit takes, each with what's wrong with it.
    static let malformed: [(String, [ListingCategory])] = [
        ("two categories with one identifier", catalogue + [category("cars", in: "homes")]),
        ("a parent the catalogue doesn't have", [category("road", in: "bicycles")]),
        ("a category inside itself", [category("loop", in: "loop")]),
        ("a cycle", [category("first", in: "second"), category("second", in: "first")]),
        ("a tree 17 deep", chain(depth: 17)),
        ("an attribute's condition 17 deep", condition(depth: 17)),
        ("an option's condition 17 deep", condition(depth: 17, onOption: true)),
        ("two attributes with one key", schema([choice("colour", options: ["red"]), choice("colour", options: [])])),
        ("two options with one identifier", schema([choice("colour", options: ["red", "blue", "red"])])),
        ("an attribute's condition naming a later one", schema([
            flag("first", when: .isOn(.sample("second"))), flag("second")
        ])),
        ("an attribute's condition naming itself", schema([flag("first", when: .isOn(.sample("first")))])),
        ("an attribute's condition naming one the schema lacks", schema([flag("first", when: .isOn(.sample("gone")))])),
        ("a nested condition naming a later attribute", schema([
            flag("first"), flag("second", when: nested("third")), choice("third", options: ["one"])
        ])),
        ("an option's condition naming its own attribute", schema([
            choice("first", options: ["one"], offering: .chosen(.sample("first"), anyOf: ["one"]))
        ])),
        ("an option's condition naming a later attribute", schema([
            choice("first", options: ["one"], offering: .isOn(.sample("second"))), flag("second")
        ]))
    ]

    /// Catalogues at the limits, which the tree takes.
    static let atTheLimits: [(String, [ListingCategory])] = [
        ("no categories", []),
        ("a tree 16 deep", chain(depth: 16)),
        ("an attribute's condition 16 deep", condition(depth: 16)),
        ("an option's condition 16 deep", condition(depth: 16, onOption: true)),
        ("conditions naming attributes before them", schema([
            flag("first"), choice("second", options: ["one"], offering: .isOn(.sample("first"))),
            flag("third", when: nested("second"))
        ])),
        (
            "one option in two attributes",
            schema([choice("colour", options: ["red"]), choice("trim", options: ["red"])])
        ),
        ("one attribute key in two categories", [
            category("cars", schema: ListingSchema(attributes: [choice("colour", options: ["red"])])),
            category("vans", schema: ListingSchema(attributes: [choice("colour", options: ["red"])]))
        ])
    ]

    @Test("The tree keeps the backend's order for its categories, its roots and each category's children")
    func order() throws {
        let tree = try CategoryTree(Self.catalogue)
        #expect(tree.categories == Self.catalogue)
        #expect(tree.roots.map(\.id.rawValue) == ["vehicles", "homes"])
        #expect(tree.children(of: .sample("vehicles")).map(\.id.rawValue) == ["cars", "bicycles"])
        #expect(tree.children(of: .sample("bicycles")).map(\.id.rawValue) == ["electric", "road"])
        #expect(tree.children(of: .sample("road")).isEmpty)
        #expect(tree.children(of: .sample("boats")).isEmpty)
    }

    @Test("A category is found by its identifier, and its path runs from its root down to it")
    func lookUp() throws {
        let tree = try CategoryTree(Self.catalogue)
        #expect(tree[.sample("flats")]?.schema?.requiresLocality == true)
        #expect(tree[.sample("boats")] == nil)
        #expect(tree.path(to: .sample("electric")).map(\.id.rawValue) == ["vehicles", "bicycles", "electric"])
        #expect(tree.path(to: .sample("homes")).map(\.id.rawValue) == ["homes"])
        #expect(tree.path(to: .sample("boats")).isEmpty)
    }

    @Test("A category is within itself and each category on its path, and within no other")
    func within() throws {
        let tree = try CategoryTree(Self.catalogue)
        #expect(tree.isWithin(.sample("electric"), .sample("electric")))
        #expect(tree.isWithin(.sample("electric"), .sample("bicycles")))
        #expect(tree.isWithin(.sample("electric"), .sample("vehicles")))
        #expect(tree.isWithin(.sample("electric"), .sample("cars")) == false)
        #expect(tree.isWithin(.sample("bicycles"), .sample("electric")) == false)
        #expect(tree.isWithin(.sample("boats"), .sample("boats")) == false)
    }

    @Test("A catalogue that isn't one tree is refused whole", arguments: malformed)
    func refused(problem: String, categories: [ListingCategory]) {
        #expect(throws: ListingsError.malformed, "\(problem)") {
            try CategoryTree(categories)
        }
    }

    @Test("A catalogue at the limits is taken", arguments: atTheLimits)
    func taken(limit: String, categories: [ListingCategory]) throws {
        #expect(try CategoryTree(categories).categories == categories, "\(limit)")
    }

    @Test("The tree is kept as its flat list, and reading one back runs the same checks")
    func coding() throws {
        let tree = try CategoryTree(Self.catalogue)
        let data = try JSONEncoder().encode(tree)
        #expect(try JSONDecoder().decode([ListingCategory].self, from: data) == Self.catalogue)
        #expect(try JSONDecoder().decode(CategoryTree.self, from: data) == tree)
        let cycle = try JSONEncoder().encode(
            [Self.category("first", in: "second"), Self.category("second", in: "first")]
        )
        #expect(throws: DecodingError.self) {
            try JSONDecoder().decode(CategoryTree.self, from: cycle)
        }
    }
}
