import Foundation
import NamusKitChatUI
import NamusKitChatsUI
import NamusKitCore
import NamusKitNotifications
import Synchronization

/// A failure a test makes the service throw.
struct ScriptedFailure: Error, Equatable {}

/// An inbox's service that keeps conversations and their messages in memory, as an app's store would where the inbox
/// depends on it: the list the most recently active first, sent again after every change, read marks through a
/// message, and mutes on conversations and people that end by the test's clock. A test can fail any operation, hold
/// the first list, and count the calls made.
final class MemoryInboxService: InboxService {
    /// What the service does.
    enum Operation: Hashable, Sendable, CaseIterable {
        case loadSummaries, summaryUpdates, setArchived, mute, unmute, mutePerson, unmutePerson, loadMessages
        case loadQuoted, markRead, removeConversation
    }

    private struct Stored {
        var conversation: ConversationRecord
        /// When the conversation's own mute ends; nil while it has none.
        var muteEnd: Date?
        /// The conversation's messages, in history order.
        var messages: [MessageRecord] = []
        /// When it was last active, as a count of changes: a new conversation or message makes it the latest.
        var activity: Int
    }

    private struct State {
        var conversations: [ConversationRecord.ID: Stored] = [:]
        /// When each muted person's mute ends.
        var personMutes: [PersonID: Date] = [:]
        var activity = 0
        var failing: Set<Operation> = []
        var callCounts: [Operation: Int] = [:]
        var markedThrough: [MessageRecord.Key] = []
        var subscribers: [Int: AsyncStream<[ConversationRecord.Summary]>.Continuation] = [:]
        var nextSubscriber = 0

        var summaries: [ConversationRecord.Summary] {
            conversations.values.sorted { $0.activity > $1.activity }.map { stored in
                ConversationRecord.Summary(
                    conversation: stored.conversation,
                    lastMessage: stored.messages.last,
                    unreadCount: stored.messages.count { $0.direction == .incoming && !$0.isRead && !$0.isDeleted },
                    muteEnd: stored.muteEnd,
                    personMuteEnd: stored.conversation.kind == .direct
                        ? stored.conversation.person.flatMap { personMutes[$0] } : nil
                )
            }
        }
    }

    private let state = Mutex(State())
    /// The date mutes start at.
    private let now: @Sendable () -> Date
    /// Holds a call to ``Operation/loadSummaries`` while it's armed.
    let summariesGate = Gate()

    /// A service with nothing in it, whose mutes start at `now`.
    init(now: @escaping @Sendable () -> Date = { testStart }) {
        self.now = now
    }

    // MARK: What the app does elsewhere

    /// Saves a conversation: a new one becomes the latest, and one saved again keeps its place.
    func save(_ conversation: ConversationRecord) {
        change { state in
            if state.conversations[conversation.id] == nil {
                state.activity += 1
                state.conversations[conversation.id] = Stored(conversation: conversation, activity: state.activity)
            } else {
                state.conversations[conversation.id]?.conversation = conversation
            }
        }
    }

    /// Adds a message to its conversation, which becomes the latest.
    func add(_ message: MessageRecord) {
        change { state in
            let id = message.key.conversationID
            guard state.conversations[id] != nil else { return }
            state.activity += 1
            state.conversations[id]?.activity = state.activity
            state.conversations[id]?.messages.append(message)
            state.conversations[id]?.messages.sort { $0.historyDate < $1.historyDate }
        }
    }

    /// Mutes a conversation for `length`, as another screen does.
    func muteElsewhere(_ id: ConversationRecord.ID, for length: MuteLength = .always) {
        let end = end(of: length)
        change { $0.conversations[id]?.muteEnd = end }
    }

    /// Mutes a person for `length`, as their profile does.
    func muteElsewhere(_ person: PersonID, for length: MuteLength = .always) {
        let end = end(of: length)
        change { $0.personMutes[person] = end }
    }

    /// Removes a conversation, as another screen does.
    func remove(_ id: ConversationRecord.ID) {
        change { $0.conversations[id] = nil }
    }

    /// The conversation with `id`, as kept.
    func conversation(_ id: ConversationRecord.ID) -> ConversationRecord? {
        state.withLock { $0.conversations[id]?.conversation }
    }

    /// When the conversation's own mute ends; nil while it has none.
    func muteEnd(of id: ConversationRecord.ID) -> Date? {
        state.withLock { $0.conversations[id]?.muteEnd }
    }

    /// When the person's mute ends; nil while they have none.
    func muteEnd(of person: PersonID) -> Date? {
        state.withLock { $0.personMutes[person] }
    }

    /// How many messages from others in the conversation are unread.
    func unreadCount(in id: ConversationRecord.ID) -> Int {
        state.withLock { $0.summaries.first { $0.id == id }?.unreadCount ?? 0 }
    }

    /// The keys every read mark went through, in order.
    var markedThrough: [MessageRecord.Key] {
        state.withLock { $0.markedThrough }
    }

    // MARK: Scripting

    /// Makes every later call to `operations` throw ``ScriptedFailure``.
    func fail(_ operations: Set<Operation>) {
        state.withLock { $0.failing.formUnion(operations) }
    }

    /// Makes every operation work again.
    func stopFailing() {
        state.withLock { $0.failing.removeAll() }
    }

    /// How many times `operation` was called.
    func callCount(of operation: Operation) -> Int {
        state.withLock { $0.callCounts[operation, default: 0] }
    }

    // MARK: InboxService

    func loadSummaries() async throws -> [ConversationRecord.Summary] {
        try check(.loadSummaries)
        await summariesGate.pass()
        return state.withLock { $0.summaries }
    }

    func summaryUpdates() async -> AsyncStream<[ConversationRecord.Summary]> {
        _ = try? check(.summaryUpdates)
        let (stream, continuation) = AsyncStream.makeStream(of: [ConversationRecord.Summary].self)
        let (id, now) = state.withLock { state in
            state.nextSubscriber += 1
            state.subscribers[state.nextSubscriber] = continuation
            return (state.nextSubscriber, state.summaries)
        }
        continuation.onTermination = { [weak self] _ in
            self?.state.withLock { _ = $0.subscribers.removeValue(forKey: id) }
        }
        continuation.yield(now)
        return stream
    }

    func setArchived(_ isArchived: Bool, for id: ConversationRecord.ID) async throws {
        try check(.setArchived)
        change { $0.conversations[id]?.conversation.isArchived = isArchived }
    }

    func mute(_ id: ConversationRecord.ID, for length: MuteLength) async throws -> Date? {
        try check(.mute)
        muteElsewhere(id, for: length)
        return muteEnd(of: id)
    }

    func unmute(_ id: ConversationRecord.ID) async throws {
        try check(.unmute)
        change { $0.conversations[id]?.muteEnd = nil }
    }

    func mute(_ person: PersonID, for length: MuteLength) async throws -> Date? {
        try check(.mutePerson)
        muteElsewhere(person, for: length)
        return muteEnd(of: person)
    }

    func unmute(_ person: PersonID) async throws {
        try check(.unmutePerson)
        change { $0.personMutes[person] = nil }
    }

    func loadMessages(in id: ConversationRecord.ID, limit: Int) async throws -> [MessageRecord] {
        try check(.loadMessages)
        return state.withLock { Array(($0.conversations[id]?.messages ?? []).suffix(max(limit, 0))) }
    }

    func loadMessages(_ ids: [MessageRecord.ID], in id: ConversationRecord.ID) async throws -> [MessageRecord] {
        try check(.loadQuoted)
        let wanted = Set(ids)
        return state.withLock { ($0.conversations[id]?.messages ?? []).filter { wanted.contains($0.key.id) } }
    }

    func markRead(through key: MessageRecord.Key) async throws -> [MessageRecord] {
        try check(.markRead)
        var marked: [MessageRecord] = []
        change { state in
            state.markedThrough.append(key)
            guard var messages = state.conversations[key.conversationID]?.messages,
                  let last = messages.firstIndex(where: { $0.key == key })
            else { return }
            for index in messages.indices where index <= last
                && messages[index].direction == .incoming && !messages[index].isRead {
                messages[index].isRead = true
                marked.append(messages[index])
            }
            state.conversations[key.conversationID]?.messages = messages
        }
        return marked
    }

    func removeConversation(_ id: ConversationRecord.ID) async throws {
        try check(.removeConversation)
        remove(id)
    }

    // MARK: Helpers

    /// When a mute of `length` that starts now ends, as a `MuteList` says it: `Date.distantFuture` for one until
    /// unmuted, and nil for one of no time, which unmutes.
    private func end(of length: MuteLength) -> Date? {
        guard let duration = length.duration else { return .distantFuture }
        guard duration > .zero else { return nil }
        return now().addingTimeInterval(TimeInterval(duration.components.seconds))
    }

    private func check(_ operation: Operation) throws {
        let fails = state.withLock { state in
            state.callCounts[operation, default: 0] += 1
            return state.failing.contains(operation)
        }
        if fails {
            throw ScriptedFailure()
        }
    }

    /// Changes what's kept, and sends the list to everyone following it.
    private func change(_ apply: (inout State) -> Void) {
        let (subscribers, summaries) = state.withLock { state in
            apply(&state)
            return (Array(state.subscribers.values), state.summaries)
        }
        for subscriber in subscribers {
            subscriber.yield(summaries)
        }
    }
}
