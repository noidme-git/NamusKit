import Foundation
import NamusKitTesting
import NamusKitWire
import Testing
@testable import NamusKitLanguage

/// The JSON Schemas, generated from the grammar the reader checks, and the copies in `docs/namus/schema`.
@Suite struct SchemaWriterTests {
    /// The folder the generated schemas are kept in.
    static let folder = ExampleProjects.root.appending(path: "docs/namus/schema")

    @Test func thereIsASchemaForEveryFileKindAndTheSharedShapes() {
        let files = SchemaWriter().files()
        #expect(Set(files.keys) == Set(Grammar.kinds.map { "\($0).schema.json" } + [SchemaWriter.commonFile]))
    }

    @Test func theSchemasAreStrictJSONAndTheSameOnEveryRun() throws {
        let first = SchemaWriter().files()
        #expect(first == SchemaWriter().files())
        for (name, data) in first {
            guard case .object(let root) = try JSONValue(parsing: data) else {
                Issue.record("\(name) isn't an object")
                continue
            }
            #expect(root["$schema"] == .string("https://json-schema.org/draft/2020-12/schema"))
        }
    }

    @Test func everyObjectIsClosed() throws {
        for (name, data) in SchemaWriter().files() {
            var open: [String] = []
            Self.collectOpenObjects(in: try JSONValue(parsing: data), at: name, into: &open)
            #expect(open.isEmpty, "\(open)")
        }
    }

    /// Adds the place of each schema object that lists `properties` without closing them.
    static func collectOpenObjects(in value: JSONValue, at place: String, into open: inout [String]) {
        switch value {
        case .object(let members):
            if members["properties"] != nil, members["additionalProperties"] != .bool(false) {
                open.append(place)
            }
            for (key, member) in members { collectOpenObjects(in: member, at: place + "/" + key, into: &open) }
        case .array(let elements):
            for (index, element) in elements.enumerated() {
                collectOpenObjects(in: element, at: "\(place)/\(index)", into: &open)
            }
        default:
            break
        }
    }

    /// The schemas in `docs/namus/schema` are exactly what the writer gives. Run with `NAMUSKIT_UPDATE_SCHEMAS=1` to
    /// write them after the grammar changes.
    @Test func theDocumentedSchemasMatchTheGrammar() throws {
        let files = SchemaWriter().files()
        if ProcessInfo.processInfo.environment["NAMUSKIT_UPDATE_SCHEMAS"] == "1" {
            try FileManager.default.createDirectory(at: Self.folder, withIntermediateDirectories: true)
            for (name, data) in files { try data.write(to: Self.folder.appending(path: name)) }
        }
        for (name, data) in files {
            let written = try? Data(contentsOf: Self.folder.appending(path: name))
            #expect(
                written == data,
                "docs/namus/schema/\(name) is out of date: run the tests with NAMUSKIT_UPDATE_SCHEMAS=1"
            )
        }
        let extra = try FileManager.default.contentsOfDirectory(atPath: Self.folder.path(percentEncoded: false))
            .filter { !$0.hasPrefix(".") && files[$0] == nil }
        #expect(extra.isEmpty, "\(extra)")
    }

    /// Every pattern is one every regular expression engine reads: no lookaround and no inline group, which RE2 and
    /// Rust's regex crate refuse.
    @Test func everyPatternIsPortable() throws {
        for (name, data) in SchemaWriter().files() {
            var patterns: [String] = []
            Self.collectPatterns(in: try JSONValue(parsing: data), into: &patterns)
            for pattern in patterns {
                #expect(!pattern.contains("(?"), "\(name): \(pattern)")
            }
        }
    }

    /// A capability's areas are refused in the schema too, where an action's `do` also refuses the built-in names.
    @Test func theSchemaRefusesTheLanguagesOwnAreasForACapability() throws {
        let common = try #require(SchemaWriter().files()[SchemaWriter.commonFile])
        var patterns: [String] = []
        Self.collectPatterns(in: try JSONValue(parsing: common), into: &patterns)
        #expect(patterns.contains(try #require(Grammar.capabilityName.excludedPattern)))
    }

    /// Adds every `pattern` in `value`.
    static func collectPatterns(in value: JSONValue, into patterns: inout [String]) {
        switch value {
        case .object(let members):
            if case .string(let pattern)? = members["pattern"] { patterns.append(pattern) }
            for member in members.values { collectPatterns(in: member, into: &patterns) }
        case .array(let elements):
            for element in elements { collectPatterns(in: element, into: &patterns) }
        default:
            break
        }
    }

    /// A capability's name as the reader checks it agrees with the schema's two patterns, the name and the areas it
    /// may not be in, over names generated from the language's own areas, near misses and broken parts.
    @Test(arguments: [UInt64(1), 2, 3, 4])
    func aCapabilityNameMatchesItsSchema(seed: UInt64) throws {
        let rule = Grammar.capabilityName
        let pattern = try Regex(try #require(rule.pattern)).matchingSemantics(.unicodeScalar)
        let excluded = try Regex(try #require(rule.excludedPattern)).matchingSemantics(.unicodeScalar)
        var random = SeededRandomNumberGenerator(seed: seed)
        let parts = Array(Action.builtInAreas) + [
            "message", "send", "apis", "dataSet", "x", "a1", "Message", "9lives", "", "note_tag", "\u{E9}t\u{E9}",
            String(repeating: "a", count: 48), String(repeating: "b", count: 49)
        ]
        for _ in 0..<300 {
            let count = Int.random(in: 1...5, using: &random)
            let name = (0..<count).map { _ in parts.randomElement(using: &random) ?? "" }.joined(separator: ".")
            let isNamed = (try? pattern.firstMatch(in: name)) != nil
            let schemaAccepts = isNamed && (try? excluded.firstMatch(in: name)) == nil
            #expect(rule.matches(name) == schemaAccepts, "\(name)")
        }
    }
}

/// Content rebuilt from declared types: the one set of rules for responses, bundled content and literals.
@Suite struct ContentReaderTests {
    let reader = ContentReader(
        records: [
            "Item": RecordType(
                "Item",
                fields: [
                    RecordType.Field("id", .id), RecordType.Field("count", .integer),
                    RecordType.Field("note", .optional(.string))
                ]
            )
        ],
        enumerations: ["Size": EnumerationType("Size", cases: ["small", "large"])],
        imageHosts: ["img.example.com"],
        limits: .standard
    )

    func read(_ json: String, as type: ValueType) -> Value? {
        var reader = reader
        return (try? JSONValue(parsing: Data(json.utf8))).flatMap { reader.read($0, as: type) }
    }

    @Test(arguments: [
        (#""499.00""#, ValueType.decimal, true), ("499", .decimal, false), (#""4.123456789""#, .decimal, false),
        (#""1234567890123456789""#, .decimal, false), (#""-0.5""#, .decimal, true), (#""1e3""#, .decimal, false),
        ("3", .integer, true), ("3.5", .integer, false), (#""3""#, .integer, true),
        (#""2026-12-11T09:30:00Z""#, .date, true), (#""2026-12-11T09:30:00""#, .date, false),
        (#""2026-12-11""#, .date, false),
        (#""PT5M""#, .duration, true), (#""5 minutes""#, .duration, false),
        (#""small""#, .named("Size"), true), (#""medium""#, .named("Size"), false),
        (#""a1""#, .id, true), (#""has space""#, .id, false), ("\"\"", .id, false),
        (#"{"amount":"10.00","currency":"EUR"}"#, .money, true),
        (#"{"amount":"10.00","currency":"eur"}"#, .money, false),
        (#"{"url":"https://img.example.com/a.jpg"}"#, .image, true),
        (#"{"url":"http://img.example.com/a.jpg"}"#, .image, false),
        (#"{"url":"https://evil.example.com/a.jpg"}"#, .image, false),
        (#""shalom \u200F""#, .string, true), (#""name\u202Etxt.exe""#, .string, false),
        (#""a\u2066b\u2069""#, .string, false), (#""a\u202Ab""#, .string, false),
        (#""line one\nline two""#, .string, true), (#""bell\u0007""#, .string, false),
        (#""words""#, .text, false), ("null", .optional(.integer), true), ("null", .integer, false)
    ])
    func eachTypeHasOneRule(json: String, type: ValueType, fits: Bool) {
        #expect((read(json, as: type) != nil) == fits, "\(json) as \(type)")
    }

    @Test func aRecordKeepsOnlyItsDeclaredFields() {
        var reader = reader
        let json = try? JSONValue(parsing: Data(#"{"id":"a1","count":2,"extra":"x","note":null}"#.utf8))
        let value = json.flatMap { reader.read($0, as: .named("Item")) }
        #expect(value == .record(["id": .string("a1"), "count": .integer(2), "note": .null]))
        #expect(reader.droppedFields == 1)
    }

    @Test func moneyAndAnImageKeepOnlyTheirMembersAndCountTheRest() {
        var reader = reader
        let money = try? JSONValue(parsing: Data(#"{"amount":"10.00","currency":"EUR","tax":"1.00"}"#.utf8))
        #expect(money.flatMap { reader.read($0, as: .money) } == .money(amount: 10, currencyCode: "EUR"))
        let image = try? JSONValue(parsing: Data(#"{"url":"https://img.example.com/a.jpg","width":640,"x":1}"#.utf8))
        #expect(image.flatMap { reader.read($0, as: .image) } != nil)
        #expect(reader.droppedFields == 3)
    }

    @Test func aRecordIsAllOrNothing() {
        var reader = reader
        // A field present but unfit, even one that may be missing, makes the record unfit, never null.
        let json = try? JSONValue(parsing: Data(#"{"id":"a1","count":2,"note":7}"#.utf8))
        #expect(json.flatMap { reader.read($0, as: .named("Item")) } == nil)
    }

    @Test func anIntegerBeyondTwoToTheFiftyThirdTravelsAsText() {
        #expect(read(#""9223372036854775807""#, as: .integer) == .integer(.max))
        #expect(read("9007199254740992", as: .integer) == .integer(9_007_199_254_740_992))
        #expect(read("9007199254740994", as: .integer) == nil)
        #expect(read(#""9223372036854775808""#, as: .integer) == nil)
    }

    @Test func aListKeepsTheItemsThatFitAndCountsTheRest() {
        var reader = reader
        let json = try? JSONValue(parsing: Data(#"[{"id":"a1","count":1},{"id":"a2"},{"id":"a3","count":"x"}]"#.utf8))
        let value = json.flatMap { reader.read($0, as: .list(.named("Item"))) }
        #expect(value == .list([.record(["id": .string("a1"), "count": .integer(1), "note": .null])]))
        #expect(reader.droppedItems == 2)
    }

    @Test func aLiteralIntegerIsANumberNeverText() {
        var reader = reader
        #expect(reader.read(Literal.string("3"), as: .integer) == nil)
        #expect(reader.read(Literal.number(3), as: .integer) == .integer(3))
    }

    @Test func aListOverTheLimitIsRefused() {
        var limits = Limits.standard
        limits.itemsPerPage = 2
        var reader = ContentReader(records: [:], enumerations: [:], imageHosts: [], limits: limits)
        #expect(reader.read(JSONValue.array([.number(1), .number(2), .number(3)]), as: .list(.integer)) == nil)
    }
}

/// Counting the arguments a String Catalog's formats place.
@Suite struct StringCatalogTests {
    @Test(arguments: [
        ("Hello", 0), ("%@", 1), ("%lld items", 1), ("%1$@ from %2$lld ratings", 2), ("%2$@ then %1$@", 2),
        ("100%%", 0),
        ("%.2f%%", 1), ("%#@items@", 1), ("%-5d|%05.1f", 2), ("%3$@", 3)
    ])
    func argumentsAreCountedAsFoundationReadsThem(format: String, count: Int) {
        #expect(FormatSpecifiers.argumentCount(in: format) == count)
    }

    @Test func aCatalogIsReadForItsKeysLocalesAndArguments() throws {
        let data = try Data(contentsOf: ExampleProjects.folder("shop").appending(path: "Namus.xcstrings"))
        let catalog = try StringCatalog.read(data, file: "Namus.xcstrings", limits: .standard).get()
        #expect(catalog.sourceLanguage == "en")
        #expect(catalog.entries["product.rating"] == StringCatalog.Entry(locales: ["en", "hi"], argumentCount: 2))
        #expect(catalog.entries["home.title"]?.argumentCount == 0)
    }

    @Test func aCatalogThatIsntOneIsRefused() {
        for text in [
            "[]", #"{"strings":{}}"#, #"{"sourceLanguage":"en","strings":[]}"#,
            #"{"sourceLanguage":"en","strings":{"a":1}}"#
        ] {
            #expect(throws: LanguageError.self) {
                try StringCatalog.read(Data(text.utf8), file: "Namus.xcstrings", limits: .standard).get()
            }
        }
    }
}
