import Foundation
import Security
import Testing
@testable import NamusKitCore

/// Every operation in this kit that reads or writes, changes state, makes a decision or fails writes to the log it's
/// given: at the level docs/KITS.md sets, under its type's category, with identifiers redacted and no personal text.
///
/// Each test hands the kit identifiers and text that start with "alice", and checks that no message shows them. The
/// tests drive the kit's services, so they sit with the organisms.
///
/// Not driven here, as no test can bring them about safely:
/// - ``DataWipe``'s warning for a journal note it can't encode: a list of strings always encodes.
/// - ``UserDefaultsKeyValueStore``'s error for removing every value in a process with no bundle identifier: a test
///   runner has one, and a test mustn't remove the runner's own defaults.
/// - ``DiskFileStore``'s debug line for a protection class set after the write: only for a class the write options
///   don't name, which the Mac doesn't apply.
struct LogCoverageTests {
    let sink = InMemoryLogSink()
    let redactor = Redactor(salt: testSalt)

    /// The log every type under test is given: every level, and the test's redactor.
    var log: Log {
        Log(category: "app", sink: sink, minimumLevel: .debug, redactor: redactor, now: { fixedDate })
    }

    // MARK: The data wipe

    @Test func aWipeLogsWhatItRunsAndHowEachStepEnds() async {
        let wipe = DataWipe(steps: [
            DataWipe.Step("alice-messages") {},
            DataWipe.Step("alice-photos", phase: .finish) { throw PlannedFailure(reason: "alice's photos") }
        ], journal: InMemoryKeyValueStore(), log: log)
        _ = await wipe.run()
        #expect(wipe.isPending)

        let category = "core.data-wipe"
        expectEntry(.info, category, "Wiping every step: 2")
        expectEntry(.debug, category, "Noted 2 unfinished steps")
        expectEntry(.debug, category, "Running step \(token("alice-messages")) in the erase phase")
        expectEntry(.debug, category, "Step \(token("alice-messages")) finished")
        expectEntry(.debug, category, "Running step \(token("alice-photos")) in the finish phase")
        expectEntry(.error, category, "Step \(token("alice-photos")) failed: PlannedFailure")
        expectEntry(.debug, category, "Noted 1 unfinished steps")
        expectEntry(.info, category, "Wipe ended: 1 steps finished, 1 failed")
        expectEntry(.debug, category, "Pending: true")
        expectNothingPersonal()
    }

    @Test func aWipeThatFinishesLogsRemovingItsNote() async {
        let wipe = DataWipe(steps: [DataWipe.Step("alice-messages") {}], journal: InMemoryKeyValueStore(), log: log)
        _ = await wipe.run()
        #expect(wipe.isPending == false)
        expectEntry(.debug, "core.data-wipe", "Removed the journal's note: no step is left")
        expectEntry(.info, "core.data-wipe", "Wipe ended: 1 steps finished, 0 failed")
        expectEntry(.debug, "core.data-wipe", "Pending: false")
        expectNothingPersonal()
    }

    @Test(.timeLimit(.minutes(1)))
    func aStepPastItsTimeLimitIsLoggedAsLeftBehind() async {
        let clock = ManualClock()
        let held = Gate()
        let wipe = DataWipe(
            steps: [DataWipe.Step("alice-calls", timeLimit: .seconds(2)) { await held.wait() }],
            journal: InMemoryKeyValueStore(),
            clock: clock,
            log: log
        )
        let running = Task { await wipe.run() }
        var sleeps = clock.sleeps.makeAsyncIterator()
        _ = await sleeps.next()
        clock.advance(by: .seconds(2))
        _ = await running.value
        await held.open()
        expectEntry(.error, "core.data-wipe", "Step \(token("alice-calls")) ran past its time limit of 2.0 seconds")
        expectNothingPersonal()
    }

    @Test(.timeLimit(.minutes(1)))
    func aTimeLimitedStepThatThrowsTimedOutItselfIsLoggedAsFailedNotLeftBehind() async throws {
        // The clock never moves, so only the step can end the wait: it returns by throwing Core's own timeout error.
        let wipe = DataWipe(
            steps: [DataWipe.Step("alice-calls", timeLimit: .seconds(2)) { throw CoreError.timedOut }],
            journal: InMemoryKeyValueStore(),
            clock: ManualClock(),
            log: log
        )
        let report = await wipe.run()
        let failure = try #require(report.failures.first)
        #expect(failure.stepID == "alice-calls")
        #expect(failure.error as? CoreError == .timedOut)

        expectEntry(.error, "core.data-wipe", "Step \(token("alice-calls")) failed: CoreError.timedOut")
        #expect(sink.entries.allSatisfy { $0.message.contains("left it behind") == false })
        expectNothingPersonal()
    }

    @Test func resumingLogsWhatTheJournalAsksFor() async throws {
        let category = "core.data-wipe"
        let steps = [DataWipe.Step("alice-messages") {}]

        _ = await DataWipe(steps: steps, journal: InMemoryKeyValueStore(), log: log).resume()
        expectEntry(.debug, category, "No wipe pending: nothing to resume")

        let listing = try JSONEncoder().encode(["alice-gone", "alice-messages"])
        _ = await DataWipe(steps: steps, journal: InMemoryKeyValueStore(["data-wipe.pending": listing]), log: log)
            .resume()
        expectEntry(.debug, category, "Dropped 1 steps the journal lists that this wipe no longer has")
        expectEntry(.info, category, "Resuming a wipe: 1 steps unfinished")

        let unreadable = InMemoryKeyValueStore(["data-wipe.pending": Data("alice".utf8)])
        _ = await DataWipe(steps: steps, journal: unreadable, log: log).resume()
        expectEntry(.notice, category, "The journal's note doesn't list its steps: resuming every step")
        expectNothingPersonal()
    }

    @Test func callsDuringAWipeLogWhetherTheyJoinItOrWaitForIt() async throws {
        let gate = Gate()
        let journal = InMemoryKeyValueStore(["data-wipe.pending": try JSONEncoder().encode(["alice-held"])])
        let wipe = DataWipe(steps: [DataWipe.Step("alice-held") { await gate.wait() }], journal: journal, log: log)
        // The step can't finish until the gate opens, so the resumed wipe is still under way for the later calls.
        let resumed = await wipe.start(everyStep: false)
        let joined = await wipe.start(everyStep: false)
        let everything = await wipe.start(everyStep: true)
        await gate.open()
        _ = await (resumed.value, joined.value, everything.value)
        expectEntry(.debug, "core.data-wipe", "Joined the wipe under way")
        expectEntry(.debug, "core.data-wipe", "Running every step once the resumed wipe under way ends")
        expectNothingPersonal()
    }

    // MARK: Files on disk

    @Test func aDiskFileStoreLogsWhatItReadsWritesAndRemoves() throws {
        let directory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = DiskFileStore(directory: directory, log: log)
        let path = "alice/diary.txt"
        try store.save(Data("alice".utf8), to: path)
        _ = try store.load(path)
        _ = try store.load("alice/missing.txt")
        _ = try store.contentsOfDirectory(at: "alice")
        _ = try store.contentsOfDirectory(at: "alice-missing")
        try store.remove(path)
        try store.remove(path)

        let category = "core.disk-files"
        expectEntry(.debug, category, "Saved 5 bytes to \(token(path))")
        expectEntry(.debug, category, "Loaded 5 bytes from \(token(path))")
        expectEntry(.debug, category, "No file at \(token("alice/missing.txt"))")
        expectEntry(.debug, category, "Listed 1 items in \(token("alice"))")
        expectEntry(.debug, category, "No directory at \(token("alice-missing"))")
        expectEntry(.debug, category, "Removed \(token(path))")
        expectEntry(.debug, category, "Nothing to remove at \(token(path))")
        expectNothingPersonal(also: [directory.path(percentEncoded: false)])
    }

    @Test func aDiskFileStoreLogsARejectedPathAsAWarningAndOtherFailuresAsErrors() throws {
        let directory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = DiskFileStore(directory: directory, log: log)
        #expect(throws: CoreError.invalidPath("/alice")) { try store.load("/alice") }
        #expect(throws: CoreError.invalidPath(".alice")) { try store.url(for: ".alice") }
        try store.save(Data(), to: "alice-file")
        #expect(throws: CoreError.pathConflict("alice-file/inside")) { try store.save(Data(), to: "alice-file/inside") }
        #expect(throws: CoreError.pathConflict("alice-file")) { try store.contentsOfDirectory(at: "alice-file") }
        #expect(throws: CoreError.invalidPath("alice//x")) { try store.remove("alice//x") }

        let category = "core.disk-files"
        expectEntry(.warning, category, "Couldn't load \(token("/alice")): CoreError.invalidPath")
        expectEntry(.warning, category, "Couldn't find the URL of \(token(".alice")): CoreError.invalidPath")
        expectEntry(.error, category, "Couldn't save \(token("alice-file/inside")): CoreError.pathConflict")
        expectEntry(.error, category, "Couldn't list \(token("alice-file")): CoreError.pathConflict")
        expectEntry(.warning, category, "Couldn't remove \(token("alice//x")): CoreError.invalidPath")
        expectNothingPersonal(also: [directory.path(percentEncoded: false)])
    }

    @Test func removingEverythingOnDiskLogsWhatItRemovedAndWhatItCouldNot() throws {
        let directory = temporaryDirectory()
        let store = DiskFileStore(directory: directory, log: log)
        try store.removeAll()
        try store.save(Data("alice".utf8), to: "alice-a.txt")
        try store.save(Data("alice".utf8), to: "alice-b.txt")
        let locked = try store.url(for: "alice-b.txt").path(percentEncoded: false)
        try FileManager.default.setAttributes([.immutable: true], ofItemAtPath: locked)
        defer {
            try? FileManager.default.setAttributes([.immutable: false], ofItemAtPath: locked)
            try? FileManager.default.removeItem(at: directory)
        }
        #expect(throws: CoreError.permissionDenied) { try store.removeAll() }
        try FileManager.default.setAttributes([.immutable: false], ofItemAtPath: locked)
        try store.removeAll()

        let category = "core.disk-files"
        expectEntry(.debug, category, "Nothing to remove: the store's directory isn't there")
        expectEntry(.error, category, "Couldn't remove 1 of 2 items, the first with CoreError.permissionDenied")
        expectEntry(.info, category, "Removed every item: 1")
        expectNothingPersonal(also: [directory.path(percentEncoded: false)])
    }

    @Test func removingEverythingFromADirectoryItCannotListIsAnError() throws {
        // A file where the store's directory should be can't be listed, and isn't missing either.
        let notADirectory = FileManager.default.temporaryDirectory
            .appending(path: "NamusKitCoreTests-\(UUID().uuidString)", directoryHint: .notDirectory)
        try Data("alice".utf8).write(to: notADirectory)
        defer { try? FileManager.default.removeItem(at: notADirectory) }
        let store = DiskFileStore(directory: notADirectory, log: log)
        #expect(throws: CoreError.self) { try store.removeAll() }

        expectEntry(.error, "core.disk-files", "Couldn't list the store's directory to remove everything")
        expectNothingPersonal(also: [notADirectory.path(percentEncoded: false)])
    }

    // MARK: The keychain

    @Test func aKeychainStoreLogsWhatItReadsSavesAndRemoves() throws {
        let keychain = FakeKeychain()
        let store = makeKeychainStore(keychain)
        let key = "alice-session"
        let secret = Data("alice-secret".utf8)
        try store.save(secret, to: key)
        try store.save(secret, to: key)
        _ = try store.load(key)
        try store.remove(key)
        _ = try store.load(key)
        try store.remove(key)
        keychain.letAnotherWriterAddFirst(Data("alice-other-secret".utf8))
        try store.save(secret, to: key)
        try store.removeAll()
        try store.removeAll()

        let category = "core.keychain"
        expectEntry(.debug, category, "No item under \(token(key)) to update: adding one")
        expectEntry(.debug, category, "Saved the secret under \(token(key))")
        expectEntry(.debug, category, "Loaded the secret under \(token(key))")
        expectEntry(.debug, category, "Removed the secret under \(token(key))")
        expectEntry(.debug, category, "No secret under \(token(key))")
        expectEntry(.debug, category, "No secret under \(token(key)) to remove")
        expectEntry(.warning, category, "Another writer added an item under \(token(key)) first: updating it instead")
        expectEntry(.info, category, "Removed every secret in the store")
        expectEntry(.info, category, "Removed every secret in the store: there were none")
        expectNothingPersonal()
    }

    @Test func aKeychainStoreLogsEachFailureAsAnError() throws {
        let keychain = FakeKeychain()
        let store = makeKeychainStore(keychain)
        let key = "alice-session"
        keychain.fail(.copyMatching, with: errSecInteractionNotAllowed)
        #expect(throws: CoreError.deviceLocked) { try store.load(key) }
        keychain.fail(.update, with: errSecDiskFull)
        #expect(throws: CoreError.outOfSpace) { try store.save(Data("alice-secret".utf8), to: key) }
        keychain.fail(.delete, with: errSecMissingEntitlement)
        #expect(throws: CoreError.missingEntitlement) { try store.remove(key) }
        keychain.fail(.delete, with: errSecParam)
        #expect(throws: CoreError.unexpected(domain: NSOSStatusErrorDomain, code: Int(errSecParam))) {
            try store.removeAll()
        }
        keychain.insert(Data("alice-secret".utf8), service: "com.example.alice", account: key)
        keychain.readSomethingOtherThanDataNext()
        #expect(throws: CoreError.self) { try store.load(key) }

        let category = "core.keychain"
        expectEntry(.error, category, "Couldn't load the secret under \(token(key)): CoreError.deviceLocked")
        expectEntry(.error, category, "Couldn't save the secret under \(token(key)): CoreError.outOfSpace")
        expectEntry(.error, category, "Couldn't remove the secret under \(token(key)): CoreError.missingEntitlement")
        expectEntry(
            .error,
            category,
            "Couldn't remove every secret in the store: CoreError.unexpected NSOSStatusErrorDomain \(errSecParam)"
        )
        expectEntry(.error, category, "The item under \(token(key)) holds something other than data")
        expectNothingPersonal()
    }

    // MARK: Settings

    @Test func aUserDefaultsStoreLogsWhatItReadsSavesAndRemoves() throws {
        let suiteName = "NamusKitCoreTests.alice.\(UUID().uuidString)"
        defer { UserDefaults(suiteName: suiteName)?.removePersistentDomain(forName: suiteName) }
        let store = try #require(UserDefaultsKeyValueStore(suiteName: suiteName, log: log))
        store.save(Data("alice".utf8), to: "alice-theme")
        _ = store.load("alice-theme")
        store.remove("alice-theme")
        _ = store.load("alice-theme")
        UserDefaults(suiteName: suiteName)?.set("alice", forKey: "alice-note")
        _ = store.load("alice-note")
        store.removeAll()
        #expect(UserDefaultsKeyValueStore(suiteName: "NSGlobalDomain", log: log) == nil)

        let category = "core.user-defaults"
        expectEntry(.debug, category, "Saved 5 bytes under \(token("alice-theme"))")
        expectEntry(.debug, category, "Loaded 5 bytes under \(token("alice-theme"))")
        expectEntry(.debug, category, "Removed any value under \(token("alice-theme"))")
        expectEntry(.debug, category, "Nothing under \(token("alice-theme"))")
        expectEntry(.warning, category, "The value under \(token("alice-note")) isn't data: reading it as none")
        expectEntry(.info, category, "Removed every value in the suite")
        expectEntry(.warning, category, "Rejected a suite name")
        expectNothingPersonal(also: [suiteName])
    }

    // MARK: The redactor's salt

    @Test func aRedactorLogsWhetherItFoundMadeOrCouldNotKeepItsSalt() throws {
        let store = InMemorySecretStore()
        let key = "alice-log-salt"
        _ = Redactor(keepingSaltIn: store, key: key, log: log)
        let salt = try #require(store.load(key))
        _ = Redactor(keepingSaltIn: store, key: key, log: log)
        store.save(Data(repeating: 1, count: 8), to: key)
        _ = Redactor(keepingSaltIn: store, key: key, log: log)
        _ = Redactor(keepingSaltIn: LockedSecretStore(), key: key, log: log)
        _ = Redactor(keepingSaltIn: FullSecretStore(), key: key, log: log)

        let category = "core.redactor"
        expectEntry(.notice, category, "Kept a new salt: tokens won't match those in logs written before it")
        expectEntry(.debug, category, "Hashing with the kept salt")
        expectEntry(.warning, category, "Replacing a kept salt shorter than 16 bytes")
        expectEntry(.warning, category, "Couldn't read the kept salt: CoreError.deviceLocked")
        expectEntry(.warning, category, "Couldn't keep the new salt: CoreError.outOfSpace")
        expectNothingPersonal(also: [salt.map { String(format: "%02x", $0) }.joined(), salt.base64EncodedString()])
    }
}

// MARK: - What doesn't log

extension LogCoverageTests {
    @Test("Every public type either logs under its category, or is listed as silent with its reason")
    func everyPublicTypeIsAccountedFor() throws {
        let declared = try PublicTypes.declared(inKit: "NamusKitCore")
        let logging = Set(LogCoverage.categories.keys)
        let silent = Set(LogCoverage.silentTypes.keys)
        #expect(logging.isDisjoint(with: silent))
        #expect(declared == logging.union(silent))
        for (type, reason) in LogCoverage.silentTypes {
            #expect(reason.isEmpty == false, "\(type) has no reason")
        }
        for category in LogCoverage.categories.values {
            #expect(category.wholeMatch(of: /core(\.[a-z]+(-[a-z]+)*)?/) != nil, "\(category)")
        }
    }
}

// MARK: - Helpers

extension LogCoverageTests {
    func token(_ identifier: String) -> String {
        redactor.redact(identifier)
    }

    func makeKeychainStore(_ keychain: FakeKeychain) -> KeychainSecretStore {
        KeychainSecretStore(
            service: "com.example.alice",
            accessGroup: nil,
            protection: .afterFirstUnlockThisDeviceOnly,
            keychain: keychain,
            log: log
        )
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

    /// Expects the test to have logged, every entry to be under one of the kit's categories, and no message to show
    /// the text the test handed the kit: anything with "alice" in it, or `texts`.
    func expectNothingPersonal(also texts: [String] = [], sourceLocation: SourceLocation = #_sourceLocation) {
        let entries = sink.entries
        #expect(entries.isEmpty == false, sourceLocation: sourceLocation)
        let categories = Set(LogCoverage.categories.values)
        for entry in entries {
            #expect(categories.contains(entry.category), "\(entry.category)", sourceLocation: sourceLocation)
            for text in ["alice"] + texts {
                #expect(entry.message.contains(text) == false, "\(entry.message)", sourceLocation: sourceLocation)
            }
        }
    }
}

/// What this kit's logging covers: the public types that log, by category, and those that don't, each with its reason.
/// Besides types, the kit's public API holds `jsonLines()` on sequences of entries: an encoder, which doesn't log.
enum LogCoverage {
    /// The public types that log, and the category each writes under.
    static let categories: [String: String] = [
        "DataWipe": "core.data-wipe",
        "DiskFileStore": "core.disk-files",
        "KeychainSecretStore": "core.keychain",
        "UserDefaultsKeyValueStore": "core.user-defaults",
        "Redactor": "core.redactor"
    ]

    /// The public types that don't log, and why.
    static let silentTypes: [String: String] = [
        "Log": "It's the log itself: what it writes is what others log.",
        "LogMessage": "A value: a message's text and the identifiers it redacts.",
        "LogLevel": "A value.",
        "LogEntry": "A value.",
        "LoggableError": "A protocol through which errors summarise themselves for a log.",
        "LogSink": "A protocol for sinks, which must not log: their entries would come back to them.",
        "FanOutLogSink": "A sink, which must not log: its entries would come back to it.",
        "InMemoryLogSink": "A sink, which must not log: its entries would come back to it.",
        "SystemLogSink": "A sink, which must not log: its entries would come back to it.",
        "CoreError": "A value: the error the stores throw, and log as they throw it.",
        "Registry": "A value built at start-up: the code that reads its entries logs what it does with them.",
        "Stopwatch": "A value that reads and waits on a clock: the code that measures or waits with it logs why.",
        "SecretStore": "A seam: the stores that implement it log.",
        "KeyValueStore": "A seam: the stores that implement it log.",
        "FileStore": "A seam: the stores that implement it log.",
        "InMemorySecretStore": "A stand-in for tests and previews, silent like the fakes in NamusKitTesting.",
        "InMemoryKeyValueStore": "A stand-in for tests and previews, silent like the fakes in NamusKitTesting.",
        "InMemoryFileStore": "A stand-in for tests and previews, silent like the fakes in NamusKitTesting."
    ]
}
