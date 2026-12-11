import CryptoKit
import Foundation
import NamusKitCore
import NamusKitTesting
import NamusKitWire
import Testing
@testable import NamusKitLanguage

// Each JSON fixture stays on its line, so a case reads as the file a person would write.
// swiftlint:disable line_length

/// Every operation of this kit that reads, checks, loads, refuses or drops writes to the log it's given: at the level
/// docs/KITS.md sets, under "language" and its parts, and never with what a document or content says.
///
/// The projects, content and settings below hold text a person could have written ("Asha", an email address, a
/// note), and each test checks that no message shows it. Reading, validating and loading happen in the organisms and
/// the template and page that drive them, so the tests sit with the organisms.
@Suite(.timeLimit(.minutes(1)))
struct LogCoverageTests {
    let sink = InMemoryLogSink()
    let redactor = Redactor(salt: Data(0..<32))

    /// The log every type is given: every level, and the test's redactor.
    var log: Log {
        Log(category: "app", sink: sink, minimumLevel: .debug, redactor: redactor, now: { .distantPast })
    }

    /// Text the messages must never show.
    let personal = ["Asha", "asha@example.com", "secret note", "Mug", "p-1042", "499"]

    /// A valid project whose words and content hold personal text.
    var project: TestProject {
        TestProject.minimal
            .adding(words: ["home.title": "Asha's secret note"])
            .home(body: #"{ "type": "Text", "props": { "text": { "verbatim": "asha@example.com" } } }"#)
    }

    // MARK: Reading

    @Test func theReaderLogsWhatItReadsMigratesAndRefuses() throws {
        let reader = DefinitionReader(log: log)
        _ = try reader.read(Data(TestProject.theme.utf8), path: "themes/brand.namus.json")
        let unknownKey = TestProject.theme.replacingOccurrences(of: #""family""#, with: #""Asha": 1, "family""#)
        #expect(throws: LanguageError.self) {
            try reader.read(Data(unknownKey.utf8), path: "themes/brand.namus.json")
        }
        let migrating = DefinitionReader(
            migrator: Migrator(migrations: [Migration(from: FormatVersion(major: 0, minor: 0), to: .current) { $0 }]),
            log: log
        )
        _ = try migrating.read(
            Data(TestProject.theme.replacingOccurrences(of: "0.1", with: "0.0").utf8),
            path: "themes/brand.namus.json"
        )

        #expect(
            sink.entries.map(Written.init) == [
                Written(.debug, "language.reader", "Read a theme file of \(TestProject.theme.utf8.count) bytes"),
                Written(
                    .warning,
                    "language.reader",
                    "Refused a file of \(unknownKey.utf8.count) bytes: LanguageError.invalid errors=1 first=N0106"
                ),
                Written(.notice, "language.reader", "Migrated a theme file from format 0.0 to 0.1"),
                Written(.debug, "language.reader", "Read a theme file of \(TestProject.theme.utf8.count) bytes")
            ]
        )
        expectNothingPersonal()
    }

    @Test func aVocabularyLogsWhatItCollectsAndRefuses() {
        var registry = TestVocabulary.registry()
        registry.add(RecordType("Asha", fields: []))
        _ = Vocabulary(registry: registry, log: log)
        expectEntry(.warning, "language.vocabulary", "Refused a registration: N0109 invalidFormat")
        expectEntry(.info, "language.vocabulary", "Collected a vocabulary of")
        expectNothingPersonal()
    }

    // MARK: Loading

    @Test func loadingLogsEachStepAndHowLongItTook() async throws {
        let clock = ManualClock()
        try await TemporaryBundle.with(project.lockedFiles) { bundle in
            let loader = AppLoader(vocabulary: TestVocabulary.standard, clock: clock, log: log)
            let app = try await loader.load(from: bundle)
            #expect(app.screens.count == 1)
        }
        expectEntry(.debug, "language.project", "Read a project of 5 file(s)")
        expectEntry(.info, "language.lock", "Checked 4 file(s) against the lock")
        expectEntry(.debug, "language.reader", "Read a screen file of")
        expectEntry(.info, "language.validator", "Validated an app of 1 screen(s) and 1 node(s), with 0 warning(s)")
        expectEntry(.notice, "language.loader", "Loaded an app of 1 screen(s) and 1 node(s) in 0.0 seconds")
        expectNothingPersonal()
    }

    @Test func loadingLogsWhyItRefusedAnApp() async throws {
        let invalid = project.home(body: #"{ "type": "Carousel", "props": { "title": { "verbatim": "Asha" } } }"#)
        await TemporaryBundle.expectRefusal(invalid.lockedFiles, log: log)
        expectEntry(
            .error,
            "language.validator",
            "Invalid: N0311 unknownComponent in screens/home.namus.json at /body/type"
        )
        expectEntry(.error, "language.validator", "Refused an app with 1 error(s) and 0 warning(s)")
        expectEntry(.error, "language.loader", "Couldn't load the app: LanguageError.invalid errors=1 first=N0311")
        expectNothingPersonal()
    }

    @Test func aReleaseBuildLogsThatItIgnoresTheDebugConfiguration() async throws {
        try await TemporaryBundle.with(project.lockedFiles) { bundle in
            let loader = AppLoader(
                vocabulary: TestVocabulary.standard, configuration: .debug, compiledAs: .release, clock: ManualClock(),
                log: log
            )
            _ = try await loader.load(from: bundle)
        }
        expectEntry(.notice, "language.loader", "Checking as a release build: a release build ignores the debug configuration")
        expectNothingPersonal()
    }

    @Test func loadingLogsAProjectTheLockRefuses() async throws {
        await TemporaryBundle.expectRefusal(project.projectFiles, log: log)
        expectEntry(.error, "language.lock", "Refused a project with no lock")
        var changed = project.lockedFiles
        changed.contents["screens/home.namus.json"]?.append(Data(" ".utf8))
        await TemporaryBundle.expectRefusal(changed, log: log)
        expectEntry(.error, "language.lock", "The lock refused the project: 1 problem(s), first N0207")
        expectNothingPersonal()
    }

    @Test func checkingAProjectLogsTheOutcomeAndTheLockItWrites() throws {
        try TemporaryBundle.withFolder(project.projectFiles) { folder in
            let check = ProjectCheck(vocabulary: TestVocabulary.standard, log: log)
            #expect(check.validate(projectAt: folder, checksLock: false).isValid)
            #expect(check.validate(projectAt: folder).isValid == false)
            _ = try check.lockfile(forProjectAt: folder)
        }
        expectEntry(.info, "language.check", "The project is valid, with 0 warning(s)")
        expectEntry(.notice, "language.check", "The project has 1 error(s) and 0 warning(s)")
        expectEntry(.info, "language.lock", "Wrote a lock for 4 file(s)")
        expectNothingPersonal()
    }

    @Test func aMissingFolderIsLogged() {
        let report = ProjectCheck(vocabulary: TestVocabulary.standard, log: log)
            .validate(projectAt: URL(filePath: "/nonexistent-\(UUID().uuidString)"))
        #expect(report.errors.map(\.code) == [.missingManifest])
        expectEntry(.error, "language.project", "Couldn't read a project: LanguageError.invalid errors=1 first=N0201")
    }

    // MARK: Content and settings

    @Test func decodingContentLogsWhatItRefusesAndDrops() throws {
        let app = try TestProject.minimal
            .with(
                "data/shop.namus.json",
                #"{ "namus": "0.1", "kind": "data", "id": "shop", "types": { "Item": { "id": "id", "title": "string" } } }"#
            )
            .validate()
        let decoder = ContentDecoder(app: app, log: log)
        _ = try decoder.decode(
            Data(#"[{"id":"p-1042","title":"Mug","owner":"Asha"},{"id":"x"}]"#.utf8),
            as: .list(.named("Item"))
        )
        _ = try? decoder.decode(Data(#"{"id":"p-1042","id":"p-1042"}"#.utf8), as: .named("Item"))
        _ = try? decoder.decode(Data(#"{"title":"Mug"}"#.utf8), as: .named("Item"))
        _ = try? decoder.decode(Data(repeating: 32, count: 2_000_000), as: .named("Item"))

        #expect(sink.entries.count == 5)
        expectEntry(.warning, "language.content", "Dropped 1 item(s) that didn't fit list<Item>")
        expectEntry(.debug, "language.content", "Dropped 1 field(s) no record declares")
        expectEntry(.warning, "language.content", "Refused content that isn't strict JSON: WireError.duplicateKey")
        expectEntry(.warning, "language.content", "Refused content that doesn't fit its declared type Item")
        expectEntry(.warning, "language.content", "Refused content of 2000000 bytes; at most 1048576 are allowed")
        expectNothingPersonal()
    }

    @Test func verifyingSettingsLogsWhatItAppliesDropsAndRefuses() throws {
        let tests = SettingsVerifierTests()
        let verifier = try SettingsVerifier(app: tests.app(), log: log)
        _ = try verifier.verify(tests.envelope(#"{"limit":15,"note":"Asha's secret note"}"#), at: SettingsVerifierTests.now, lastSequence: nil)
        _ = try? verifier.verify(Data("Asha".utf8), at: SettingsVerifierTests.now, lastSequence: nil)
        #expect(sink.entries.map(Written.init) == [
            Written(.warning, "language.settings", "Dropped 1 remote setting(s) outside their declaration"),
            Written(.notice, "language.settings", "Applied 1 remote setting(s)"),
            Written(.warning, "language.settings", "Refused remote settings: malformed")
        ])
        expectNothingPersonal()
    }

    // MARK: What doesn't log

    @Test("Every public type either logs under its category, or is listed as silent with its reason")
    func everyPublicTypeIsAccountedFor() throws {
        let declared = try PublicTypes.declared(inKit: "NamusKitLanguage")
        let logging = Set(LogCoverage.categories.keys)
        let silent = Set(LogCoverage.silentTypes.keys)
        #expect(logging.isDisjoint(with: silent))
        #expect(declared == logging.union(silent))
        for (type, reason) in LogCoverage.silentTypes {
            #expect(reason.isEmpty == false, "\(type) has no reason")
        }
        for category in LogCoverage.categories.values {
            #expect(category.wholeMatch(of: /language(\.[a-z]+(-[a-z]+)*)?/) != nil, "\(category)")
        }
    }
}

// MARK: - Helpers

extension LogCoverageTests {
    /// One entry as a test expects it.
    struct Written: Equatable, CustomStringConvertible {
        let level: LogLevel
        let category: String
        let message: String

        init(_ level: LogLevel, _ category: String, _ message: String) {
            self.level = level
            self.category = category
            self.message = message
        }

        init(_ entry: LogEntry) {
            self.init(entry.level, entry.category, entry.message)
        }

        var description: String {
            "\(level) \(category) \(message)"
        }
    }

    /// Expects an entry at `level` under `category` whose message holds `fragment`.
    func expectEntry(
        _ level: LogLevel,
        _ category: String,
        _ fragment: String,
        sourceLocation: SourceLocation = #_sourceLocation
    ) {
        let found = sink.entries.contains { entry in
            entry.level == level && entry.category == category && entry.message.contains(fragment)
        }
        #expect(
            found,
            "No \(String(describing: level)) entry under \(category) says \"\(fragment)\"",
            sourceLocation: sourceLocation
        )
    }

    /// Expects the test to have logged, every entry to be under the kit's categories, and no message to show the
    /// personal text the test used.
    func expectNothingPersonal(sourceLocation: SourceLocation = #_sourceLocation) {
        let entries = sink.entries
        #expect(entries.isEmpty == false, sourceLocation: sourceLocation)
        for entry in entries {
            #expect(entry.category.hasPrefix("language"), "\(entry.category)", sourceLocation: sourceLocation)
            for text in personal {
                #expect(entry.message.contains(text) == false, "\(entry.message)", sourceLocation: sourceLocation)
            }
        }
    }
}

/// What this kit's logging covers: the public types that log, by category, and those that don't, each with its reason.
enum LogCoverage {
    /// The public types that log, and the category each writes under.
    static let categories: [String: String] = [
        "AppLoader": "language.loader",
        "ContentDecoder": "language.content",
        "DefinitionReader": "language.reader",
        "Lockfile": "language.lock",
        "ProjectCheck": "language.check",
        "SettingsVerifier": "language.settings",
        "Vocabulary": "language.vocabulary"
    ]

    /// The public types that don't log, and why.
    static let silentTypes: [String: String] = [
        "Action": "A value read from a definition; the validator logs the codes of what's wrong with it.",
        "AppManifest": "A value read from a definition.",
        "ArgumentValue": "A value: a literal or a formula.",
        "BuildConfiguration": "A value naming a build's configuration.",
        "Capability": "A registration; its owning kit logs what it does when called.",
        "ComponentSchema": "A registration, logged by the vocabulary by count.",
        "ComponentType": "A name.",
        "ContentRules":
            "Pure checks of values written as text; the decoder and the runtimes that call them log what they refuse.",
        "DataDefinition": "A value read from a definition.",
        "DataProvider": "A registration; its owning kit logs what its feed reads.",
        "Definition": "A value: one file read, logged by the reader by kind and size.",
        "Diagnostic": "A value whose message may quote a document, so only its code is ever logged.",
        "EnumerationType": "A registration, logged by the vocabulary by count.",
        "EvaluationScope": "A value holding what a formula reads, which may be personal.",
        "FormatVersion": "A value.",
        "Formula": "A value parsed by pure code; the reader and validator log what's wrong with it by code.",
        "FormulaEvaluator":
            "Pure computation on values that may be personal; it throws a failure the caller decides on.",
        "FragmentDefinition": "A value read from a definition.",
        "Identifier": "A name.",
        "JSONPointer": "A value naming a place in a file.",
        "LanguageError": "The kit's error, logged by its case, counts and codes through LoggableError.",
        "Limits": "A value of bounds.",
        "LocalizedText": "A value: a string key and its arguments.",
        "NativeScreen": "A registration, logged by the vocabulary by count.",
        "Node": "A value read from a definition.",
        "ParameterDeclaration": "A value in a registration.",
        "PropertyValue": "A value read from a definition.",
        "QualifiedName": "A name.",
        "RecordType": "A registration or a declared type, logged by count.",
        "SchemaWriter": "Pure generation of the format's schemas from the grammar, with no input to log.",
        "ScreenDefinition": "A value read from a definition.",
        "SettingsDefinition": "A value read from a definition.",
        "StateDeclaration": "A value read from a definition.",
        "StatePath": "A name.",
        "StringKey": "A name.",
        "SystemPermission": "A value naming a permission.",
        "ThemeDefinition": "A value read from a definition.",
        "ValidatedApp": "A value the validator made, and logged by its counts.",
        "ValidationReport": "A value the project check returns, and logged by its counts.",
        "VerifiedSettings": "A value the settings verifier returns, and logged by its counts."
    ]
}

/// The public types a kit declares at the top level of its sources, read from the files, so a new type can't go
/// unaccounted for. Nested types belong to the type they're declared in; `indirect` enums (`Literal`, `Value`,
/// `ValueType`) are plain values.
enum PublicTypes {
    /// The names of the public types declared at the top level of `kit`'s Swift files.
    static func declared(inKit kit: String) throws -> Set<String> {
        let declaration = /^public (?:final )?(?:struct|enum|class|actor|protocol) (\w+)/.anchorsMatchLineEndings()
        let folder = ExampleProjects.root.appending(path: "Sources").appending(path: kit)
        var text = ""
        for path in try FileManager.default.subpathsOfDirectory(atPath: folder.path(percentEncoded: false)).sorted()
        where path.hasSuffix(".swift") {
            text += try String(contentsOf: folder.appending(path: path), encoding: .utf8) + "\n"
        }
        return Set(text.matches(of: declaration).map { String($0.output.1) })
    }
}
// swiftlint:enable line_length
