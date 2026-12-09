import Foundation
import NamusKitChatsUI
import NamusKitContacts
import NamusKitCore
import NamusKitGroups
import NamusKitIdentity
import NamusKitMessaging
import NamusKitSearch
import NamusKitSync
import NamusKitTesting
import Observation
import Synchronization

/// The stores an inbox reads, all in memory, on a clock the test moves by hand, and a log that keeps every entry.
@MainActor
struct World {
    let clock = ManualClock(startDate: testStart)
    let sink = InMemoryLogSink()
    let redactor = Redactor(salt: Data(0..<32))
    let files = InMemoryFileStore()
    let store: MessageStore
    let contacts: ContactStore
    let groups: GroupStore
    let index = SearchIndex(storage: .inMemory)

    init() throws {
        let clock = clock
        store = try MessageStore(location: .inMemory, now: { clock.date })
        contacts = ContactStore(identity: Cast.user, files: InMemoryFileStore(), now: { clock.date })
        groups = GroupStore(identity: Cast.user, files: InMemoryFileStore(), secrets: InMemorySecretStore())
    }

    /// A log at every level, with the test's redactor.
    var log: Log {
        Log(category: "test", sink: sink, minimumLevel: .debug, redactor: redactor, now: { .distantPast })
    }

    /// An inbox on the world's stores.
    func inbox(
        messenger: Messenger? = nil,
        withContacts: Bool = true,
        withGroups: Bool = true,
        withIndex: Bool = true,
        contacts: ContactStore? = nil,
        groups: GroupStore? = nil,
        files: (any FileStore)? = nil,
        policy: InboxPolicy = InboxPolicy(),
        preview: @escaping @Sendable (Message) -> MessagePreview = MessagePreview.init
    ) -> InboxModel {
        let clock = clock
        return InboxModel(
            store: store,
            messenger: messenger,
            contacts: withContacts ? contacts ?? self.contacts : nil,
            groups: withGroups ? groups ?? self.groups : nil,
            index: withIndex ? index : nil,
            files: files ?? self.files,
            policy: policy,
            clock: clock,
            preview: preview,
            log: log
        )
    }

    // MARK: Making conversations

    /// Saves the conversation with `person`.
    @discardableResult
    func direct(
        with person: PublicIdentity,
        isMuted: Bool = false,
        isArchived: Bool = false,
        isRequest: Bool = false
    ) async throws -> Conversation {
        let conversation = Conversation(with: person, isMuted: isMuted, isArchived: isArchived, isRequest: isRequest)
        try await store.save(conversation)
        return conversation
    }

    /// Saves a group's conversation under `key`.
    @discardableResult
    func group(_ key: String, with members: [PublicIdentity], title: String? = nil) async throws -> Conversation {
        let conversation = Conversation(group: key, participants: members, title: title)
        try await store.save(conversation)
        return conversation
    }

    /// Adds a message someone else wrote, `seconds` after the start.
    @discardableResult
    func receive(
        _ text: String,
        in conversation: Conversation,
        from author: PublicIdentity,
        at seconds: TimeInterval,
        id: String? = nil,
        replyingTo reply: Message.ID? = nil
    ) async throws -> Message {
        let message = Sample.incoming(text, in: conversation.id, from: author, at: seconds, id: id, replyingTo: reply)
        try await store.add(message)
        return message
    }

    /// Adds a message the person wrote, `seconds` after the start.
    @discardableResult
    func send(
        _ text: String,
        in conversation: Conversation,
        at seconds: TimeInterval,
        state: DeliveryState = .accepted,
        id: String? = nil
    ) async throws -> Message {
        let message = Sample.outgoing(
            text,
            in: conversation.id,
            to: conversation.participants,
            state: state,
            at: seconds,
            id: id
        )
        try await store.add(message)
        return message
    }

    /// Adds `person` to the contacts as `name`.
    func addContact(_ person: PublicIdentity, named name: String) async throws {
        try await contacts.save(Contact(publicIdentity: person, profile: Profile(name: name), dateAdded: testStart))
    }
}

/// An inbox started on two conversations, as tests set it up.
@MainActor
struct StartedInbox {
    let inbox: InboxModel
    let first: Conversation
    let second: Conversation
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
