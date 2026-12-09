import Foundation
import NamusKitRealtime

/// A refusal for want of credentials (`auth-required`), held while a verdict that could lift it may still come.
struct HeldRefusal {
    /// The relay's refusal, delivered if no key is accepted.
    let reason: RelayReason
    /// The socket it came on: on a newer one, the subscription or event has been sent again, so it no longer counts.
    let socket: UInt64
}

/// The timer that ends a relay's wait on one socket's credentials.
struct CredentialDeadline {
    /// The socket whose wait it bounds.
    let socket: UInt64
    /// Tells this timer apart from one that replaced it, should both fire.
    let token: UInt64
    let task: Task<Void, Never>
}

extension Relay {
    /// Holds `reason`, a refusal for want of credentials, when a verdict that could lift it may still come on this
    /// socket, and returns it held; returns `nil` when the refusal is final.
    ///
    /// It's held while the relay is answering the credentials, and, on a socket the relay hasn't challenged yet,
    /// for at most ``Configuration/credentialTimeout``. Once the relay has given its verdicts, or that time has
    /// passed, or without credentials, it's final.
    func holdCredentialRefusal(_ reason: RelayReason) -> HeldRefusal? {
        let (socket, phase, hasCredentials) = session.withState { state in
            (state.socket, state.credentialPhase, !state.credentials.isEmpty)
        }
        guard hasCredentials else { return nil }
        switch phase {
        case .settled:
            return nil
        case .notAsked, .answering:
            if credentialDeadline?.socket != socket {
                startCredentialDeadline(on: socket)
            }
            return HeldRefusal(reason: reason, socket: socket)
        }
    }

    /// Starts the wait for the relay on `socket`'s credentials, replacing any wait before: after
    /// ``Configuration/credentialTimeout``, the socket's credentials are settled as they stand.
    private func startCredentialDeadline(on socket: UInt64) {
        credentialDeadline?.task.cancel()
        lastToken += 1
        let token = lastToken
        let task = Task { [weak self, sleep, configuration] in
            do {
                try await sleep(configuration.credentialTimeout)
            } catch {
                return
            }
            await self?.credentialDeadlinePassed(token: token)
        }
        credentialDeadline = CredentialDeadline(socket: socket, token: token, task: task)
    }

    private func stopCredentialDeadline() {
        credentialDeadline?.task.cancel()
        credentialDeadline = nil
    }

    /// Settles the socket's credentials when the relay hasn't finished with them in time: keys it gave no verdict
    /// on count as refused, and a socket it never challenged has none accepted. What waited for a key is refused.
    private func credentialDeadlinePassed(token: UInt64) {
        guard let deadline = credentialDeadline, deadline.token == token else { return }
        credentialDeadline = nil
        let ended = session.withState { state -> RelaySession.CredentialPhase? in
            state.socket == deadline.socket ? state.settle() : nil
        }
        switch ended {
        case nil, .settled:
            return
        case .notAsked:
            log.notice("\(redacted: url.absoluteString) asked for credentials but sent no challenge")
        case .answering(let pending, _):
            log.notice("\(redacted: url.absoluteString) gave no verdict on \(pending.count) credentials")
        }
        failHeldRefusals()
    }

    /// Answers the relay's challenge with one response for each key (NIP-42), and waits at most
    /// ``Configuration/credentialTimeout`` for its verdicts.
    func respond(toChallenge challenge: String) {
        let credentials = session.withState { $0.credentials }
        guard !credentials.isEmpty else { return }
        var pending: [Event.ID: PublicKey] = [:]
        var responses: [Event] = []
        for key in credentials {
            guard let response = try? Self.challengeResponse(to: challenge, relayURL: url, key: key, at: now())
            else { continue }
            pending[response.id] = key.publicKey
            responses.append(response)
        }
        let socket = session.withState { state in
            state.beginAnswering(pending)
            return state.socket
        }
        guard !responses.isEmpty else {
            stopCredentialDeadline()
            failHeldRefusals()
            return
        }
        startCredentialDeadline(on: socket)
        log.info("Presenting \(responses.count) credentials to \(redacted: url.absoluteString)")
        for response in responses {
            sendControl(.challengeResponse(response))
        }
    }

    /// Takes the relay's verdict when `id` names a response to its challenge on this socket, and returns whether it
    /// did.
    ///
    /// An accepted key sends again what waited for it. Once every response has its verdict, what still waits is
    /// refused.
    func takeCredentialVerdict(on id: Event.ID, isAccepted: Bool, reason: RelayReason) -> Bool {
        let verdict = session.withState { state -> (key: PublicKey, isSettled: Bool)? in
            guard let key = state.takeVerdict(on: id, isAccepted: isAccepted) else { return nil }
            if case .settled = state.credentialPhase {
                return (key, true)
            }
            return (key, false)
        }
        guard let verdict else { return false }
        if isAccepted {
            log.info("\(redacted: url.absoluteString) accepted \(redacted: verdict.key.hexEncodedString())")
            sendAgainWithCredentials()
        } else {
            log.notice("\(redacted: url.absoluteString) refused a credential: \(public: reason)")
        }
        if verdict.isSettled {
            stopCredentialDeadline()
            failHeldRefusals()
        }
        return true
    }

    /// Sends again what the relay refused for want of credentials on this socket, now that it accepted a key.
    private func sendAgainWithCredentials() {
        let socket = session.withState { $0.socket }
        for (id, channel) in channels {
            guard let held = channel.heldRefusal else { continue }
            channels[id]?.heldRefusal = nil
            if held.socket == socket {
                sendControl(.request(subscriptionID: id, filters: channel.filters))
            }
        }
        for (id, publication) in publications {
            guard let held = publication.heldRefusal else { continue }
            publications[id]?.heldRefusal = nil
            if held.socket == socket {
                sendControl(.event(publication.event))
            }
        }
    }

    /// Ends with the relay's refusal what waited on this socket for a key the relay didn't accept. Refusals held on
    /// an older socket are forgotten: what they refused has been sent again since.
    private func failHeldRefusals() {
        let socket = session.withState { $0.socket }
        for (id, channel) in channels {
            guard let held = channel.heldRefusal else { continue }
            guard held.socket == socket else {
                channels[id]?.heldRefusal = nil
                continue
            }
            channels[id] = nil
            session.removeRequest(id)
            channel.continuation.yield(.closed(held.reason, relay: url))
            channel.continuation.finish()
        }
        for (id, publication) in publications {
            guard let held = publication.heldRefusal else { continue }
            guard held.socket == socket else {
                publications[id]?.heldRefusal = nil
                continue
            }
            resolveAll(id, with: .refused(held.reason))
        }
    }

    /// The refusal held for the event on the current socket, if any.
    func heldRefusal(of id: Event.ID) -> RelayReason? {
        guard let held = publications[id]?.heldRefusal else { return nil }
        return held.socket == session.withState({ $0.socket }) ? held.reason : nil
    }

    /// The response that presents `key` to the relay at `relayURL` for `challenge` (NIP-42): kind 22242, with the
    /// relay's URL and the challenge as tags.
    static func challengeResponse(
        to challenge: String,
        relayURL: URL,
        key: PrivateKey,
        at date: Date
    ) throws(NostrError) -> Event {
        try UnsignedEvent(
            author: key.publicKey,
            kind: .challengeResponse,
            tags: [Event.Tag("relay", [relayURL.absoluteString]), Event.Tag("challenge", [challenge])],
            createdAt: date
        ).signed(with: key)
    }
}
