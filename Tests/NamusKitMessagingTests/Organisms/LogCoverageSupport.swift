import Foundation
import NamusKitCore
import NamusKitIdentity
import NamusKitSync
import Testing
@testable import NamusKitMessaging

extension LogCoverageTests {
    /// A person whose store and messenger write to the test's log, with an in-memory store, as ``Person/make`` makes
    /// one.
    func loggedPerson(
        isSending: Bool = false,
        followsOutbox: Bool = false,
        takesPartInGroups: Bool = true,
        filing: ConversationFiling = .perPerson,
        receiptPolicy: ReceiptPolicy = ReceiptPolicy(),
        senderPolicy: @escaping @Sendable (PublicIdentity) async -> SenderDecision = { _ in .accept }
    ) async throws -> Person {
        let identity = Identity()
        let store = try MessageStore(location: .inMemory, now: now.closure, log: log)
        let transport = RecordingTransport()
        let outbox = Outbox(
            transports: isSending ? [transport] : [UnreachableTransport()],
            store: InMemoryFileStore(),
            now: now.closure
        )
        let groups = MemoryGroupMembership()
        let messenger = Messenger(
            identity: identity,
            store: store,
            outbox: outbox,
            groups: takesPartInGroups ? groups : nil,
            filing: filing,
            receiptPolicy: receiptPolicy,
            now: now.closure,
            log: log,
            senderPolicy: senderPolicy
        )
        if followsOutbox {
            await messenger.start()
        }
        if isSending {
            try await outbox.start()
        }
        return Person(
            identity: identity,
            store: store,
            outbox: outbox,
            messenger: messenger,
            groups: groups,
            sent: transport.items
        )
    }

    /// The token an identifier is written as.
    func token(_ identifier: some CustomStringConvertible) -> String {
        redactor.redact(identifier)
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
    /// text the test wrote, or a run of hex digits as long as part of an identifier or a fingerprint.
    func expectNothingPersonal(sourceLocation: SourceLocation = #_sourceLocation) {
        let entries = sink.entries
        #expect(entries.isEmpty == false, sourceLocation: sourceLocation)
        let categories = Set(LogCoverage.categories.values)
        for entry in entries {
            #expect(categories.contains(entry.category), "\(entry.category)", sourceLocation: sourceLocation)
            let isPersonal = entry.message.lowercased().contains("zebra") || entry.message.contains("🦓")
            #expect(isPersonal == false, "\(entry.message)", sourceLocation: sourceLocation)
            // A redacted token holds six hex digits; an identifier or a fingerprint in the clear shows more in a row,
            // with a letter among them, which a number, such as a count or a duration, never has.
            let showsIdentifier = entry.message.matches(of: /[0-9a-fA-F]{8,}/).contains { run in
                run.output.contains(where: \.isLetter)
            }
            #expect(showsIdentifier == false, "\(entry.message)", sourceLocation: sourceLocation)
        }
    }
}

/// Group membership that can't be read, as when the groups' own store is damaged.
struct UnreadableGroupMembership: GroupMembership {
    struct Unreadable: Error {}

    func members(of group: String) async throws -> [PublicIdentity]? {
        throw Unreadable()
    }

    func admitsMessage(from sender: Fingerprint, in group: String) async throws -> Bool {
        throw Unreadable()
    }

    func updates() async throws -> AsyncStream<Set<String>> {
        throw Unreadable()
    }
}

extension MessageStore {
    /// Drops the table of messages, so whatever reads or writes a message from then on fails, as it would in a
    /// damaged history.
    func dropMessagesTable() throws {
        try database.execute("DROP TABLE messages")
    }
}
