import CryptoKit
import Foundation
import NamusKitCore
@testable import NamusKitIdentity
import Testing
@testable import NamusKitContacts

/// Every operation of the contact store that changes state, decides, reads or saves its file, or fails writes to the
/// log it's given: at the level docs/KITS.md sets, under "contacts", and never with a name, a profile or an identity in
/// the clear.
///
/// Each test uses people with names the messages must not show, and checks that no message shows a name or any part of
/// an identity's fingerprint. Only the store logs, so the tests sit with the organisms.
@Suite(.timeLimit(.minutes(1)))
struct LogCoverageTests {
    let sink = InMemoryLogSink()
    let redactor = Redactor(salt: Data(0..<32))
    let clock = TestClock()
    let ada = Identity()
    let bob = Identity()
    let cat = Identity()
    let dan = Identity()

    /// The log every store is given: every level, and the test's redactor.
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

    /// A store for `identity`, which asks `blocked` whom its person blocks, logging to the test's log when `isLogged`.
    func store(
        _ identity: Identity,
        files: TestFileStore = TestFileStore(),
        limits: ContactStore.Limits = ContactStore.Limits(),
        blocked: BlockedPeople = BlockedPeople(),
        isLogged: Bool = true
    ) -> ContactStore {
        ContactStore(
            identity: identity,
            profile: Profile(name: "Anya Lal"),
            files: files,
            limits: limits,
            now: clock.reading,
            isBlocked: { blocked.contains($0) },
            log: isLogged ? log : .disabled
        )
    }

    /// The token an identity is written as.
    func token(_ identity: Identity) -> String {
        redactor.redact(identity.fingerprint)
    }

    @Test func aStoreLogsTheContactsItSavesChangesAndRemoves() async throws {
        let contacts = store(ada)
        let contact = Contact(publicIdentity: bob.publicIdentity, profile: Profile(name: "Bob"), dateAdded: clock.now)
        try await contacts.save(contact)
        try await contacts.save(contact)
        await #expect(throws: ContactsError.ownIdentity) {
            try await contacts.save(Contact(publicIdentity: ada.publicIdentity, dateAdded: clock.now))
        }
        try await contacts.update(bob.fingerprint) { $0.nickname = "Bobby" }
        await #expect(throws: ContactsError.notFound) { try await contacts.update(cat.fingerprint) { _ in } }
        try await contacts.remove(cat.fingerprint)
        try await contacts.remove(bob.fingerprint)
        await contacts.setProfile(Profile(name: "Anya Kaur"))
        let updates = try await contacts.updates()

        #expect(sink.entries.map(Written.init) == [
            Written(.debug, "contacts", "No contacts file yet: starting empty"),
            Written(.info, "contacts", "Saved the contact \(token(bob))"),
            Written(.debug, "contacts", "Saved nothing: nothing changed"),
            Written(.info, "contacts", "Saved the contact \(token(bob))"),
            Written(.warning, "contacts", "Didn't save a contact: it's your own identity"),
            Written(.info, "contacts", "Changed the contact \(token(bob))"),
            Written(.warning, "contacts", "Didn't change \(token(cat)): no such contact"),
            Written(.debug, "contacts", "Removed nothing: \(token(cat)) isn't a contact"),
            Written(.info, "contacts", "Removed the contact \(token(bob))"),
            Written(.notice, "contacts", "Changed the profile your requests and acceptances carry"),
            Written(.debug, "contacts", "Started a stream of updates: 1 open")
        ])
        expectNothingPersonal()
        withExtendedLifetime(updates) {}
    }

    @Test func aStoreLogsTheStreamsOfUpdatesItEnds() async throws {
        let (written, writing) = AsyncStream.makeStream(of: LogEntry.self)
        let watched = log(alsoTo: writing)
        let contacts = ContactStore(identity: ada, files: TestFileStore(), now: clock.reading, log: watched)
        // Dropped at once: the stream ends, and the store hears of it on a task of its own.
        _ = try await contacts.updates()
        for await entry in written where entry.message.hasPrefix("Ended a stream") {
            break
        }

        #expect(sink.entries.map(Written.init) == [
            Written(.debug, "contacts", "No contacts file yet: starting empty"),
            Written(.debug, "contacts", "Started a stream of updates: 1 open"),
            Written(.debug, "contacts", "Ended a stream of updates: 0 open")
        ])
        expectNothingPersonal()
    }

    @Test func aStoreLogsTheRequestItTakesBackWithAContact() async throws {
        let contacts = store(ada)
        try await contacts.save(Contact(publicIdentity: bob.publicIdentity, dateAdded: clock.now))
        // Asking a contact again makes a request, as when their acceptance of an earlier one never arrived.
        _ = try await contacts.makeRequest(to: bob.publicIdentity)
        try await contacts.remove(bob.fingerprint)

        let category = "contacts"
        #expect(sink.entries.map(Written.init).filter { $0.message.contains(token(bob)) } == [
            Written(.info, category, "Saved the contact \(token(bob))"),
            Written(.info, category, "Made a request to \(token(bob)), with an invite: false, in person: false"),
            Written(.debug, category, "Taking back the request to \(token(bob)) with the contact"),
            Written(.info, category, "Removed the contact \(token(bob))")
        ])
        expectNothingPersonal()
    }

    @Test func aStoreLogsAMessageItCantSeal() async throws {
        let contacts = store(ada)
        // A key of small order, which no public initialiser makes: sealing to it fails.
        let smallOrder = PublicAgreementKey(try Curve25519.KeyAgreement.PublicKey(rawRepresentation: Data(count: 32)))
        let unreachable = PublicIdentity(verifyingKey: dan.publicIdentity.verifyingKey, agreementKey: smallOrder)
        await #expect(throws: IdentityError.sealingFailed) { try await contacts.makeRequest(to: unreachable) }

        let id = redactor.redact(unreachable.fingerprint)
        #expect(sink.entries.map(Written.init).filter { $0.level > .info } == [
            Written(.error, "contacts", "Couldn't seal a message to \(id): IdentityError.sealingFailed")
        ])
        #expect(try await contacts.snapshot().requests.isEmpty)
        expectNothingPersonal()
    }

    @Test func aStoreLogsTheRequestsItMakesAnswersAndTakesBack() async throws {
        let contacts = store(ada)
        let bobs = store(bob, isLogged: false)
        let cats = store(cat, isLogged: false)

        let fromBob = try await bobs.makeRequest(to: ada.publicIdentity)
        _ = try await contacts.receive(fromBob.data)
        try await contacts.declineRequest(from: bob.fingerprint)
        _ = try await contacts.receive(fromBob.data)
        _ = try await contacts.receive(try await cats.makeRequest(to: ada.publicIdentity).data)
        _ = try await contacts.acceptRequest(from: cat.fingerprint)
        await #expect(throws: ContactsError.notFound) { try await contacts.acceptRequest(from: dan.fingerprint) }
        await #expect(throws: ContactsError.notFound) { try await contacts.declineRequest(from: dan.fingerprint) }
        await #expect(throws: ContactsError.notFound) { try await contacts.cancelRequest(to: dan.fingerprint) }
        _ = try await contacts.makeRequest(using: Invite(signedBy: dan, expirationDate: clock.now + 600))
        try await contacts.cancelRequest(to: dan.fingerprint)
        await #expect(throws: ContactsError.ownIdentity) { try await contacts.makeRequest(to: ada.publicIdentity) }

        let category = "contacts"
        #expect(sink.entries.map(Written.init).filter { $0.level > .debug || $0.message.hasPrefix("Ignored") } == [
            Written(.info, category, "Received a request from \(token(bob))"),
            Written(.info, category, "Declined the request from \(token(bob))"),
            Written(.debug, category, "Ignored a message from \(token(bob)): duplicate"),
            Written(.info, category, "Received a request from \(token(cat))"),
            Written(.info, category, "Accepted the request from \(token(cat)): they're a contact now"),
            Written(.warning, category, "Didn't accept a request from \(token(dan)): none is waiting"),
            Written(.warning, category, "Didn't decline a request from \(token(dan)): none is waiting"),
            Written(.warning, category, "Didn't take back a request to \(token(dan)): none is waiting"),
            Written(.info, category, "Made a request to \(token(dan)), with an invite: true, in person: false"),
            Written(.info, category, "Took back the request to \(token(dan))"),
            Written(.warning, category, "Didn't make a request: it's your own identity")
        ])
        expectNothingPersonal()
    }

    @Test func aStoreLogsTheContactsAMessageAdds() async throws {
        let contacts = store(ada)
        let bobs = store(bob, isLogged: false)
        let cats = store(cat, isLogged: false)
        let dans = store(dan, isLogged: false)

        // Bob accepts Ada's request; Cat asks again after Ada accepted, as her acceptance never arrived.
        _ = try await bobs.receive(try await contacts.makeRequest(to: bob.publicIdentity).data)
        _ = try await contacts.receive(try await bobs.acceptRequest(from: ada.fingerprint).reply.data)
        _ = try await contacts.receive(try await cats.makeRequest(to: ada.publicIdentity).data)
        _ = try await contacts.acceptRequest(from: cat.fingerprint)
        clock.advance(by: 1)
        _ = try await contacts.receive(try await cats.makeRequest(to: ada.publicIdentity).data)
        // Dan asked first, so asking him accepts his request.
        _ = try await contacts.receive(try await dans.makeRequest(to: ada.publicIdentity).data)
        _ = try await contacts.makeRequest(to: dan.publicIdentity)

        let category = "contacts"
        expectEntry(.info, category, "Made a request to \(token(bob)), with an invite: false, in person: false")
        expectEntry(.info, category, "Added \(token(bob)) as a contact, replying: false")
        expectEntry(.info, category, "Replied to \(token(cat)), a contact who asked again")
        expectEntry(
            .info,
            category,
            "Accepted the request from \(token(dan)) in place of asking: they're a contact now"
        )
        expectNothingPersonal()
    }

    @Test func aStoreLogsTheMessagesItRejects() async throws {
        let contacts = store(ada)
        let bobs = store(bob, isLogged: false)
        let toBob = try await bobs.makeRequest(to: cat.publicIdentity)
        let fromAda = try MessageContent
            .acceptance(of: UUID(), from: ada.publicIdentity, profile: Profile(), at: clock.now)
            .sealed(by: ada, to: ada.publicIdentity)

        await #expect(throws: ContactsError.self) { try await contacts.receive(Data("not a message".utf8)) }
        await #expect(throws: ContactsError.self) { try await contacts.receive(toBob.data) }
        await #expect(throws: ContactsError.ownIdentity) { try await contacts.receive(fromAda.data) }

        #expect(sink.entries.map(\.level) == [.warning, .warning, .warning])
        expectEntry(.warning, "contacts", "Rejected a message: ContactsError.")
        expectEntry(.warning, "contacts", "Rejected a message: you sent it")
        expectNothingPersonal()
    }

    @Test func aStoreLogsWhatItRefusesIgnoresAndEndsForThePeopleBlocked() async throws {
        let blocked = BlockedPeople([bob.fingerprint])
        let contacts = store(ada, blocked: blocked)
        await #expect(throws: ContactsError.blocked) { try await contacts.makeRequest(to: bob.publicIdentity) }
        _ = try await contacts.receive(try await store(bob, isLogged: false).makeRequest(to: ada.publicIdentity).data)
        _ = try await contacts.receive(try await store(cat, isLogged: false).makeRequest(to: ada.publicIdentity).data)
        blocked.block(cat.fingerprint)
        _ = try await contacts.snapshot()

        #expect(sink.entries.map(Written.init) == [
            Written(.debug, "contacts", "No contacts file yet: starting empty"),
            Written(.warning, "contacts", "Didn't make a request to \(token(bob)): you blocked them"),
            Written(.debug, "contacts", "Saved nothing: nothing changed"),
            Written(.debug, "contacts", "Ignored a message from \(token(bob)): blocked"),
            Written(.info, "contacts", "Received a request from \(token(cat))"),
            Written(.debug, "contacts", "Ended the requests with people you block")
        ])
        expectNothingPersonal()
    }

    @Test func aStoreLogsItsFileReadSavedRemovedAndFailing() async throws {
        let files = TestFileStore()
        let first = store(ada, files: files, limits: ContactStore.Limits(requestLifetime: .seconds(60)))
        _ = try await first.receive(try await store(bob, isLogged: false).makeRequest(to: ada.publicIdentity).data)
        let restarted = store(ada, files: files, limits: ContactStore.Limits(requestLifetime: .seconds(60)))
        _ = try await restarted.snapshot()
        clock.advance(by: 61)
        _ = try await restarted.snapshot()
        files.refusesWrites = true
        await #expect(throws: TestFileStore.Unavailable.self) {
            try await restarted.save(Contact(publicIdentity: bob.publicIdentity, dateAdded: clock.now))
        }
        await #expect(throws: TestFileStore.Unavailable.self) { try await restarted.removeAll() }
        files.refusesWrites = false
        try await restarted.removeAll()
        files.isLocked = true
        await #expect(throws: TestFileStore.Unavailable.self) { try await store(ada, files: files).snapshot() }
        files.isLocked = false
        // The format's version, then bytes that aren't its JSON.
        files["contacts"] = Data([1]) + Data("not contacts".utf8)
        await #expect(throws: ContactsError.malformedStoredData) { try await store(ada, files: files).snapshot() }

        let category = "contacts"
        #expect(sink.entries.map(Written.init).filter { $0.message.contains("file") || $0.level > .info } == [
            Written(.debug, category, "No contacts file yet: starting empty"),
            Written(.debug, category, "Read the contacts file: 0 contact(s), 1 request(s)"),
            Written(.error, category, "Couldn't save the contacts file: TestFileStore.Unavailable"),
            Written(.error, category, "Couldn't remove the contacts file: TestFileStore.Unavailable"),
            Written(.error, category, "Couldn't read the contacts file: TestFileStore.Unavailable"),
            Written(.error, category, "Couldn't decode the contacts file: ContactsError.malformedStoredData")
        ])
        expectEntry(.debug, category, "Ended expired requests, and forgot messages past their time")
        expectEntry(.info, category, "Removed every contact and request")
        expectNothingPersonal()
    }

    // MARK: What doesn't log

    @Test("Every public type either logs under its category, or is listed as silent with its reason")
    func everyPublicTypeIsAccountedFor() throws {
        let declared = try PublicTypes.declared(inKit: "NamusKitContacts")
        let logging = Set(LogCoverage.categories.keys)
        let silent = Set(LogCoverage.silentTypes.keys)
        #expect(logging.isDisjoint(with: silent))
        #expect(declared == logging.union(silent))
        for (type, reason) in LogCoverage.silentTypes {
            #expect(reason.isEmpty == false, "\(type) has no reason")
        }
        for category in LogCoverage.categories.values {
            #expect(category.wholeMatch(of: /contacts(\.[a-z]+(-[a-z]+)*)?/) != nil, "\(category)")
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

    /// Expects the test to have logged, every entry to be under the kit's category, and no message to show a name or
    /// any part of a fingerprint.
    func expectNothingPersonal(sourceLocation: SourceLocation = #_sourceLocation) {
        let entries = sink.entries
        let personal = ["Anya", "Bob", "Kaur", "Lal"]
            + [ada, bob, cat, dan].map { String($0.fingerprint.description.prefix(8)) }
        #expect(entries.isEmpty == false, sourceLocation: sourceLocation)
        for entry in entries {
            #expect(entry.category == "contacts", "\(entry.category)", sourceLocation: sourceLocation)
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
        "ContactStore": "contacts"
    ]

    /// The public types that don't log, and why.
    static let silentTypes: [String: String] = [
        "Contact": "A value whose names are personal: the store logs it by its redacted identity.",
        "ContactMessage": "A value: sealed bytes for the app to deliver, which the store logs as it makes them.",
        "ContactRequest": "A value: the store logs each request by its redacted sender.",
        "ContactsError": "A value: the error this kit throws, which the store logs by its case.",
        "Invite": "Pure value code: signing and checking an invite, which the store logs when a request uses one.",
        "InviteLinkFormat": "A codec: pure encoding of an invite into a link, logged by the app that shares it.",
        "PersonName": "A policy whose names are personal: pure value code, never logged.",
        "Profile": "A value whose name is personal: never logged.",
        "QRCode": "Pure value code: drawing a code from bytes, which its caller logs.",
        "SafetyNumber": "Pure value code: the maths of a number two people compare."
    ]
}
