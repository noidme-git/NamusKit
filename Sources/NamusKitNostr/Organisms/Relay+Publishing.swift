import Foundation
import NamusKitRealtime

extension Relay {
    /// Publishes `event`, and returns the relay's answer: accepted, refused with its reason, or why there was none.
    ///
    /// The event waits its turn in the connection's queue, and goes out once a socket is open. If the socket drops
    /// before the relay answers, it's sent again on the next one; relays answer an event they already have with
    /// `duplicate:`, as accepted. When the relay has credentials, a refusal for want of them waits for the relay's
    /// verdict on them, and the event goes again once a key is accepted.
    ///
    /// The whole wait, queue included, lasts at most ``Configuration/publishTimeout``; a refusal still waiting for
    /// credentials then comes back as ``PublishOutcome/refused(_:)``.
    ///
    /// The relay logs an acceptance as info, a publish whose task was cancelled at debug, and every other outcome, a
    /// closed connection's included, as a warning: it's one relay's answer, which the caller can still make good by
    /// publishing again or to other relays. Whether the publish failed is for the caller to say and log, as a
    /// ``RelayPool`` does with its verdict under a ``PublishPlan``, an error when the event is refused.
    public func publish(_ event: Event) async -> PublishOutcome {
        if case .closed(let reason) = connection.state {
            log.warning("""
                Didn't publish \(redacted: event.id.hexEncodedString()) to \(redacted: url.absoluteString): the \
                connection is closed (\(public: reason))
                """)
            return .failed(reason)
        }
        lastToken += 1
        let token = lastToken
        let outcome = await withTaskCancellationHandler {
            await withCheckedContinuation { (continuation: CheckedContinuation<PublishOutcome, Never>) in
                begin(event, token: token, continuation: continuation)
            }
        } onCancel: {
            Task { await self.resolve(event.id, token: token, with: .failed(.cancelled)) }
        }
        let eventID = event.id.hexEncodedString()
        switch outcome {
        case .accepted:
            log.info("Event \(redacted: eventID) \(public: outcome) by \(redacted: url.absoluteString)")
        case .failed(.cancelled):
            log.debug("Event \(redacted: eventID) \(public: outcome): its task was cancelled")
        case .refused, .failed, .timedOut:
            log.warning("Event \(redacted: eventID) \(public: outcome) by \(redacted: url.absoluteString)")
        }
        return outcome
    }

    func begin(_ event: Event, token: UInt64, continuation: CheckedContinuation<PublishOutcome, Never>) {
        guard !Task.isCancelled else {
            continuation.resume(returning: .failed(.cancelled))
            return
        }
        let text = ClientMessage.event(event).encoded()
        let writing = Task { [connection] in
            do throws(RealtimeError) {
                try await connection.send(.text(text))
                self.noteWritten(event)
            } catch {
                self.resolve(event.id, token: token, with: .failed(error))
            }
        }
        let timer = Task { [stopwatch, configuration] in
            do {
                try await stopwatch.sleep(for: configuration.publishTimeout)
            } catch {
                return
            }
            self.resolve(event.id, token: token, with: self.heldRefusal(of: event.id).map { .refused($0) } ?? .timedOut)
        }
        publications[event.id, default: PendingPublication(event: event)].waiters[token] = PublicationWaiter(
            continuation: continuation,
            tasks: [writing, timer]
        )
    }

    /// The event is written: until the relay answers, it's sent again on every new socket.
    func noteWritten(_ event: Event) {
        guard publications[event.id] != nil else { return }
        session.withState { $0.unanswered[event.id] = event }
    }

    /// Ends one publish of the event with `outcome`.
    func resolve(_ id: Event.ID, token: UInt64, with outcome: PublishOutcome) {
        guard var publication = publications[id], let waiter = publication.waiters.removeValue(forKey: token) else {
            return
        }
        if publication.waiters.isEmpty {
            publications[id] = nil
            session.withState { _ = $0.unanswered.removeValue(forKey: id) }
        } else {
            publications[id] = publication
        }
        waiter.finish(with: outcome)
    }

    /// Ends every publish of the event with `outcome`.
    func resolveAll(_ id: Event.ID, with outcome: PublishOutcome) {
        guard let publication = publications.removeValue(forKey: id) else { return }
        session.withState { _ = $0.unanswered.removeValue(forKey: id) }
        for waiter in publication.waiters.values {
            waiter.finish(with: outcome)
        }
    }
}
