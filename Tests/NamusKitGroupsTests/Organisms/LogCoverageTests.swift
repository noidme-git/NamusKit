import Foundation
import NamusKitCore
@testable import NamusKitGroups
import NamusKitIdentity
import NamusKitTesting
import Testing

/// Every operation of the group store that changes a group, takes in a delivery, seals or opens a message, reads or
/// saves what it keeps, or fails writes to the log it's given: at the level docs/KITS.md sets, under "groups", and
/// never with a group's name, a message or an identifier in the clear.
///
/// Each test uses group names and messages the log must not show, and checks that no message shows them or any part of
/// a group's ID or a member's fingerprint. Only the store logs, so the tests sit with the organisms.
@Suite(.timeLimit(.minutes(1)))
struct LogCoverageTests {
    let sink = InMemoryLogSink()
    let redactor = Redactor(salt: Data(0..<32))
    let clock = TestClock()

    /// The log every logged store is given: every level, and the test's redactor.
    var log: Log {
        Log(category: "app", sink: sink, minimumLevel: .debug, redactor: redactor, now: { .distantPast })
    }

    /// The test's log, also passing each entry to `continuation` as it's written, for a test to wait for one that a
    /// task the store started writes later.
    func log(alsoTo continuation: AsyncStream<LogEntry>.Continuation) -> Log {
        let sinks: [any LogSink] = [sink, StreamingLogSink(continuation: continuation)]
        return Log(category: "app", sink: FanOutLogSink(sinks), minimumLevel: .debug, redactor: redactor, now: {
            .distantPast
        })
    }

    /// A device whose store writes to the test's log.
    func loggedDevice(limits: GroupStore.Limits = GroupStore.Limits()) -> Device {
        Device(clock: clock, limits: limits, log: log)
    }

    /// The token an identifier is written as.
    func token(_ identifier: some CustomStringConvertible) -> String {
        redactor.redact(identifier)
    }

    @Test func aStoreLogsTheGroupsItCreatesChangesAndRemoves() async throws {
        let ada = loggedDevice()
        let bob = Device(clock: clock)
        let cat = Device(clock: clock)
        let elsewhere = try await bob.store.create(named: "Hiking", members: []).state.id
        let updates = try await ada.store.updates()
        let created = try await ada.store.create(named: "Climbing", members: [bob.publicIdentity])
        let group = created.state.id
        _ = try await ada.store.apply(.rename("Bouldering"), to: group)
        _ = try await ada.store.apply(.add(cat.publicIdentity), to: group)
        let stranger = Identity().fingerprint
        await #expect(throws: GroupsError.memberNotFound) { try await ada.store.apply(.promote(stranger), to: group) }
        await #expect(throws: GroupsError.groupNotFound) { try await ada.store.changes(in: elsewhere) }
        try await ada.store.remove(group)
        try await ada.store.removeAll()

        let category = "groups"
        #expect(sink.entries.map(Written.init).filter { $0.level > .debug } == [
            Written(.info, category, "Rotated the key of group \(token(group)) to epoch 1"),
            Written(.info, category, "Created group \(token(group)) with 2 members"),
            Written(.info, category, "Changed group \(token(group)): rename"),
            Written(.info, category, "Rotated the key of group \(token(group)) to epoch 2"),
            Written(.info, category, "Changed group \(token(group)): add"),
            Written(
                .warning,
                category,
                "Couldn't change group \(token(group)), promote: GroupsError.memberNotFound"
            ),
            Written(
                .warning,
                category,
                "Couldn't list the changes in group \(token(elsewhere)): GroupsError.groupNotFound"
            ),
            Written(.info, category, "Removed group \(token(group))"),
            Written(.info, category, "Removed every group")
        ])
        expectEntry(.debug, category, "Started a stream of updates: 1 open")
        expectEntry(.debug, category, "Saved group \(token(group)), new: true")
        expectEntry(.debug, category, "Saved group \(token(group)), new: false")
        expectNothingPersonal()
        withExtendedLifetime(updates) {}
    }

    @Test func aStoreLogsTheStreamsOfUpdatesItEnds() async throws {
        let (written, writing) = AsyncStream.makeStream(of: LogEntry.self)
        let ada = Device(clock: clock, log: log(alsoTo: writing))
        // Dropped at once: the stream ends, and the store hears of it on a task of its own.
        _ = try await ada.store.updates()
        for await entry in written where entry.message.hasPrefix("Ended a stream") {
            break
        }

        #expect(sink.entries.map(Written.init) == [
            Written(.debug, "groups", "Started a stream of updates: 1 open"),
            Written(.debug, "groups", "Ended a stream of updates: 0 open")
        ])
        expectNothingPersonal()
    }

    @Test func aStoreLogsEveryCallItsStoresFail() async throws {
        let files = FaultInjectingFileStore()
        let secrets = FaultInjectingSecretStore()
        let store = GroupStore(identity: Identity(), files: files, secrets: secrets, log: log, now: clock.reading)
        let group = try await store.create(named: "Climbing", members: []).state.id
        // As while the device is locked: the directory of groups can't be listed, nor a key removed.
        files.fail([.contentsOfDirectory], with: CoreError.deviceLocked)
        await #expect(throws: CoreError.deviceLocked) { try await store.groups() }
        await #expect(throws: CoreError.deviceLocked) { try await store.unreadableGroups() }
        await #expect(throws: CoreError.deviceLocked) { try await store.updates() }
        await #expect(throws: CoreError.deviceLocked) { try await store.removeExpiredKeys() }
        files.stopFailing()
        secrets.fail([.remove], with: CoreError.deviceLocked)
        await #expect(throws: CoreError.deviceLocked) { try await store.remove(group) }
        await #expect(throws: CoreError.deviceLocked) { try await store.removeAll() }

        let category = "groups"
        let locked = "CoreError.deviceLocked"
        #expect(sink.entries.map(Written.init).filter { $0.level > .info } == [
            Written(.error, category, "Couldn't list the groups: \(locked)"),
            Written(.error, category, "Couldn't list the unreadable groups: \(locked)"),
            Written(.error, category, "Couldn't start a stream of updates: \(locked)"),
            Written(.error, category, "Couldn't remove the expired keys: \(locked)"),
            Written(.error, category, "Couldn't remove group \(token(group)): \(locked)"),
            Written(.error, category, "Couldn't remove every group: \(locked)")
        ])
        expectNothingPersonal()
    }

    @Test func aStoreLogsTheDeliveriesItTakesInAndTurnsAway() async throws {
        let ada = Device(clock: clock)
        let bob = loggedDevice()
        let cat = Device(clock: clock, log: log)
        let created = try await ada.store.create(named: "Climbing", members: [bob.publicIdentity])
        let group = created.state.id
        let invited = try await bob.store.receive(try delivery(in: created, for: bob).data)
        _ = try await bob.store.accept(try #require(invited.invitation))
        let added = try await ada.store.apply(.add(cat.publicIdentity), to: group)
        let renamed = try await ada.store.apply(.rename("Bouldering"), to: group)
        // The rename arrives before the addition it follows, so it waits for it.
        _ = try await bob.store.receive(try delivery(in: renamed, for: bob).data)
        _ = try await bob.store.receive(try delivery(in: added, for: bob).data)
        await #expect(throws: GroupsError.groupNotFound) {
            try await cat.store.receive(try delivery(in: renamed, for: cat).data)
        }
        await #expect(throws: GroupsError.self) { try await bob.store.receive(Data("not a delivery".utf8)) }

        let category = "groups"
        expectEntry(.info, category, "Received an invitation to group \(token(group))")
        expectEntry(.info, category, "Joined group \(token(group))")
        expectEntry(.info, category, "change(s) for group \(token(group)), 0 revoked")
        expectEntry(.debug, category, "Group \(token(group)) is missing changes: waiting for them")
        expectEntry(
            .warning,
            category,
            "Couldn't take in a delivery for group \(token(group)): GroupsError.groupNotFound"
        )
        expectEntry(.warning, category, "Turned away a delivery that didn't open: GroupsError.")
        expectNothingPersonal()
    }

    @Test func aStoreLogsTheHistoryItSendsAMember() async throws {
        let ada = loggedDevice()
        let bob = Device(clock: clock)
        let group = try await ada.store.create(named: "Climbing", members: [bob.publicIdentity]).state.id
        _ = try await ada.store.makeHistoryDelivery(of: group, to: bob.id)
        await #expect(throws: GroupsError.memberNotFound) {
            try await ada.store.makeHistoryDelivery(of: group, to: Identity().fingerprint)
        }

        expectEntry(.info, "groups", "Made a history delivery of group \(token(group)) for \(token(bob.id))")
        expectEntry(
            .warning,
            "groups",
            "Couldn't make a history delivery of group \(token(group)): GroupsError.memberNotFound"
        )
        expectNothingPersonal()
    }

    @Test func aStoreLogsTheMessagesItSealsOpensAndTurnsAway() async throws {
        let ada = loggedDevice()
        let bob = loggedDevice()
        let cat = Device(clock: clock, log: log)
        let created = try await ada.store.create(named: "Climbing", members: [bob.publicIdentity])
        let group = created.state.id
        try await deliverAll(created, to: [bob])
        let sealed = try await ada.store.seal(Data("Lunch plans".utf8), in: group)
        _ = try await bob.store.open(sealed)
        await #expect(throws: GroupsError.self) { try await bob.store.open(Data("not a message".utf8)) }
        await #expect(throws: GroupsError.groupNotFound) { try await cat.store.open(sealed) }
        await #expect(throws: GroupsError.groupNotFound) { try await cat.store.seal(Data("Lunch".utf8), in: group) }

        let category = "groups"
        expectEntry(.debug, category, "Sealed a message in group \(token(group)) at epoch 1")
        expectEntry(.debug, category, "Opened a message in group \(token(group)) at epoch 1")
        expectEntry(.warning, category, "Turned away a message that didn't parse: GroupsError.")
        let notFound = "GroupsError.groupNotFound"
        expectEntry(.warning, category, "Couldn't open a message in group \(token(group)): \(notFound)")
        expectEntry(.warning, category, "Couldn't seal a message in group \(token(group)): \(notFound)")
        expectNothingPersonal()
    }

    @Test func aStoreLogsTheKeysItSettlesAndRemoves() async throws {
        let limits = GroupStore.Limits(previousEpochLifetime: .seconds(10))
        let ada = loggedDevice(limits: limits)
        let group = try await ada.store.create(named: "Climbing", members: []).state.id
        _ = try await ada.store.apply(.rotateKey, to: group)
        clock.advance(by: 11)
        _ = try await ada.store.seal(Data("Lunch".utf8), in: group)
        _ = try await ada.store.apply(.rotateKey, to: group)
        clock.advance(by: 11)
        let unsaving = GroupStore(
            identity: ada.identity,
            files: ada.files,
            secrets: ada.secrets,
            limits: limits,
            log: log,
            now: clock.reading,
            removesExpiredKeysWhenReading: false
        )
        _ = try await unsaving.seal(Data("Lunch".utf8), in: group)
        try await unsaving.removeExpiredKeys()

        let category = "groups"
        expectEntry(.debug, category, "Saved the keys of group \(token(group)): 1 dropped")
        expectEntry(.debug, category, "Read group \(token(group)) from its file")
        expectEntry(.debug, category, "Left the settled keys of group \(token(group)) unsaved")
        expectEntry(.info, category, "Removed the expired keys of 1 group(s)")
        expectNothingPersonal()
    }

    @Test func aStoreLogsWhatItCantReadOrSave() async throws {
        let ada = Device(clock: clock)
        let group = try await ada.store.create(named: "Climbing", members: []).state.id
        let path = "groups/\(group.hexEncodedString())"
        let secretKey = "groups.\(group.hexEncodedString())"
        // Damaged as the storage tests damage them: neither the keys nor the history can be read.
        ada.secrets.save(Data(), to: secretKey)
        let reading = GroupStore(identity: ada.identity, files: ada.files, secrets: ada.secrets, log: log)
        #expect(try await reading.unreadableGroups() == [group])
        try ada.files.save(Data([1, 2, 3]), to: path)
        let damaged = GroupStore(identity: ada.identity, files: ada.files, secrets: ada.secrets, log: log)
        #expect(try await damaged.groups().isEmpty)
        await #expect(throws: GroupsError.malformedStoredData) { try await damaged.load(group) }
        await #expect(throws: GroupsError.malformedStoredData) { try await damaged.seal(Data("Lunch".utf8), in: group) }
        await #expect(throws: GroupsError.malformedStoredData) {
            try await damaged.admitsMessage(from: ada.id, in: group)
        }
        try await damaged.removeExpiredKeys()
        let locked = SwitchableSecretStore()
        locked.isAvailable = false
        let failing = GroupStore(identity: ada.identity, files: InMemoryFileStore(), secrets: locked, log: log)
        await #expect(throws: SwitchableSecretStore.Unavailable.self) {
            try await failing.create(named: "Climbing", members: [])
        }

        let category = "groups"
        expectEntry(.warning, category, "Group \(token(group)) has keys that can't be read")
        expectEntry(.warning, category, "Skipped group \(token(group)): its stored data can't be read")
        expectEntry(.error, category, "Couldn't load group \(token(group)): GroupsError.malformedStoredData")
        expectEntry(
            .warning,
            category,
            "Skipped group \(token(group)) for expired keys: its stored data can't be read"
        )
        expectEntry(
            .error,
            category,
            "Couldn't seal a message in group \(token(group)): GroupsError.malformedStoredData"
        )
        let unchecked = "Couldn't check a sender in group \(token(group)): GroupsError.malformedStoredData"
        expectEntry(.error, category, unchecked)
        expectEntry(.warning, category, "Took back the history of group")
        expectEntry(.error, category, "Couldn't create a group: SwitchableSecretStore.Unavailable")
        expectNothingPersonal()
    }

    // MARK: What doesn't log

    @Test("Every public type either logs under its category, or is listed as silent with its reason")
    func everyPublicTypeIsAccountedFor() throws {
        let declared = try PublicTypes.declared(inKit: "NamusKitGroups")
        let logging = Set(LogCoverage.categories.keys)
        let silent = Set(LogCoverage.silentTypes.keys)
        #expect(logging.isDisjoint(with: silent))
        #expect(declared == logging.union(silent))
        for (type, reason) in LogCoverage.silentTypes {
            #expect(reason.isEmpty == false, "\(type) has no reason")
        }
        for category in LogCoverage.categories.values {
            #expect(category.wholeMatch(of: /groups(\.[a-z]+(-[a-z]+)*)?/) != nil, "\(category)")
        }
    }
}

// MARK: - Helpers

extension LogCoverageTests {
    /// A sink that passes each entry on to a stream as it's written.
    struct StreamingLogSink: LogSink {
        let continuation: AsyncStream<LogEntry>.Continuation

        func record(_ entry: LogEntry) {
            continuation.yield(entry)
        }
    }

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

    /// Expects the test to have logged, every entry to be under the kit's category, and no message to show a group's
    /// name, a message, or a hex run as long as part of an ID.
    func expectNothingPersonal(sourceLocation: SourceLocation = #_sourceLocation) {
        let entries = sink.entries
        let personal = ["Climbing", "Bouldering", "Hiking", "Lunch"]
        #expect(entries.isEmpty == false, sourceLocation: sourceLocation)
        for entry in entries {
            #expect(entry.category == "groups", "\(entry.category)", sourceLocation: sourceLocation)
            // A redacted token holds six hex digits; an ID in the clear would show many more in a row.
            let hexRun = entry.message.firstMatch(of: /[0-9a-f]{8}/)
            #expect(hexRun == nil, "\(entry.message)", sourceLocation: sourceLocation)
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
        "GroupStore": "groups"
    ]

    /// The public types that don't log, and why.
    static let silentTypes: [String: String] = [
        "Change": "A value: a change the store reports, which it logs by its kind and group as it makes or takes it.",
        "Delivery": "A value: sealed bytes for the app to deliver, which the store logs as it makes them.",
        "GroupID": "A value: the store logs it redacted.",
        "GroupMessage": "A value whose content is personal: the store logs only its group and epoch.",
        "GroupState": "A value whose name is personal: the store logs only its ID, redacted, and its member count.",
        "GroupsError": "A value: the error this kit throws, which the store logs by its case.",
        "Member": "A value: the store logs members only as redacted fingerprints.",
        "Role": "A value: part of a change, which the store logs by its kind."
    ]
}
