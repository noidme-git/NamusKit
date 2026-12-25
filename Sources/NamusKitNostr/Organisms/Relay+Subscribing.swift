import Foundation
import NamusKitCore
import NamusKitRealtime

extension Relay {
    /// Subscribes to the events that match any of `filters`: those the relay has stored, then new ones as they come.
    ///
    /// The subscription lasts while it's iterated, and across reconnects: each new socket subscribes again.
    /// Subscribing again with the same ID replaces the subscription, and ends the old sequence. Unless
    /// ``Configuration/dropsExpiredEvents`` is off, an event that has expired when it comes isn't delivered.
    ///
    /// With a cursor, the relay is asked only for the events since where the cursor has read it to, and at each end
    /// of its stored events the cursor moves on to the newest event it sent, so every new socket, and the next launch,
    /// asks from there.
    ///
    /// - Parameters:
    ///   - filters: Which events to deliver: those matching any of them.
    ///   - id: The subscription's ID, at most 64 characters; a random one by default.
    ///   - cursor: Where to read on from, and to keep how far reading gets; none by default, for the events the
    ///     filters ask for whenever they were read.
    /// - Throws: ``NostrError/invalidSubscriptionID`` for an empty or overlong ID.
    public func subscribe(
        to filters: [Filter],
        id: String? = nil,
        resume cursor: ReadCursor? = nil
    ) throws(NostrError) -> Subscription {
        try subscribe(to: filters, id: id, resume: cursor, dropsExpiredEvents: configuration.dropsExpiredEvents)
    }

    /// Subscribes as ``subscribe(to:id:resume:)`` does, dropping an event that has expired as it comes only when
    /// `dropsExpiredEvents`: a fetch reads every event the relay sends, to judge whether its answer is whole.
    func subscribe(
        to filters: [Filter],
        id: String?,
        resume cursor: ReadCursor?,
        dropsExpiredEvents: Bool
    ) throws(NostrError) -> Subscription {
        let id = id ?? SubscriptionID.random()
        do throws(NostrError) {
            try SubscriptionID.validate(id)
        } catch {
            log.warning("Refused a subscription whose ID is empty or too long")
            throw error
        }
        if let replaced = channels.removeValue(forKey: id) {
            log.debug("Replaced the subscription \(redacted: id)")
            replaced.continuation.finish()
        }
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
        let filters = cursor?.resumed(filters, on: url, now: now()) ?? filters
        channels[id] = SubscriptionChannel(
            token: token,
            filters: filters,
            dropsExpiredEvents: dropsExpiredEvents,
            continuation: continuation,
            seen: RecentEventIDs(capacity: configuration.deduplicationCapacity),
            reading: cursor.map { CursorReading($0, relay: url, filters: filters) }
        )
        session.addRequest(id, filters: filters)
        log.info("Subscribing \(redacted: id) on \(redacted: url.absoluteString), with \(filters.count) filter(s)")
        if cursor != nil {
            log.debug("\(redacted: id) reads on from its cursor")
        }
        if queuedCloses[id] != nil {
            // A CLOSE for this ID waits for the next socket, after the session restores it there: the REQ must
            // follow the CLOSE, or the relay would end the new subscription.
            enqueueControl(.request(subscriptionID: id, filters: filters))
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
        guard let channel = channels[id], channel.token == token else {
            log.debug("\(redacted: id) is closed already, or was replaced")
            return
        }
        channels[id] = nil
        session.removeRequest(id)
        channel.continuation.finish()
        log.info("Closing \(redacted: id) on \(redacted: url.absoluteString)")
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
            log.debug("No CLOSE to send for \(redacted: id): the connection is closed")
            return
        }
        queuedCloses[id, default: 0] += 1
        enqueueControl(.close(subscriptionID: id))
    }

    /// The CLOSE for `id` is written, or failed for good.
    func noteCloseWritten(_ id: String) {
        guard let count = queuedCloses[id] else { return }
        queuedCloses[id] = count > 1 ? count - 1 : nil
    }

    /// Sends a message in order with the other control messages, when a socket is open. Otherwise the next socket is
    /// set up from the session, so there's nothing to send now: its setup restores the subscriptions and sends the
    /// unanswered events, and once it opens, the relay sends the subscriptions made meanwhile.
    func sendControl(_ message: ClientMessage) {
        switch connection.state {
        case .open:
            enqueueControl(message)
        case .connecting, .closed, .waitingToRetry, .waitingForNetwork:
            log.debug("""
                Held back \(public: message.kind) while \(public: connection.state): the next socket's setup sends \
                what's still needed
                """)
        }
    }

    /// Puts `message` in the control queue, the one way control messages reach the connection. A REQ counts as sent
    /// on the current socket, so it isn't sent again when the socket opens.
    func enqueueControl(_ message: ClientMessage) {
        if case .request(let id, let filters) = message {
            session.noteRequestSent(id, filters: filters)
        }
        controlContinuation.yield(message)
    }

    /// Follows the connection's state: once a socket opens, sends it the subscriptions made while it was set up, after
    /// its setup took what it restores; once the connection leaves a socket, reports what failed its checks there.
    func connectionMoved(to state: WebSocketConnection.State) {
        guard state == .open else {
            reportRejectedMessages()
            restartReadings()
            return
        }
        // Read late, the state may have moved on: then the next socket's setup restores them.
        guard connection.state == .open else { return }
        let unsent = session.takeUnsentRequests()
        guard !unsent.isEmpty else { return }
        log.debug("Sending \(unsent.count) subscription(s) made while the socket was set up")
        for request in unsent {
            enqueueControl(request)
        }
    }

    func receive(_ message: SocketMessage) {
        // A handover moves the traffic to a new socket without the connection leaving its open state: the old
        // socket's count is reported with the first message once the new socket has taken over.
        if rejectedMessages.unreported > 0, session.withState({ $0.socket }) != rejectedMessages.socket {
            reportRejectedMessages()
        }
        let text = message.text ?? ""
        let parsed: RelayMessage
        do throws(NostrError) {
            parsed = try RelayMessage(parsing: text)
        } catch .unsupportedMessage(let type) {
            log.debug("Passed on a message from \(redacted: url.absoluteString) of a kind this kit doesn't read")
            otherFrameContinuation.yield(OtherFrame(type: type, json: Data(text.utf8)))
            return
        } catch {
            reject("Dropped a message from \(redacted: url.absoluteString): \(error)")
            return
        }
        switch parsed {
        case .event(let id, let event):
            deliver(event, to: id)
        case .eventResult(let eventID, let isAccepted, let reason):
            answer(eventID, isAccepted: isAccepted, reason: reason)
        case .endOfStoredEvents(let id):
            endStoredEvents(of: id)
        case .count(let id, let result):
            takeCount(id, result)
        case .closed(let id, let reason):
            close(id, reason: reason)
        case .notice(let text):
            log.debug("\(redacted: url.absoluteString) sent a notice")
            noticeContinuation.yield(text)
            endCountsAtNotice()
        case .challenge(let challenge):
            respond(toChallenge: challenge)
        }
    }

    func deliver(_ event: Event, to id: String) {
        guard var channel = channels[id] else {
            log.debug("Dropped an event for \(redacted: id), which is closed")
            return
        }
        guard channel.filters.contains(where: { $0.matches(event) }) else {
            reject("Dropped an event from \(redacted: url.absoluteString) that its filters don't match")
            return
        }
        channel.reading?.note(event)
        let isNew = channel.seen.insert(event.id)
        channels[id] = channel
        guard isNew else {
            log.debug("Dropped a copy of \(redacted: event.id.hexEncodedString()) on \(redacted: id)")
            return
        }
        if channel.dropsExpiredEvents, event.isExpired(at: now()) {
            log.debug("Dropped \(redacted: event.id.hexEncodedString()) on \(redacted: id): it had expired as it came")
            return
        }
        if event.expiration == .unreadable {
            log.debug("""
                Kept \(redacted: event.id.hexEncodedString()) as an event that doesn't expire: its expiration isn't a \
                time
                """)
        }
        log.debug("Delivered \(redacted: event.id.hexEncodedString()) on \(redacted: id)")
        yield(.event(event, relay: url), to: id)
    }

    /// Takes the relay's end of the stored events for the subscription `id`: hands it to the reader the first time,
    /// and, for a subscription that reads on with a cursor, moves the cursor on when the end leaves nothing older
    /// unsent, as the relay's published limits say, or once they're known, so the sockets to come ask from there.
    func endStoredEvents(of id: String) {
        guard var channel = channels[id] else {
            log.debug("Ignored an end of stored events for \(redacted: id): it's closed, or had its end already")
            return
        }
        if var reading = channel.reading {
            let date = now()
            let end = reading.end(at: date, within: publishedLimits)
            apply(end, to: id, cursor: reading.cursor, filters: channel.filters, at: date)
            channel.reading = reading
        }
        let isFirst = !channel.hasReachedEnd
        channel.hasReachedEnd = true
        channels[id] = channel
        guard isFirst else {
            log.debug("Ignored an end of stored events for \(redacted: id): it's closed, or had its end already")
            return
        }
        log.debug("\(redacted: id) reached the end of stored events")
        yield(.endOfStoredEvents, to: id)
    }

    /// Acts on what came of an end of the stored events for `id`, which reads on with `cursor` by `filters`, at `date`:
    /// once the cursor moves on, the sockets to come ask from where it got to.
    func apply(_ end: CursorReading.End, to id: String, cursor: ReadCursor, filters: [Filter], at date: Date) {
        switch end {
        case .readOn:
            session.restore(id, with: cursor.resumed(filters, on: url, now: date))
            log.debug("Moved \(redacted: id)'s cursor on to the newest event \(redacted: url.absoluteString) sent")
        case .nothingSent:
            log.debug("Kept \(redacted: id)'s cursor where it was: \(redacted: url.absoluteString) sent no event")
        case .mayHaveMore:
            log.notice("""
                Kept \(redacted: id)'s cursor where it was: a filter got as many stored events as \
                \(redacted: url.absoluteString) sends, so older ones may be unsent
                """)
        case .awaitingLimits:
            log.debug("""
                Kept \(redacted: id)'s cursor where it was: \(redacted: url.absoluteString)'s limits aren't read yet
                """)
        }
    }

    /// The socket is gone: what the next one sends of each subscription that reads on with a cursor is counted afresh.
    func restartReadings() {
        for (id, channel) in channels where channel.reading != nil {
            channels[id]?.reading?.restart()
        }
    }

    /// Logs a message from the relay that failed its checks, without letting the relay fill the log: the first on a
    /// socket is a warning, and the rest are debug lines, counted for a report once the socket ends: when the
    /// connection leaves it, when the relay stops, or, after a handover, with the first message once the next socket
    /// has taken over.
    func reject(_ message: @autoclosure () -> LogMessage) {
        let socket = session.withState { $0.socket }
        if rejectedMessages.socket != socket {
            reportRejectedMessages()
            rejectedMessages = RejectedMessages(socket: socket)
        }
        rejectedMessages.count += 1
        if rejectedMessages.count > 1 {
            rejectedMessages.unreported += 1
        }
        log.write(message(), at: rejectedMessages.count == 1 ? .warning : .debug)
    }

    /// Reports how many messages failed their checks since the last report, after the first on their socket, which
    /// was logged as a warning.
    func reportRejectedMessages() {
        guard rejectedMessages.unreported > 0 else { return }
        log.warning("""
            Dropped \(rejectedMessages.unreported) more message(s) from \(redacted: url.absoluteString) that failed \
            their checks
            """)
        rejectedMessages.unreported = 0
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
        if closeCount(id, reason: reason) {
            return
        }
        guard var channel = channels[id] else {
            log.debug("Ignored the relay closing \(redacted: id), which is closed already")
            return
        }
        if reason.code == .credentialRequired, let held = holdCredentialRefusal(reason) {
            log.debug("Holding the refusal of \(redacted: id) until the credentials are settled")
            channel.heldRefusal = held
            channels[id] = channel
            return
        }
        log.warning("\(redacted: url.absoluteString) closed \(redacted: id): \(public: reason)")
        channels[id] = nil
        session.removeRequest(id)
        channel.continuation.yield(.closed(reason, relay: url))
        channel.continuation.finish()
    }

    func answer(_ eventID: Event.ID, isAccepted: Bool, reason: RelayReason) {
        if takeCredentialVerdict(on: eventID, isAccepted: isAccepted, reason: reason) {
            return
        }
        guard var publication = publications[eventID] else {
            log.debug("Ignored a verdict on \(redacted: eventID.hexEncodedString()), which isn't being published")
            return
        }
        if !isAccepted, reason.code == .credentialRequired, let held = holdCredentialRefusal(reason) {
            log.debug("""
                Holding the refusal of \(redacted: eventID.hexEncodedString()) until the credentials are settled
                """)
            publication.heldRefusal = held
            publications[eventID] = publication
            return
        }
        resolveAll(eventID, with: isAccepted ? .accepted(reason) : .refused(reason))
    }
}
