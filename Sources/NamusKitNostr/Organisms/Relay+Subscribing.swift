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
        let (updates, continuation) = AsyncStream.makeStream(
            of: SubscriptionUpdate.self,
            bufferingPolicy: .bufferingNewest(max(1, configuration.updateQueueCapacity))
        )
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
        if queuedCloses[id] != nil {
            // A CLOSE for this ID waits for the next socket, after the session restores it there: the REQ must
            // follow the CLOSE, or the relay would end the new subscription.
            controlContinuation.yield(.request(subscriptionID: id, filters: filters))
        } else {
            sendControl(.request(subscriptionID: id, filters: filters))
        }
        return Subscription(id: id, token: token, updates: updates)
    }

    /// Closes a subscription on the relay, and ends its sequence. Does nothing for one already closed, or replaced
    /// by a newer one with the same ID.
    public func unsubscribe(_ subscription: Subscription) {
        endSubscription(subscription.id, token: subscription.token)
    }

    func endSubscription(_ id: String, token: UInt64) {
        guard let channel = channels[id], channel.token == token else { return }
        channels[id] = nil
        session.removeRequest(id)
        channel.continuation.finish()
        sendClose(id)
    }

    /// Sends a CLOSE in order with the other control messages, in every state but closed.
    ///
    /// A REQ handed to the connection before its socket dropped waits in the connection's queue, and is written on
    /// the next socket after the session's restored subscriptions; the CLOSE must follow it there, or the relay
    /// would keep a subscription the client has forgotten. A CLOSE for a subscription the relay doesn't know does no
    /// harm. Once the connection is closed its queue is emptied, so there's nothing to follow.
    func sendClose(_ id: String) {
        if case .closed = connection.state {
            return
        }
        queuedCloses[id, default: 0] += 1
        controlContinuation.yield(.close(subscriptionID: id))
    }

    /// The CLOSE for `id` is written, or failed for good.
    func noteCloseWritten(_ id: String) {
        guard let count = queuedCloses[id] else { return }
        queuedCloses[id] = count > 1 ? count - 1 : nil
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
            guard channels[id]?.hasReachedEnd == false else { return }
            channels[id]?.hasReachedEnd = true
            yield(.endOfStoredEvents, to: id)
        case .closed(let id, let reason):
            close(id, reason: reason)
        case .notice(let text):
            noticeContinuation.yield(text)
        case .challenge(let challenge):
            respond(toChallenge: challenge)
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
        yield(.event(event, relay: url), to: id)
    }

    /// Hands `update` to the subscription's reader, and logs when its full queue drops older updates to make room.
    func yield(_ update: SubscriptionUpdate, to id: String) {
        guard let channel = channels[id] else { return }
        switch channel.continuation.yield(update) {
        case .dropped:
            if channel.droppedUpdates == 0 {
                log.warning("A subscription's reader fell behind; dropping its oldest updates")
            }
            channels[id]?.droppedUpdates += 1
        case .enqueued:
            if channel.droppedUpdates > 0 {
                log.warning("A subscription's reader fell behind and lost \(channel.droppedUpdates) updates")
                channels[id]?.droppedUpdates = 0
            }
        case .terminated:
            break
        @unknown default:
            break
        }
    }

    func close(_ id: String, reason: RelayReason) {
        guard var channel = channels[id] else { return }
        if reason.code == .credentialRequired, let held = holdCredentialRefusal(reason) {
            channel.heldRefusal = held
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
        if takeCredentialVerdict(on: eventID, isAccepted: isAccepted, reason: reason) {
            return
        }
        guard var publication = publications[eventID] else { return }
        if !isAccepted, reason.code == .credentialRequired, let held = holdCredentialRefusal(reason) {
            publication.heldRefusal = held
            publications[eventID] = publication
            return
        }
        resolveAll(eventID, with: isAccepted ? .accepted(reason) : .refused(reason))
    }
}
