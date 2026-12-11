import Foundation
import NamusKitWire
import Testing
@testable import NamusKitLanguage

// Each JSON fixture stays on its line, so a case reads as the file a person would write.
// swiftlint:disable line_length

/// Reading one file strictly: every byte untrusted, every object closed, every string clean.
///
/// These are class tests, as the format's rules require: each rule is tried with every member of its class of bad
/// input (every forbidden character at every position, an unknown key in every object of every example file), and
/// with the legitimate inputs beside them.
@Suite struct DefinitionReaderTests {
    let reader = DefinitionReader()
    let path = "screens/home.namus.json"

    /// The codes reading `text` gives; empty when it reads.
    func codes(_ text: String, path: String? = nil, reader: DefinitionReader? = nil) -> [Diagnostic.Code] {
        codes(Data(text.utf8), path: path, reader: reader)
    }

    func codes(_ data: Data, path: String? = nil, reader: DefinitionReader? = nil) -> [Diagnostic.Code] {
        do {
            _ = try (reader ?? self.reader).read(data, path: path ?? self.path)
            return []
        } catch {
            return error.diagnostics.map(\.code)
        }
    }

    let screen = TestProject.screen("home", body: #"{ "type": "Text", "props": { "text": { "verbatim": "ACME" } } }"#)

    @Test func aValidScreenReads() throws {
        guard case .screen(let screen) = try reader.read(Data(screen.utf8), path: path) else {
            Issue.record("Not read as a screen")
            return
        }
        #expect(screen.id == "home")
        #expect(screen.body.type == "Text")
    }

    // MARK: Strict JSON

    @Test(arguments: [
        ##"{ "namus": "0.1", "namus": "0.1", "kind": "theme", "id": "brand", "family": "solid", "brand": { "accent": "#1F7A6D" } }"##,
        ##"{ "namus": "0.1", "kind": "theme", "id": "brand", "family": "solid", "brand": { "accent": "#1F7A6D", "accent": "#000000" } }"##,
        #"{ "namus": "0.1", "kind": "screen", "id": "home", "body": { "type": "Text", "props": { "text": { "verbatim": "a" }, "text": { "verbatim": "b" } } } }"#,
        "{ \"namus\": \"0.1\", \"kind\": \"screen\", \"id\": \"home\", \"body\": { \"type\": \"Spacer\", \"props\": { \"caf\u{E9}\": 1, \"cafe\u{301}\": 2 } } }"
    ])
    func aRepeatedKeyAtAnyDepthIsRefused(text: String) {
        #expect(codes(text) == [.duplicateKey])
    }

    @Test(arguments: [
        "", "{", "[]x", "{ \"a\": 1, }", "{ 'a': 1 }", "{ \"a\": 01 }", "{ \"a\": NaN }", "\u{FEFF}{}",
        "{ \"a\": 1e400 }",
        "{ \"a\": 9007199254740993 }", "// comment\n{}"
    ])
    func textThatIsntStrictJSONIsRefused(text: String) {
        let found = codes(text)
        #expect(found == [.invalidJSON] || found == [.duplicateKey], "\(found)")
    }

    @Test func bytesThatArentUTF8AreRefused() {
        #expect(codes(Data([0x7B, 0x22, 0xFF, 0x22, 0x3A, 0x31, 0x7D])) == [.invalidJSON])
    }

    @Test func aFileOverTheLimitIsRefusedBeforeItsParsed() {
        let data = Data(repeating: UInt8(ascii: " "), count: Limits.standard.fileBytes + 1)
        #expect(codes(data) == [.fileTooLarge])
    }

    @Test(arguments: [49, 129, 5_000])
    func nestingPastTheLimitIsRefused(depth: Int) {
        let text = #"{ "namus": "0.1", "kind": "screen", "id": "home", "x": "# + String(repeating: "[", count: depth)
            + String(repeating: "]", count: depth) + "}"
        #expect(codes(text) == [.tooDeep])
    }

    // MARK: Clean text

    /// Every scalar no definition may hold.
    static let forbidden: [Unicode.Scalar] = (Array(0x00...0x1F) + Array(0x7F...0x9F) + [0x200E, 0x200F, 0x061C]
        + Array(0x202A...0x202E) + Array(0x2066...0x2069)).compactMap(Unicode.Scalar.init)

    /// A screen whose untranslated words are `text`, written through the canonical encoder so control characters
    /// arrive escaped, as valid JSON.
    func screenData(verbatim text: String) throws -> Data {
        let json = try JSONValue(parsing: Data(screen.utf8))
        guard case .object(var root) = json, case .object(var body) = root["body"],
            case .object(var props) = body["props"]
        else {
            throw NotAScreen()
        }
        props["text"] = .object(["verbatim": .string(text)])
        body["props"] = .object(props)
        root["body"] = .object(body)
        return try CanonicalJSONEncoder().encode(JSONValue.object(root))
    }

    @Test(arguments: forbidden)
    func everyForbiddenCharacterIsRefusedAtEveryPosition(scalar: Unicode.Scalar) throws {
        let word = "ACME"
        for position in 0...word.unicodeScalars.count {
            var scalars = Array(word.unicodeScalars)
            scalars.insert(scalar, at: position)
            var text = ""
            text.unicodeScalars.append(contentsOf: scalars)
            #expect(
                codes(try screenData(verbatim: text)) == [.forbiddenCharacter],
                "U+\(String(scalar.value, radix: 16)) at \(position)"
            )
        }
    }

    @Test func aForbiddenCharacterInAKeyIsRefused() {
        let text =
            "{ \"namus\": \"0.1\", \"kind\": \"screen\", \"id\": \"home\", \"body\": { \"type\": \"Spacer\" }, \"a\\u202Eb\": 1 }"
        #expect(codes(text) == [.forbiddenCharacter])
    }

    @Test(arguments: ["Hello, world", "नमस्ते", "مرحبا", "😀 emoji", "line\nbreak?"])
    func ordinaryTextReads(text: String) throws {
        let expected: [Diagnostic.Code] = text.contains("\n") ? [.forbiddenCharacter] : []
        #expect(codes(try screenData(verbatim: text)) == expected)
    }

    @Test(arguments: [
        "Bearer abc.def", "-----BEGIN PRIVATE KEY-----",
        "eyJhbGciOiJIUzI1NiJ9.eyJzdWIiOiIxMjM0NTY3ODkwIn0.dozjgNryP4J3jVmNHl0w5N_XgL0n3I9PlFUP0THsR8U",
        "sk_live_51HxQ2bEXAMPLEkey", "ghp_ABCDEFGHIJKLMNOPQRSTUVWXYZ012345", "AKIAIOSFODNN7EXAMPLE",
        "q8Zt3Lm9Vx2Rk7Pw4Ny6Bs1Hd5Jf0Gc8"
    ])
    func textThatLooksLikeASecretIsRefused(text: String) throws {
        #expect(codes(try screenData(verbatim: text)) == [.looksLikeSecret])
    }

    // MARK: Closed shapes

    @Test(arguments: ExampleProjects.names)
    func anUnknownKeyInAnyObjectOfAnExampleIsRefusedThere(name: String) throws {
        let files = try ExampleProjects.files(name)
        var checked = 0
        for path in files.paths where path.hasSuffix(".namus.json") || path == Lockfile.fileName {
            let document = try JSONValue(parsing: try #require(files.contents[path]))
            for (pointer, variant) in Self.variants(of: document, adding: "$zz") {
                let data = try CanonicalJSONEncoder().encode(variant)
                do {
                    _ = try reader.read(data, path: path)
                    Issue.record("\(path) read with an unknown key at \(pointer)")
                } catch {
                    // The refusal is about the object that gained the key, or something inside it.
                    let place = pointer.description
                    #expect(
                        error.diagnostics.contains { $0.pointer.description.hasPrefix(place) },
                        "\(path) \(place): \(error.diagnostics)"
                    )
                }
                checked += 1
            }
        }
        #expect(checked > 50)
    }

    /// The document with `key` added to each object in it, by the pointer to that object.
    static func variants(
        of value: JSONValue,
        adding key: String,
        at pointer: JSONPointer = .root
    ) -> [(JSONPointer, JSONValue)] {
        switch value {
        case .object(let members):
            var found: [(JSONPointer, JSONValue)] = []
            var added = members
            added[key] = .bool(true)
            found.append((pointer, .object(added)))
            for (name, member) in members {
                for (inner, variant) in variants(of: member, adding: key, at: pointer.appending(name)) {
                    var copy = members
                    copy[name] = variant
                    found.append((inner, .object(copy)))
                }
            }
            return found
        case .array(let elements):
            var found: [(JSONPointer, JSONValue)] = []
            for (index, element) in elements.enumerated() {
                for (inner, variant) in variants(of: element, adding: key, at: pointer.appending(index)) {
                    var copy = elements
                    copy[index] = variant
                    found.append((inner, .array(copy)))
                }
            }
            return found
        default:
            return []
        }
    }

    @Test func oneShapeIsntReadAsAnother() {
        // A formula where words go, words where a binding goes, a binding where a formula goes: each is refused.
        let mixed = #"{ "type": "Text", "props": { "text": { "=": "a", "string": "home.title" } } }"#
        #expect(codes(TestProject.screen("home", body: mixed)).isEmpty == false)
        let unknownEffect =
            #"{ "type": "Button", "on": { "tap": [ { "do": "state.set", "path": "screen.a", "value": 1, "with": {} } ] } }"#
        #expect(codes(TestProject.screen("home", body: unknownEffect)).contains(.unknownKey))
    }

    @Test(arguments: [
        #"{ "type": "Text", "props": { "text": { "unknown": 1 } } }"#,
        #"{ "type": "Text", "a11y": { "actions": [ { "name": { "unknown": 1 }, "do": [] } ] } }"#
    ])
    func aValueTheDecoderCantBuildRefusesTheFile(body: String) throws {
        // The decoder alone, past the shape check, stands for a grammar that lets through what it can't build.
        let json = try JSONValue(parsing: Data(TestProject.screen("home", body: body).utf8))
        var decoder = DefinitionDecoder(file: path, limits: Limits())
        #expect(decoder.decode(json, kind: "screen") == nil)
        #expect(decoder.diagnostics.map(\.code) == [.invalidFormat])
    }

    // MARK: Versions

    @Test func aNewerVersionIsRefusedByName() {
        #expect(
            codes(screen.replacingOccurrences(of: #""namus": "0.1""#, with: #""namus": "0.2""#)) == [
                .unsupportedVersion
            ]
        )
    }

    @Test func anOlderVersionWithNoMigrationIsRefused() {
        #expect(
            codes(screen.replacingOccurrences(of: #""namus": "0.1""#, with: #""namus": "0.0""#)) == [.unknownVersion]
        )
    }

    @Test func anOlderVersionIsMigratedStepByStep() {
        let migrator = Migrator(migrations: [
            Migration(from: FormatVersion(major: 0, minor: 0), to: .current) { document in
                guard case .object(var members) = document else { return document }
                members["title"] = members.removeValue(forKey: "heading")
                return .object(members)
            }
        ])
        let old = screen
            .replacingOccurrences(of: #""namus": "0.1""#, with: #""namus": "0.0""#)
            .replacingOccurrences(of: #""title""#, with: #""heading""#)
        #expect(codes(old, reader: DefinitionReader(migrator: migrator)).isEmpty)
    }

    // MARK: Fuzzing

    @Test(arguments: 0..<4)
    func mutatedFilesAreReadOrRefusedNeverTrusted(seed: UInt64) throws {
        var random = SplitMix64(seed: seed)
        let files = try ExampleProjects.files(ExampleProjects.names[Int(seed) % 2])
        for path in files.paths where path.hasSuffix(".namus.json") {
            let original = try #require(files.contents[path])
            for _ in 0..<100 {
                var bytes = [UInt8](original)
                switch random.next() % 4 {
                case 0: bytes[Int(random.next() % UInt64(bytes.count))] = UInt8(truncatingIfNeeded: random.next())
                case 1: bytes.removeSubrange(Int(random.next() % UInt64(bytes.count))...)
                case 2:
                    bytes.insert(
                        contentsOf: Array("\"\"{}[],:\\".utf8).shuffled(using: &random).prefix(3),
                        at: Int(random.next() % UInt64(bytes.count))
                    )
                default:
                    bytes.swapAt(Int(random.next() % UInt64(bytes.count)), Int(random.next() % UInt64(bytes.count)))
                }
                do {
                    _ = try reader.read(Data(bytes), path: path)
                } catch {
                    #expect(error.diagnostics.isEmpty == false)
                    #expect(error.diagnostics.allSatisfy { $0.file == path && $0.severity == .error })
                }
            }
        }
    }

    @Test(arguments: 0..<4)
    func generatedFormulasParseOrAreRefused(seed: UInt64) {
        var random = SplitMix64(seed: seed)
        let pieces = [
            "a", ".", "b", "(", ")", "[", "]", "0", "1.5", "'x'", "+", "-", "*", "/", "%", "!", "&&", "||", "??",
            "?", ":", "==", "<", ",", "count", "filter", "it", "null", " "
        ]
        for _ in 0..<2_000 {
            let length = Int(random.next() % 40) + 1
            let source = (0..<length).map { _ in pieces[Int(random.next() % UInt64(pieces.count))] }.joined()
            do {
                let formula = try Formula(parsing: source)
                _ = FormulaEvaluator().isTrue(formula, in: EvaluationScope())
            } catch {
                #expect(error.diagnostics.count == 1)
            }
        }
    }
}

/// The test screen didn't have the shape the test edits.
struct NotAScreen: Error {}

/// A small, seeded random generator, so a fuzzing run that finds a problem finds it again.
struct SplitMix64: RandomNumberGenerator {
    private var state: UInt64

    init(seed: UInt64) {
        state = seed &+ 0x9E37_79B9_7F4A_7C15
    }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var value = state
        value = (value ^ (value >> 30)) &* 0xBF58_476D_1CE4_E5B9
        value = (value ^ (value >> 27)) &* 0x94D0_49BB_1331_11EB
        return value ^ (value >> 31)
    }
}
// swiftlint:enable line_length
