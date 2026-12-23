import Foundation
import NamusKitChatUI
import NamusKitContacts
import NamusKitCore
import NamusKitIdentity
import NamusKitMessaging
import NamusKitSync
import Synchronization
import Testing

/// The date tests start at: a whole number of milliseconds, so dates survive the store exactly.
let startDate = Date(timeIntervalSince1970: 1_800_000_000)

/// A date `seconds` after ``startDate``.
func at(_ seconds: TimeInterval) -> Date {
    startDate.addingTimeInterval(seconds)
}

/// The people the tests meet: the person using the app, and others, each with keys of their own.
enum Cast {
    static let you = Identity()
    static let zebra = Identity()
    static let yak = Identity()
    static let xerus = Identity()

    /// `identity`'s person, as the screens name them.
    static func person(_ identity: Identity) -> PersonID {
        PersonID(identity.fingerprint)
    }
}

/// A date a test sets by hand, for the dates the stores, the messenger and the mutes read.
final class TestNow: Sendable {
    private let date: Mutex<Date>

    init(_ date: Date = startDate) {
        self.date = Mutex(date)
    }

    /// The date now.
    var now: Date {
        date.withLock { $0 }
    }

    /// Moves the date on by `seconds`.
    func advance(by seconds: TimeInterval) {
        date.withLock { $0.addTimeInterval(seconds) }
    }

    /// The closure the stores and the messenger take.
    var closure: @Sendable () -> Date {
        { self.now }
    }
}

/// A messenger and its store, in memory, whose outbox is never started, so what goes out stays queued.
struct Chats {
    let now = TestNow()
    let store: MessageStore
    let messenger: Messenger
    let offerKind: Message.Part.Kind

    init(
        groups: (any GroupMembership)? = nil,
        filing: ConversationFiling = .perPerson,
        offerKind: Message.Part.Kind = Message.Offer.defaultKind,
        log: Log = .disabled
    ) throws {
        let date = self.now.closure
        store = try MessageStore(location: .inMemory, now: date, log: log)
        let outbox = Outbox(transports: [], store: InMemoryFileStore(), now: date)
        messenger = Messenger(
            identity: Cast.you,
            store: store,
            outbox: outbox,
            groups: groups,
            filing: filing,
            offerKind: offerKind,
            now: date,
            log: log
        )
        self.offerKind = offerKind
    }

    /// The conversation with `identity`, about `subject` if one is given, as the messenger starts it.
    func conversation(with identity: Identity, about subject: String? = nil) async throws -> Conversation {
        try await messenger.conversation(
            with: identity.publicIdentity,
            about: subject.flatMap(Conversation.Subject.init(rawValue:))
        )
    }

    /// A message from `author` in `conversation` that the store takes in, sent `seconds` after the start.
    @discardableResult
    func receive(
        _ text: String,
        in conversation: Conversation.ID,
        from author: Identity,
        id: String,
        at seconds: TimeInterval,
        part: Message.Part? = nil,
        isRead: Bool = false
    ) async throws -> Message {
        let message = Message(
            id: try #require(Message.ID(rawValue: id)),
            conversationID: conversation,
            author: author.fingerprint,
            direction: author.fingerprint == Cast.you.fingerprint ? .outgoing : .incoming,
            sentDate: at(seconds),
            body: Message.Body(text: text, part: part),
            isRead: isRead
        )
        return try await store.add(message) ?? message
    }
}

/// A message record's identifier, for a test's literal.
func recordID(_ text: String) -> MessageRecord.ID {
    MessageRecord.ID(rawValue: text)!
}
