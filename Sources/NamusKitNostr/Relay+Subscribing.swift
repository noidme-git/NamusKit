import Foundation
import NamusKitRealtime

extension Relay {
    /// Subscribes to the events that match any of `filters`: those the relay has stored, then new ones as they come.
    ///
    /// The subscription lasts while it's iterated, and across reconnects: each new socket subscribes again.
    /// Subscribing again with the same ID replaces the subscription, and ends the old sequence.
    ///
    /// - Parameters:
    ///   - filters: Which events to deliver: those matching any of them.
    ///   - id: The subscription's ID, at most 64 characters; a random one by default.
    /// - Throws: ``NostrError/invalidSubscriptionID`` for an empty or overlong ID.
    public func subscribe(to filters: [Filter], id: String? = nil) throws(NostrError) -> Subscription {
        let id = id ?? SubscriptionID.random()
        try SubscriptionID.validate(id)
        channels.removeValue(forKey: id)?.continuation.finish()
        lastToken += 1
        let token = lastToken
        let (updates, continuation) = AsyncStream.makeStream(of: SubscriptionUpdate.self)
        continuation.onTermination = { [weak self] termination in
            guard case .cancelled = termination else { return }
            Task { await self?.endSubscription(id, token: token) }
        }
        channels[id] = SubscriptionChannel(
            token: token,
            filters: filters,
            continuation: continuation,
            seen: RecentEventIDs(capacity: configuration.deduplicationCapacity)
        )
        session.addRequest(id, filters: filters)
        sendControl(.request(subscriptionID: id, filters: filters))
        return Subscription(id: id, updates: updates)
    }

    /// Closes a subscription on the relay, and ends its sequence. Does nothing for one already closed.
    public func unsubscribe(_ subscription: Subscription) {
        guard let channel = channels[subscription.id] else { return }
        endSubscription(subscription.id, token: channel.token)
    }

    func endSubscription(_ id: String, token: UInt64) {
        guard let channel = channels[id], channel.token == token else { return }
        channels[id] = nil
        session.removeRequest(id)
        channel.continuation.finish()
        sendControl(.close(subscriptionID: id))
    }

    /// Sends a message in order with the other control messages, when a socket is open or opening. Otherwise the
    /// next socket is set up from the session, so there's nothing to send now.
    func sendControl(_ message: ClientMessage) {
        switch connection.state {
        case .open, .connecting:
            controlContinuation.yield(message)
        case .closed, .waitingToRetry, .waitingForNetwork:
            break
        }
    }

    func receive(_ message: SocketMessage) {
        let parsed: RelayMessage
        do throws(NostrError) {
            parsed = try RelayMessage(parsing: message.text ?? "")
        } catch .unsupportedMessage {
            return
        } catch {
            log.warning("Dropped a message from \(redacted: url.absoluteString): \(error)")
            return
        }
        switch parsed {
        case .event(let id, let event):
            deliver(event, to: id)
        case .eventResult(let eventID, let isAccepted, let reason):
            answer(eventID, isAccepted: isAccepted, reason: reason)
        case .endOfStoredEvents(let id):
            guard var channel = channels[id], !channel.hasReachedEnd else { return }
            channel.hasReachedEnd = true
            channels[id] = channel
            channel.continuation.yield(.endOfStoredEvents)
        case .closed(let id, let reason):
            close(id, reason: reason)
        case .notice(let text):
            noticeContinuation.yield(text)
        case .authenticationChallenge(let challenge):
            answerChallenge(challenge)
        }
    }

    func deliver(_ event: Event, to id: String) {
        guard var channel = channels[id] else { return }
        guard channel.filters.contains(where: { $0.matches(event) }) else {
            log.notice("Dropped an event from \(redacted: url.absoluteString) that its filters don't match")
            return
        }
        guard channel.seen.insert(event.id) else { return }
        channels[id] = channel
        channel.continuation.yield(.event(event, relay: url))
    }

    func close(_ id: String, reason: RelayReason) {
        guard var channel = channels[id] else { return }
        if reason.code == .authenticationRequired, waitsForAuthentication {
            channel.authenticationRefusal = reason
            channels[id] = channel
            return
        }
        log.notice("A subscription on \(redacted: url.absoluteString) closed: \(public: reason)")
        channels[id] = nil
        session.removeRequest(id)
        channel.continuation.yield(.closed(reason, relay: url))
        channel.continuation.finish()
    }

    func answer(_ eventID: Event.ID, isAccepted: Bool, reason: RelayReason) {
        let authenticatedKey = session.withState { $0.pendingAuthentications.removeValue(forKey: eventID) }
        if let authenticatedKey {
            noteAuthentication(of: authenticatedKey, isAccepted: isAccepted, reason: reason)
            return
        }
        guard var publication = publications[eventID] else { return }
        if !isAccepted, reason.code == .authenticationRequired, waitsForAuthentication {
            publication.authenticationRefusal = reason
            publications[eventID] = publication
            return
        }
        resolveAll(eventID, with: isAccepted ? .accepted(reason) : .refused(reason))
    }
}
