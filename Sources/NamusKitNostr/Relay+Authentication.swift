import Foundation
import NamusKitRealtime

extension Relay {
    /// Whether a refusal for want of authentication may still pass: there are credentials, and the relay hasn't
    /// accepted any on this socket.
    var waitsForAuthentication: Bool {
        session.withState { !$0.credentials.isEmpty && $0.authenticatedKeys.isEmpty }
    }

    /// Answers the relay's challenge with one authentication event for each key.
    func answerChallenge(_ challenge: String) {
        let credentials = session.withState { $0.credentials }
        guard !credentials.isEmpty else { return }
        var pending: [Event.ID: PublicKey] = [:]
        var events: [Event] = []
        for key in credentials {
            guard let event = try? Self.authenticationEvent(challenge: challenge, relayURL: url, key: key, at: now())
            else { continue }
            pending[event.id] = key.publicKey
            events.append(event)
        }
        session.withState { state in
            state.challenge = challenge
            state.pendingAuthentications = pending
            state.authenticatedKeys = []
        }
        log.info("Authenticating to \(redacted: url.absoluteString) with \(events.count) keys")
        for event in events {
            sendControl(.authentication(event))
        }
    }

    func noteAuthentication(of key: PublicKey, isAccepted: Bool, reason: RelayReason) {
        let isSettled = session.withState { state in
            if isAccepted {
                state.authenticatedKeys.insert(key)
            }
            return state.pendingAuthentications.isEmpty
        }
        if isAccepted {
            log.info("Authenticated \(redacted: key.hexEncodedString()) to \(redacted: url.absoluteString)")
            sendAgainAfterAuthentication()
        } else {
            log.notice("\(redacted: url.absoluteString) refused to authenticate a key: \(public: reason)")
            if isSettled, !session.isAuthenticated {
                failWaitingForAuthentication()
            }
        }
    }

    /// Sends again what the relay refused for want of authentication, now that it accepted a key.
    func sendAgainAfterAuthentication() {
        for (id, channel) in channels where channel.authenticationRefusal != nil {
            channels[id]?.authenticationRefusal = nil
            sendControl(.request(subscriptionID: id, filters: channel.filters))
        }
        for (id, publication) in publications where publication.authenticationRefusal != nil {
            publications[id]?.authenticationRefusal = nil
            sendControl(.event(publication.event))
        }
    }

    /// Ends with the relay's refusal what waited for an authentication the relay didn't accept.
    func failWaitingForAuthentication() {
        for (id, channel) in channels {
            guard let reason = channel.authenticationRefusal else { continue }
            channels[id] = nil
            session.removeRequest(id)
            channel.continuation.yield(.closed(reason, relay: url))
            channel.continuation.finish()
        }
        for (id, publication) in publications {
            guard let reason = publication.authenticationRefusal else { continue }
            resolveAll(id, with: .refused(reason))
        }
    }

    /// The event that authenticates `key` to the relay at `relayURL` for `challenge` (NIP-42): kind 22242, with the
    /// relay's URL and the challenge as tags.
    static func authenticationEvent(
        challenge: String,
        relayURL: URL,
        key: PrivateKey,
        at date: Date
    ) throws(NostrError) -> Event {
        try UnsignedEvent(
            author: key.publicKey,
            kind: .clientAuthentication,
            tags: [Event.Tag("relay", [relayURL.absoluteString]), Event.Tag("challenge", [challenge])],
            createdAt: date
        ).signed(with: key)
    }
}
