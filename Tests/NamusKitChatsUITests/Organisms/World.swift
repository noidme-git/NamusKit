import Foundation
import NamusKitChatUI
import NamusKitChatsUI
import NamusKitCore
import NamusKitCoreTesting
import NamusKitSearch
import NamusKitUI
import Observation
import Synchronization

/// What an inbox reads, all in memory, on a clock the test moves by hand, and a log that keeps every entry: a service,
/// a directory the app would keep, and a search index the app's indexer would feed.
@MainActor
final class World {
    let clock: ManualClock
    let sink = InMemoryLogSink()
    let redactor = Redactor(salt: Data(0..<32))
    let files = InMemoryFileStore()
    let store: MemoryInboxService
    let index = SearchIndex(storage: .inMemory)
    /// The app's directory: give the inbox this again after changing it.
    var directory = TestDirectory()

    init() {
        let clock = ManualClock(startDate: testStart)
        self.clock = clock
        store = MemoryInboxService(now: { clock.date })
    }

    /// A log at every level, with the test's redactor.
    var log: Log {
        Log(category: "test", sink: sink, minimumLevel: .debug, redactor: redactor, now: { .distantPast })
    }

    /// An inbox on the world's service and directory, with a search of its index unless another is given.
    func inbox(
        service: (any InboxService)? = nil,
        search: (any MessageSearch)? = nil,
        withIndex: Bool = true,
        files: (any FileStore)? = nil,
        policy: InboxPolicy = InboxPolicy(),
        preview: @escaping @Sendable (MessageRecord) -> MessagePreview = MessagePreview.init
    ) -> InboxModel {
        InboxModel(
            service: service ?? store,
            directory: directory,
            search: search ?? (withIndex ? IndexMessageSearch(index: index) : nil),
            files: files ?? self.files,
            policy: policy,
            clock: clock,
            now: { [clock] in clock.date },
            preview: preview,
            log: log
        )
    }

    // MARK: Making conversations

    /// Saves the conversation with `person`.
    @discardableResult
    func direct(
        with person: PersonID,
        about subject: ConversationRecord.Subject? = nil,
        isMuted: Bool = false,
        isArchived: Bool = false,
        isRequest: Bool = false
    ) -> ConversationRecord {
        let conversation = Sample.direct(with: person, about: subject, isArchived: isArchived, isRequest: isRequest)
        store.save(conversation)
        if isMuted {
            store.muteElsewhere(conversation.id)
        }
        return conversation
    }

    /// Saves a group's conversation under `key`, and puts the group in the directory with `members` and `name`.
    @discardableResult
    func group(
        _ key: String,
        with members: [PersonID],
        name: String? = nil,
        title: String? = nil
    ) -> ConversationRecord {
        let conversation = Sample.group(key, title: title)
        store.save(conversation)
        directory.groups[conversation.id] = InboxGroup(name: name, members: members)
        return conversation
    }

    /// Adds a message someone else wrote, `seconds` after the start, and indexes it.
    @discardableResult
    func receive(
        _ text: String,
        in conversation: ConversationRecord,
        from author: PersonID,
        at seconds: TimeInterval,
        id: String? = nil,
        replyingTo reply: MessageRecord.ID? = nil
    ) async throws -> MessageRecord {
        let message = Sample.incoming(text, in: conversation.id, from: author, at: seconds, id: id, replyingTo: reply)
        try await keep(message)
        return message
    }

    /// Adds a message the person wrote, `seconds` after the start, and indexes it.
    @discardableResult
    func send(
        _ text: String,
        in conversation: ConversationRecord,
        at seconds: TimeInterval,
        status: DeliveryStatus = .sent,
        id: String? = nil
    ) async throws -> MessageRecord {
        let message = Sample.outgoing(text, in: conversation.id, status: status, at: seconds, id: id)
        try await keep(message)
        return message
    }

    /// Adds `person` to the directory's contacts as `name`.
    func addContact(_ person: PersonID, named name: String) {
        directory.addContact(person, named: name)
    }

    /// Adds a message to the service, and its document to the index, as the app's indexer would.
    private func keep(_ message: MessageRecord) async throws {
        store.add(message)
        if let document = MessageDocument.document(for: message) {
            try await index.save(document)
        }
    }
}

/// An inbox started on two conversations, as tests set it up.
@MainActor
struct StartedInbox {
    let inbox: InboxModel
    let first: ConversationRecord
    let second: ConversationRecord
}

/// Waits until `condition` holds, without sleeping or polling: it reads the condition again each time an observable
/// value it reads changes. A suite's time limit ends a wait that never comes.
@MainActor
func waitUntil(_ condition: @escaping @MainActor () -> Bool) async {
    while true {
        let holds = await withCheckedContinuation { (continuation: CheckedContinuation<Bool, Never>) in
            let once = Once()
            let holds = withObservationTracking {
                condition()
            } onChange: {
                if once.take() {
                    continuation.resume(returning: false)
                }
            }
            if holds, once.take() {
                continuation.resume(returning: true)
            }
        }
        if holds {
            return
        }
    }
}

/// Lets one of two callers through.
private final class Once: Sendable {
    private let isTaken = Mutex(false)

    func take() -> Bool {
        isTaken.withLock { isTaken in
            defer { isTaken = true }
            return !isTaken
        }
    }
}
