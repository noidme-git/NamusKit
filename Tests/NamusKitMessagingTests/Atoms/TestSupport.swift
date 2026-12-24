import Foundation
import NamusKitCore
import NamusKitIdentity
import NamusKitSync
import Synchronization
import Testing
@testable import NamusKitMessaging

/// The date tests start at: a whole number of milliseconds, so dates survive the store exactly.
let startDate = Date(timeIntervalSince1970: 1_800_000_000)

/// A date `seconds` after ``startDate``.
func at(_ seconds: TimeInterval) -> Date {
    startDate.addingTimeInterval(seconds)
}

/// A clock a test sets by hand, for the dates a messenger gives messages and receipts.
final class TestNow: Sendable {
    private let date: Mutex<Date>

    init(_ date: Date = startDate) {
        self.date = Mutex(date)
    }

    /// The date now.
    var now: Date {
        date.withLock { $0 }
    }

    /// Moves the clock on by `seconds`.
    func advance(by seconds: TimeInterval) {
        date.withLock { $0.addTimeInterval(seconds) }
    }

    /// The closure a messenger takes.
    var closure: @Sendable () -> Date {
        { self.now }
    }
}

/// A transport that accepts every item and hands each to the test through ``items``.
final class RecordingTransport: Outbox.Transport {
    let items: AsyncStream<Outbox.Item>
    private let continuation: AsyncStream<Outbox.Item>.Continuation

    init() {
        (items, continuation) = AsyncStream.makeStream(of: Outbox.Item.self)
    }

    func canCarry(_ item: Outbox.Item) async -> Bool {
        true
    }

    func send(_ item: Outbox.Item) async -> Outbox.SendOutcome {
        continuation.yield(item)
        return .accepted
    }
}

/// A transport that can never carry anything, so an outbox holds its items as queued.
struct UnreachableTransport: Outbox.Transport {
    func canCarry(_ item: Outbox.Item) async -> Bool {
        false
    }

    func send(_ item: Outbox.Item) async -> Outbox.SendOutcome {
        .unavailable
    }
}

/// Group membership a test sets by hand: each group's members, and who else it still admits, as a group admits
/// someone who left lately.
final class MemoryGroupMembership: GroupMembership {
    private struct State {
        var members: [String: [PublicIdentity]] = [:]
        var formerMembers: [String: Set<Fingerprint>] = [:]
        var observers: [UUID: AsyncStream<Set<String>>.Continuation] = [:]
    }

    private let state = Mutex(State())

    /// Sets the members of `group`, and who else it admits, and tells those following the groups.
    func set(_ members: [PublicIdentity], of group: String, admitting formerMembers: [Fingerprint] = []) {
        let observers = state.withLock { state in
            state.members[group] = members
            state.formerMembers[group] = Set(formerMembers)
            return Array(state.observers.values)
        }
        for observer in observers {
            observer.yield([group])
        }
    }

    func members(of group: String) async throws -> [PublicIdentity]? {
        state.withLock { $0.members[group] }
    }

    func admitsMessage(from sender: Fingerprint, in group: String) async throws -> Bool {
        state.withLock { state in
            guard let members = state.members[group] else { return false }
            return members.contains { $0.fingerprint == sender } || state.formerMembers[group]?.contains(sender) == true
        }
    }

    func updates() async throws -> AsyncStream<Set<String>> {
        let (stream, continuation) = AsyncStream.makeStream(of: Set<String>.self)
        let id = UUID()
        state.withLock { $0.observers[id] = continuation }
        continuation.onTermination = { [weak self] _ in
            self?.state.withLock { _ = $0.observers.removeValue(forKey: id) }
        }
        return stream
    }
}

/// One person in a test: their identity, store, outbox and messenger, and the membership of their groups.
struct Person {
    let identity: Identity
    let store: MessageStore
    let outbox: Outbox
    let messenger: Messenger
    /// The membership of the groups the messenger takes part in, unless it was made to take part in none.
    let groups: MemoryGroupMembership
    /// What the outbox sends, when it was made with ``isSending``; otherwise nothing ever comes.
    let sent: AsyncStream<Outbox.Item>

    var publicIdentity: PublicIdentity {
        identity.publicIdentity
    }

    var fingerprint: Fingerprint {
        identity.fingerprint
    }

    /// Makes this person a member of `group`, with `others`, as their membership holds it.
    func join(_ group: String, with others: [PublicIdentity], admitting formerMembers: [Fingerprint] = []) {
        groups.set([publicIdentity] + others, of: group, admitting: formerMembers)
    }

    /// A person with an in-memory store.
    ///
    /// - Parameters:
    ///   - isSending: Whether the outbox starts and sends every item through a transport that hands it to ``sent``.
    ///     Otherwise the outbox never starts, so its items stay queued and can be checked by ``Outbox/state(of:to:)``.
    ///   - followsOutbox: Whether the messenger starts following the outbox, and the groups' members. A test that
    ///     hands the messenger outbox updates itself doesn't, so the outbox's own updates can't race them.
    ///   - takesPartInGroups: Whether the messenger is made with ``groups``; true by default.
    ///   - filing: How the messenger files a person's messages; one conversation per person by default.
    ///   - offerKind: The kind the messenger reads offer steps as; the kit's own by default.
    ///   - receiptPolicy: The messenger's receipt policy.
    ///   - now: The messenger's and the store's clock.
    ///   - senderPolicy: The messenger's sender policy; everyone is accepted by default.
    static func make(
        isSending: Bool = false,
        followsOutbox: Bool = true,
        takesPartInGroups: Bool = true,
        filing: ConversationFiling = .perPerson,
        offerKind: Message.Part.Kind = Message.Offer.defaultKind,
        receiptPolicy: ReceiptPolicy = ReceiptPolicy(),
        now: TestNow = TestNow(),
        senderPolicy: @escaping @Sendable (PublicIdentity) async -> SenderDecision = { _ in .accept }
    ) async throws -> Person {
        let identity = Identity()
        let store = try MessageStore(location: .inMemory, now: now.closure)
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
            offerKind: offerKind,
            receiptPolicy: receiptPolicy,
            now: now.closure,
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

    /// Data `self` sealed to `recipient` that holds `event`, as a transport would deliver it.
    func seal(_ event: Event, to recipient: Person) throws -> Data {
        try event.sealed(from: identity, to: recipient.publicIdentity)
    }
}

extension MessageStore {
    /// How long the store's database waits for another connection's lock on its file, in milliseconds.
    func busyTimeoutMilliseconds() throws -> Int64? {
        try database.integer("PRAGMA busy_timeout")
    }

    /// How many removals the store remembers, to keep copies that arrive again out.
    func rememberedRemovalCount() throws -> Int64? {
        try database.integer("SELECT count(*) FROM removed_messages")
    }

    /// The names of the conversations table's columns, in order.
    func conversationColumns() throws -> [String] {
        try database.query("SELECT name FROM pragma_table_info('conversations') ORDER BY cid", []) { $0.text(0) ?? "" }
    }

    /// What the row of the conversation with `id` holds in its `participants` column.
    func storedParticipants(of id: Conversation.ID) throws -> Data? {
        try database.query("SELECT participants FROM conversations WHERE id = ?1", [.text(id.description)]) {
            $0.blob(0)
        }.first ?? nil
    }
}

extension Messenger {
    /// Hands the messenger an outbox update that moves message `id` to `state` for `destination`.
    func apply(_ state: DeliveryState, to id: Message.ID, for destination: String) async {
        await apply(Outbox.Update(id: id.rawValue, destination: destination, state: state))
    }
}

extension Message.ID {
    /// An identifier a test writes out, which must be a valid one.
    init(_ text: String) {
        self.init(rawValue: text)!
    }

    /// The key of the message with this ID that `author` wrote in the conversation with `conversationID`.
    func key(in conversationID: Conversation.ID, by author: Fingerprint) -> Message.Key {
        Message.Key(conversationID: conversationID, author: author, id: self)
    }
}

extension Conversation.Subject {
    /// A subject a test writes out, which must be a valid one.
    init(_ text: String) {
        self.init(rawValue: text)!
    }
}

extension Message.Offer.ID {
    /// An offer's ID a test writes out, which must be a valid one.
    init(_ text: String) {
        self.init(rawValue: text)!
    }
}

extension Message.Part {
    /// A part of an app's own kind a test sends, which the kit carries without reading: an offer of the app's, in
    /// `version` of its format, holding `payload`.
    static func offer(version: Int = 1, _ payload: UInt8...) -> Message.Part {
        Message.Part(kind: Message.Part.Kind(rawValue: "com.example.offer")!, version: version, payload: Data(payload))!
    }
}

extension AsyncStream.Iterator {
    /// The next element, which a test expects to come.
    mutating func expectNext(sourceLocation: SourceLocation = #_sourceLocation) async throws -> Element {
        try #require(await next(), "The stream ended", sourceLocation: sourceLocation)
    }
}

extension Event {
    /// A message event from a test.
    static func message(
        _ text: String,
        id: String = Message.ID().rawValue,
        group: String? = nil,
        date: Date = startDate,
        inReplyTo: Message.ID? = nil
    ) -> Event {
        Event(id: id, group: group, date: date, content: .message(Message.Body(text: text), inReplyTo: inReplyTo))
    }

    /// A change from a test: an edit, a deletion or a reaction.
    static func change(_ content: Content, group: String? = nil, date: Date = startDate) -> Event {
        Event(id: Message.ID().rawValue, group: group, date: date, content: content)
    }

    /// An event from a test that names what its conversation with one person is about.
    static func about(
        _ subject: Conversation.Subject,
        _ content: Content,
        id: String = Message.ID().rawValue,
        date: Date = startDate
    ) -> Event {
        Event(id: id, group: nil, subject: subject, date: date, content: content)
    }

    /// A receipt from a test.
    static func receipt(_ receipt: Outbox.Receipt, for ids: [Message.ID], date: Date = startDate) -> Event {
        Event(id: Message.ID().rawValue, group: nil, date: date, content: .receipt(receipt, ids: ids.map(\.rawValue)))
    }
}

/// Opens an outbox item `recipient` was sent, and decodes the event it holds.
func open(_ item: Outbox.Item, by recipient: Person) throws -> (event: Event, sender: PublicIdentity) {
    let opened = try Event.open(item.payload, by: recipient.identity)
    return (opened.event, opened.sender)
}

/// A message for the store tests.
func storedMessage(
    _ text: String,
    id: String = Message.ID().rawValue,
    in conversationID: Conversation.ID,
    author: Fingerprint,
    direction: Message.Direction = .incoming,
    sentAt seconds: TimeInterval = 0,
    isRead: Bool? = nil
) -> Message {
    Message(
        id: Message.ID(id),
        conversationID: conversationID,
        author: author,
        direction: direction,
        sentDate: at(seconds),
        body: Message.Body(text: text),
        isRead: isRead
    )
}
