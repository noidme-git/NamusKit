import Foundation
import NamusKitCore
import NamusKitSync

extension MessageStore {
    /// A change to what the store holds, for screens that follow it and for a search index that feeds from it.
    public enum Change: Sendable, Hashable {
        /// A conversation was added, or changed, such as its title, members or flags.
        case conversationSaved(Conversation)
        /// A conversation was removed, after its messages (reported first by ``messagesRemoved(_:from:)``).
        case conversationRemoved(Conversation.ID)
        /// Messages of one conversation were added, or changed: edited, deleted for everyone, reacted to, read, or
        /// moved on by a receipt. Each carries all it holds now; one deleted for everyone has an empty body.
        case messagesSaved([Message], in: Conversation.ID)
        /// Messages of one conversation were removed from the store, as by retention or by the person.
        case messagesRemoved([Message.ID], from: Conversation.ID)
        /// Everything was removed, as by a data wipe.
        case allRemoved

        /// The conversation the change is in; nil for ``allRemoved``.
        public var conversationID: Conversation.ID? {
            switch self {
            case .conversationSaved(let conversation): conversation.id
            case .conversationRemoved(let id): id
            case .messagesSaved(_, let id): id
            case .messagesRemoved(_, let id): id
            case .allRemoved: nil
            }
        }
    }

    // MARK: Streams

    /// A stream of every change from now on, in the order they happen: for a search index to feed from, or anything
    /// else that mirrors the store.
    ///
    /// An index that starts late reads what's there first: each conversation from
    /// ``loadSummaries(includingArchived:)``, page by page with ``loadMessages(in:sentSince:limit:)``. A stream ends
    /// when the task iterating it is cancelled, or when the store is released.
    public func updates() -> AsyncStream<Change> {
        subscribe(to: nil)
    }

    /// A stream of the changes to one conversation from now on: its messages saved and removed, the conversation
    /// saved, and its removal. ``Change/allRemoved`` comes too.
    public func updates(in conversationID: Conversation.ID) -> AsyncStream<Change> {
        subscribe(to: conversationID)
    }

    /// A stream of the list of conversations, as ``loadSummaries(includingArchived:)`` returns it: now, and again
    /// after changes.
    ///
    /// Changes made together, such as the messages one receipt moves on, bring one new list, made once the store has
    /// finished them; a reader that falls behind gets the latest list.
    ///
    /// - Parameter includingArchived: Whether to list archived conversations too; true by default.
    public func summaryUpdates(includingArchived: Bool = true) -> AsyncStream<[ConversationSummary]> {
        let (stream, continuation) = AsyncStream.makeStream(
            of: [ConversationSummary].self,
            bufferingPolicy: .bufferingNewest(1)
        )
        let id = nextSubscriberID()
        summarySubscribers[id] = SummarySubscriber(includingArchived: includingArchived, continuation: continuation)
        continuation.onTermination = { [weak self] _ in
            guard let self else { return }
            Task { await self.unsubscribe(id) }
        }
        do {
            continuation.yield(try loadSummaries(includingArchived: includingArchived))
        } catch {
            log.error("Couldn't list conversations: \(error)")
        }
        return stream
    }

    private func nextSubscriberID() -> Int {
        lastSubscriberID &+= 1
        return lastSubscriberID
    }

    private func subscribe(to conversationID: Conversation.ID?) -> AsyncStream<Change> {
        let (stream, continuation) = AsyncStream.makeStream(of: Change.self)
        let id = nextSubscriberID()
        changeSubscribers[id] = ChangeSubscriber(conversationID: conversationID, continuation: continuation)
        continuation.onTermination = { [weak self] _ in
            guard let self else { return }
            Task { await self.unsubscribe(id) }
        }
        return stream
    }

    private func unsubscribe(_ id: Int) {
        changeSubscribers[id] = nil
        summarySubscribers[id] = nil
    }

    /// Tells the subscribers about `changes`.
    func publish(_ changes: [Change]) {
        guard !changes.isEmpty else { return }
        for subscriber in changeSubscribers.values {
            for change in changes {
                guard let wanted = subscriber.conversationID else {
                    subscriber.continuation.yield(change)
                    continue
                }
                if change.conversationID == nil || change.conversationID == wanted {
                    subscriber.continuation.yield(change)
                }
            }
        }
        guard !summarySubscribers.isEmpty, !isSummaryRefreshScheduled else { return }
        // Made once the work under way is done, so a run of changes makes one list rather than one each.
        isSummaryRefreshScheduled = true
        Task { [weak self] in
            await self?.sendSummaries()
        }
    }

    /// Sends each summary stream the list of conversations as it is now.
    private func sendSummaries() {
        isSummaryRefreshScheduled = false
        var lists: [Bool: [ConversationSummary]] = [:]
        for subscriber in summarySubscribers.values {
            do {
                let list = try lists[subscriber.includingArchived]
                    ?? loadSummaries(includingArchived: subscriber.includingArchived)
                lists[subscriber.includingArchived] = list
                subscriber.continuation.yield(list)
            } catch {
                log.error("Couldn't list conversations: \(error)")
            }
        }
    }
}

/// A stream of changes, to one conversation or to all.
struct ChangeSubscriber {
    /// The conversation whose changes the stream wants, or nil for all.
    let conversationID: Conversation.ID?
    let continuation: AsyncStream<MessageStore.Change>.Continuation
}

/// A stream of the list of conversations.
struct SummarySubscriber {
    /// Whether the list holds archived conversations.
    let includingArchived: Bool
    let continuation: AsyncStream<[ConversationSummary]>.Continuation
}
