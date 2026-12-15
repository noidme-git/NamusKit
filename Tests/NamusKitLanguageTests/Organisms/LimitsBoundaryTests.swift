import Foundation
import NamusKitWire
import Testing
@testable import NamusKitLanguage

// Each JSON fixture stays on its line, so a case reads as the file a person would write.
// swiftlint:disable line_length

/// Every bound in ``Limits``, held at its value and refused one past it.
///
/// A bound the checks read from the limits they're given is tried by setting it to what a small case holds, then to
/// one less. A bound the grammar states, as the published schema does, is tried at its standard value. Each bound has
/// one case in ``bounds``, so one added to ``Limits`` without a case here fails ``everyBoundHasACase()``.
@Suite struct LimitsBoundaryTests {
    /// One bound's case: what holds at the bound, and what's refused one past it.
    struct Bound: CustomTestStringConvertible, Sendable {
        /// The bound's name in ``Limits``.
        let name: String
        /// Expects a case at the bound to be accepted, and the case one past it to be refused.
        let check: @Sendable () throws -> Void
        var testDescription: String { name }
    }

    @Test(arguments: bounds)
    func aBoundHoldsAtItsValueAndRefusesOnePast(bound: Bound) throws {
        try bound.check()
    }

    @Test func everyBoundHasACase() {
        let declared = Mirror(reflecting: Limits.standard).children.compactMap(\.label)
        #expect(Set(Self.bounds.map(\.name)) == Set(declared))
        #expect(Self.bounds.count == declared.count)
    }

    // MARK: Helpers

    /// The standard limits with one bound set to `value`.
    static func limits(_ bound: WritableKeyPath<Limits, Int>, _ value: Int) -> Limits {
        var limits = Limits.standard
        limits[keyPath: bound] = value
        return limits
    }

    /// The codes of the errors validating `project` with `limits` gives, each once.
    static func errors(_ project: TestProject, _ limits: Limits = .standard) -> [Diagnostic.Code] {
        let codes = project.diagnostics(limits: limits).filter { $0.severity == .error }.map(\.code)
        return Array(Set(codes)).sorted { $0.number < $1.number }
    }

    /// Expects `project`, which holds `count` of what `bound` counts, to be valid with the bound at `count` and
    /// refused with `code` at one less.
    static func expect(
        _ project: TestProject,
        holds count: Int,
        of bound: WritableKeyPath<Limits, Int>,
        refusedWith code: Diagnostic.Code
    ) {
        #expect(errors(project, limits(bound, count)) == [])
        #expect(errors(project, limits(bound, count - 1)) == [code])
    }

    /// The codes of the diagnostics `body` throws, or none when it doesn't.
    static func codes(_ body: () throws(LanguageError) -> Void) -> [Diagnostic.Code] {
        do {
            try body()
            return []
        } catch {
            return error.diagnostics.map(\.code)
        }
    }

    /// The home screen's body with a button whose tap runs `actions`.
    static func button(_ actions: String) -> String {
        #"{ "type": "Button", "props": { "title": { "string": "home.title" } }, "on": { "tap": [ \#(actions) ] } }"#
    }

    /// A backend for data files to use.
    static let backend = #""backends": { "api": { "baseURL": "https://api.example.com/v1/", "route": "direct" } }"#

    /// The minimal project with a data file of one endpoint, declared with `extra` members.
    static func endpoint(_ extra: String = "") -> TestProject {
        TestProject.minimal
            .manifest(adding: backend)
            .with("data/config.namus.json", #"{ "namus": "0.1", "kind": "data", "id": "config", "endpoints": { "read": { "backend": "api", "method": "GET", "path": ["read"], "response": "string"\#(extra) } } }"#)
    }

    /// The minimal project with a piece of app state holding `initial` text, declared with `extra` members.
    static func text(_ initial: String, _ extra: String = "") -> TestProject {
        TestProject.minimal.manifest(adding: #""state": { "note": { "type": "string", "initial": "\#(initial)"\#(extra) } }"#)
    }

    /// A content reader for plain types with `limits`.
    static func reader(_ limits: Limits) -> ContentReader {
        ContentReader(records: [:], enumerations: [:], imageHosts: [], limits: limits)
    }

    /// The value `json` holds as `type`, read with `limits`.
    static func read(_ json: JSONValue, as type: ValueType, _ limits: Limits) -> Value? {
        var reader = reader(limits)
        return reader.read(json, as: type)
    }

    /// Whether `source` parses with `limits`; the codes it's refused with otherwise.
    static func parse(_ source: String, _ limits: Limits) -> [Diagnostic.Code] {
        codes { () throws(LanguageError) in _ = try Formula(parsing: source, limits: limits) }
    }

}

// MARK: The bounds

extension LimitsBoundaryTests {
    static let bounds: [Bound] = files + definitions + formulas + state + actions + manifest + data + settings + content

    static let files: [Bound] = [
        Bound(name: "fileBytes") {
            let theme = Data(TestProject.theme.utf8)
            let read = { (limit: Int) in
                codes { () throws(LanguageError) in
                    _ = try DefinitionReader(limits: limits(\.fileBytes, limit)).read(theme, path: "themes/brand.namus.json")
                }
            }
            #expect(read(theme.count) == [])
            #expect(read(theme.count - 1) == [.fileTooLarge])
        },
        Bound(name: "projectBytes") {
            let project = TestProject.minimal
            let bytes = project.projectFiles.contents.values.reduce(0) { $0 + $1.count }
            expect(project, holds: bytes, of: \.projectBytes, refusedWith: .projectTooLarge)
        },
        Bound(name: "files") {
            let project = TestProject.minimal
            expect(project, holds: project.projectFiles.contents.count, of: \.files, refusedWith: .projectTooLarge)
        },
        Bound(name: "jsonDepth") {
            // The theme's brand colours are an object in the file's object: two deep.
            let theme = Data(TestProject.theme.utf8)
            let read = { (limit: Int) in
                codes { () throws(LanguageError) in
                    _ = try DefinitionReader(limits: limits(\.jsonDepth, limit)).read(theme, path: "themes/brand.namus.json")
                }
            }
            #expect(read(2) == [])
            #expect(read(1) == [.tooDeep])
        },
        Bound(name: "stringCatalogBytes") {
            let catalog = Data(TestProject.minimal.catalogText.utf8)
            let read = { (limit: Int) in
                StringCatalog.read(catalog, file: "Namus.xcstrings", limits: limits(\.stringCatalogBytes, limit))
            }
            #expect((try? read(catalog.count).get()) != nil)
            #expect(codes { () throws(LanguageError) in _ = try read(catalog.count - 1).get() } == [.fileTooLarge])
        }
    ]

    static let definitions: [Bound] = [
        Bound(name: "nodesPerScreen") {
            // A stack and its two spacers.
            let project = TestProject.minimal.home(body: #"{ "type": "VStack", "children": [ { "type": "Spacer" }, { "type": "Spacer" } ] }"#)
            expect(project, holds: 3, of: \.nodesPerScreen, refusedWith: .tooManyNodes)
        },
        Bound(name: "nodesPerApp") {
            let project = TestProject.minimal.home(body: #"{ "type": "VStack", "children": [ { "type": "Spacer" }, { "type": "Spacer" } ] }"#)
            expect(project, holds: 3, of: \.nodesPerApp, refusedWith: .tooManyNodes)
        },
        Bound(name: "children") {
            let project = TestProject.minimal.home(body: #"{ "type": "VStack", "children": [ { "type": "Spacer" }, { "type": "Spacer" } ] }"#)
            expect(project, holds: 2, of: \.children, refusedWith: .outOfRange)
        },
        Bound(name: "fragmentDepth") {
            expect(ValidatorGraphTests.nested(levels: 2), holds: 2, of: \.fragmentDepth, refusedWith: .fragmentTooDeep)
        },
        Bound(name: "screens") {
            expect(TestProject.minimal, holds: 1, of: \.screens, refusedWith: .tooManyNodes)
        },
        Bound(name: "literalLength") {
            // The grammar states the standard bound.
            let longest = Limits.standard.literalLength
            #expect(errors(text(String(repeating: "a", count: longest))) == [])
            // The manifest the state is in isn't read either.
            #expect(errors(text(String(repeating: "a", count: longest + 1))).contains(.outOfRange))
        }
    ]

    static let formulas: [Bound] = [
        Bound(name: "formulaLength") {
            #expect(parse("1 + 2", limits(\.formulaLength, 5)) == [])
            #expect(parse("1 + 2", limits(\.formulaLength, 4)) == [.formulaTooComplex])
        },
        Bound(name: "formulaNodes") {
            // The sum and its two numbers.
            #expect(parse("1 + 2", limits(\.formulaNodes, 3)) == [])
            #expect(parse("1 + 2", limits(\.formulaNodes, 2)) == [.formulaTooComplex])
        },
        Bound(name: "formulaDepth") {
            // The formula, then each negation inside it.
            #expect(parse("- - 1", limits(\.formulaDepth, 3)) == [])
            #expect(parse("- - 1", limits(\.formulaDepth, 2)) == [.formulaTooComplex])
        },
        Bound(name: "formulaSteps") {
            // The sum and its two numbers, evaluated.
            let evaluate = { (steps: Int) throws(LanguageError) -> Value in
                try FormulaEvaluator(limits: limits(\.formulaSteps, steps)).evaluate(Formula(parsing: "1 + 2"), in: EvaluationScope())
            }
            let sum = try evaluate(3)
            #expect(sum == .integer(3))
            #expect(throws: LanguageError.formulaUnavailable(.budgetExhausted)) { try evaluate(2) }
        }
    ]

    static let state: [Bound] = [
        Bound(name: "screenState") {
            let project = TestProject.minimal.home(
                extra: #""state": { "first": { "type": "integer", "initial": 0 }, "second": { "type": "integer", "initial": 0 } },"#,
                body: #"{ "type": "Spacer" }"#
            )
            expect(project, holds: 2, of: \.screenState, refusedWith: .outOfRange)
        },
        Bound(name: "appState") {
            let project = TestProject.minimal.manifest(
                adding: #""state": { "first": { "type": "integer", "initial": 0 }, "second": { "type": "integer", "initial": 0 } }"#
            )
            expect(project, holds: 2, of: \.appState, refusedWith: .outOfRange)
        },
        Bound(name: "stateStringLength") {
            // Text with no maxLength holds what the limits let state hold, as the app does at run time.
            expect(text("abc"), holds: 3, of: \.stateStringLength, refusedWith: .valueOutOfRange)
        },
        Bound(name: "declaredStringLength") {
            // The grammar states the standard bound.
            let longest = Limits.standard.declaredStringLength
            #expect(errors(text("", #", "maxLength": \#(longest)"#)) == [])
            #expect(errors(text("", #", "maxLength": \#(longest + 1)"#)).contains(.outOfRange))
        }
    ]

    static let actions: [Bound] = [
        Bound(name: "actionsPerList") {
            let project = TestProject.minimal.home(body: button(#"{ "do": "navigate.back" }, { "do": "navigate.back" }"#))
            expect(project, holds: 2, of: \.actionsPerList, refusedWith: .outOfRange)
        },
        Bound(name: "actionDepth") {
            // The tap's list, then the list its action runs next.
            let project = TestProject.minimal
                .manifest(adding: #""capabilities": ["note.check"]"#)
                .home(body: button(#"{ "do": "note.check", "with": { "text": { "=": "'groceries'" } }, "then": [ { "do": "navigate.back" } ] }"#))
            expect(project, holds: 2, of: \.actionDepth, refusedWith: .actionsTooDeep)
        }
    ]

    static let manifest: [Bound] = [
        Bound(name: "backends") {
            expect(TestProject.minimal.manifest(adding: backend), holds: 1, of: \.backends, refusedWith: .outOfRange)
        },
        Bound(name: "imageHosts") {
            let project = TestProject.minimal.manifest(adding: #""images": { "hosts": ["img.example.com"] }"#)
            expect(project, holds: 1, of: \.imageHosts, refusedWith: .outOfRange)
        },
        Bound(name: "links") {
            let project = TestProject.minimal.manifest(adding: #""links": { "help": { "url": "https://help.example.com/{topic}", "params": { "topic": "string" } } }"#)
            expect(project, holds: 1, of: \.links, refusedWith: .outOfRange)
        },
        Bound(name: "deepLinks") {
            let project = TestProject.minimal.manifest(adding: #""deepLinks": [ { "pattern": "app://home", "screen": "home" } ]"#)
            expect(project, holds: 1, of: \.deepLinks, refusedWith: .outOfRange)
        }
    ]

    static let data: [Bound] = [
        Bound(name: "endpoints") {
            expect(endpoint(), holds: 1, of: \.endpoints, refusedWith: .outOfRange)
        },
        Bound(name: "declaredResponseBytes") {
            // An endpoint declares at most the bound, and content is held to it whatever's declared.
            expect(endpoint(#", "maxResponseBytes": 2048"#), holds: 2_048, of: \.declaredResponseBytes, refusedWith: .outOfRange)
            let decode = { (limit: Int) throws in
                try ContentDecoder(app: TestProject.minimal.validate(limits: limits(\.declaredResponseBytes, limit)))
                    .decode(Data("[1]".utf8), as: .list(.integer), maximumBytes: 2_048)
            }
            let decoded = try decode(3)
            #expect(decoded == .list([.integer(1)]))
            #expect(throws: LanguageError.contentMismatch) { try decode(2) }
        },
        Bound(name: "responseBytes") {
            let decode = { (limit: Int) throws in
                try ContentDecoder(app: TestProject.minimal.validate(limits: limits(\.responseBytes, limit)))
                    .decode(Data("[1]".utf8), as: .list(.integer))
            }
            let decoded = try decode(3)
            #expect(decoded == .list([.integer(1)]))
            #expect(throws: LanguageError.contentMismatch) { try decode(2) }
        }
    ]

    static let settings: [Bound] = [
        Bound(name: "remoteSettingsBytes") {
            let suite = SettingsVerifierTests()
            let envelope = try suite.envelope(#"{"limit":15}"#)
            let verify = { (limit: Int) throws in
                try SettingsVerifier(app: suite.app(limits: limits(\.remoteSettingsBytes, limit)))
                    .verify(envelope, at: SettingsVerifierTests.now, lastSequence: nil)
            }
            #expect(try verify(envelope.count).values == ["limit": .integer(15)])
            #expect(throws: LanguageError.settingsRejected(.tooLarge)) { try verify(envelope.count - 1) }
        },
        Bound(name: "remoteSettingsKeys") {
            // The app declares three remote settings; a payload holds at most the bound, declared or not.
            let suite = SettingsVerifierTests()
            #expect(throws: LanguageError.self) { try suite.app(limits: limits(\.remoteSettingsKeys, 2)) }
            let verifier = try SettingsVerifier(app: suite.app(limits: limits(\.remoteSettingsKeys, 3)))
            let three = try suite.envelope(#"{"limit":15,"note":"hi","style":"bold"}"#)
            #expect(try verifier.verify(three, at: SettingsVerifierTests.now, lastSequence: nil).values.count == 3)
            let four = try suite.envelope(#"{"limit":15,"note":"hi","other":1,"style":"bold"}"#)
            #expect(throws: LanguageError.settingsRejected(.tooLarge)) {
                try verifier.verify(four, at: SettingsVerifierTests.now, lastSequence: nil)
            }
        },
        Bound(name: "remoteSettingsLifetime") {
            // The payload expires a day after it's checked.
            let suite = SettingsVerifierTests()
            let envelope = try suite.envelope(#"{"limit":15}"#)
            let verify = { (lifetime: Duration) throws in
                var limits = Limits.standard
                limits.remoteSettingsLifetime = lifetime
                return try SettingsVerifier(app: suite.app(limits: limits)).verify(envelope, at: SettingsVerifierTests.now, lastSequence: nil)
            }
            #expect(try verify(.seconds(86_400)).values == ["limit": .integer(15)])
            #expect(throws: LanguageError.settingsRejected(.expiresTooLate)) { try verify(.seconds(86_399)) }
        }
    ]

    static let content: [Bound] = [
        Bound(name: "itemsPerPage") {
            let items = JSONValue.array([.number(1), .number(2), .number(3)])
            #expect(read(items, as: .list(.integer), limits(\.itemsPerPage, 3)) == .list([.integer(1), .integer(2), .integer(3)]))
            #expect(read(items, as: .list(.integer), limits(\.itemsPerPage, 2)) == nil)
        },
        Bound(name: "itemsPerList") {
            // A list gathered from pages, given leave to hold as many items as it likes.
            let items = Value.list([.integer(1), .integer(2), .integer(3)])
            let gathered = { (limits: Limits) in
                var gatherer = reader(limits)
                return gatherer.read(items, as: .list(.integer), maximumItems: .max)
            }
            #expect(gathered(limits(\.itemsPerList, 3)) == items)
            #expect(gathered(limits(\.itemsPerList, 2)) == nil)
        },
        Bound(name: "contentStringLength") {
            #expect(read(.string("abc"), as: .string, limits(\.contentStringLength, 3)) == .string("abc"))
            #expect(read(.string("abc"), as: .string, limits(\.contentStringLength, 2)) == nil)
        },
        Bound(name: "contentIdentifierLength") {
            #expect(read(.string("abc"), as: .id, limits(\.contentIdentifierLength, 3)) == .string("abc"))
            #expect(read(.string("abc"), as: .id, limits(\.contentIdentifierLength, 2)) == nil)
        }
    ]
}

// swiftlint:enable line_length
