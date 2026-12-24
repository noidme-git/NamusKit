import Foundation
import NamusKitRealtime

/// A refusal for want of credentials (`auth-required`), held while a verdict that could lift it may still come.
struct HeldRefusal {
    /// What becomes of a held refusal when the relay gives verdicts on the socket's credentials.
    enum Release: Equatable {
        /// A verdict that could lift it may still come.
        case hold
        /// A key accepted since lifts it: what it refused goes again.
        case sendAgain
        /// No key accepted since, and no verdict to come: the refusal is final.
        case refuse
        /// It came on an older socket; what it refused has been sent again since, so it no longer counts.
        case forget
    }

    /// The relay's refusal, delivered if no key that could lift it is accepted.
    let reason: RelayReason
    /// The socket it came on.
    let socket: UInt64
    /// The keys the relay had accepted on the socket when it refused: only a key accepted since can lift the refusal.
    let acceptedKeys: Set<PublicKey>

    /// What becomes of the refusal now that the relay has accepted `accepted` on `socket`; `isFinal` once the
    /// relay is done with the socket's credentials, or no longer waited for.
    func release(on socket: UInt64, accepted: Set<PublicKey>, isFinal: Bool) -> Release {
        if self.socket != socket {
            .forget
        } else if !accepted.isSubset(of: acceptedKeys) {
            .sendAgain
        } else {
            isFinal ? .refuse : .hold
        }
    }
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
    /// It's held while the relay hasn't challenged the socket yet, or is still answering the credentials, and for
    /// at most ``Configuration/credentialTimeout`` either way. Once the relay has given its verdicts, or that time
    /// has passed, or without credentials, it's final.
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
            return HeldRefusal(reason: reason, socket: socket, acceptedKeys: phase.acceptedKeys)
        }
    }

    /// Starts the wait for the relay on `socket`'s credentials, replacing any wait before: after
    /// ``Configuration/credentialTimeout``, the socket's credentials are settled as they stand.
    private func startCredentialDeadline(on socket: UInt64) {
        credentialDeadline?.task.cancel()
        lastToken += 1
        let token = lastToken
        let task = Task { [weak self, stopwatch, configuration] in
            do {
                try await stopwatch.sleep(for: configuration.credentialTimeout)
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
    /// on count as refused, and a socket it never challenged has none accepted. Then no refusal held on the socket
    /// waits any longer: what a key accepted since lifts goes again, and the rest is refused. A socket the traffic has
    /// moved off meanwhile has nothing left to settle: its refusals are forgotten.
    private func credentialDeadlinePassed(token: UInt64) {
        guard let deadline = credentialDeadline, deadline.token == token else { return }
        credentialDeadline = nil
        let ended = session.withState { state -> RelaySession.CredentialPhase? in
            state.socket == deadline.socket ? state.credentialPhase.settle() : nil
        }
        switch ended {
        case .notAsked?:
            log.warning("\(redacted: url.absoluteString) asked for credentials but sent no challenge")
        case .answering(let pending, _)?:
            log.warning("\(redacted: url.absoluteString) gave no verdict on \(pending.count) credentials")
        case .settled?, nil:
            // A verdict that settles the socket stops its wait first. Without a phase, a new socket has taken the
            // traffic over since, and was sent what this one refused: those refusals are only forgotten.
            break
        }
        releaseHeldRefusals(isFinal: true)
    }

    /// Answers the relay's challenge with one response for each key (NIP-42), and waits at most
    /// ``Configuration/credentialTimeout`` for its verdicts.
    func respond(toChallenge challenge: String) {
        let credentials = session.withState { $0.credentials }
        guard !credentials.isEmpty else {
            log.debug("\(redacted: url.absoluteString) sent a challenge, and there are no credentials to present")
            return
        }
        var pending: [Event.ID: PublicKey] = [:]
        var responses: [Event] = []
        for key in credentials {
            guard let response = try? Self.challengeResponse(to: challenge, relayURL: url, key: key, at: now())
            else { continue }
            pending[response.id] = key.publicKey
            responses.append(response)
        }
        let socket = session.withState { state in
            state.credentialPhase = RelaySession.CredentialPhase(answering: pending)
            return state.socket
        }
        guard !responses.isEmpty else {
            log.error("Couldn't sign a response to \(redacted: url.absoluteString)'s challenge with any credential")
            stopCredentialDeadline()
            releaseHeldRefusals(isFinal: true)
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
            guard let key = state.credentialPhase.takeVerdict(on: id, isAccepted: isAccepted) else { return nil }
            if case .settled = state.credentialPhase {
                return (key, true)
            }
            return (key, false)
        }
        guard let verdict else { return false }
        if isAccepted {
            log.info("\(redacted: url.absoluteString) accepted \(redacted: verdict.key.hexEncodedString())")
        } else {
            log.error("\(redacted: url.absoluteString) refused a credential: \(public: reason)")
        }
        if verdict.isSettled {
            stopCredentialDeadline()
        }
        if isAccepted || verdict.isSettled {
            releaseHeldRefusals(isFinal: verdict.isSettled)
        }
        return true
    }

    /// Takes the refusals held for want of credentials, as the relay's verdicts on this socket stand: sends again
    /// what a key accepted since lifts, and once no verdict is to come (`isFinal`), ends the rest with the relay's
    /// refusal. Refusals held on an older socket are forgotten.
    private func releaseHeldRefusals(isFinal: Bool) {
        let (socket, accepted) = session.withState { ($0.socket, $0.acceptedKeys) }
        releaseHeldSubscriptions { $0.release(on: socket, accepted: accepted, isFinal: isFinal) }
        releaseHeldPublications { $0.release(on: socket, accepted: accepted, isFinal: isFinal) }
    }

    /// Does with each subscription holding a refusal what `release` decides.
    private func releaseHeldSubscriptions(_ release: (HeldRefusal) -> HeldRefusal.Release) {
        for (id, channel) in channels {
            guard let held = channel.heldRefusal else { continue }
            switch release(held) {
            case .hold:
                continue
            case .forget:
                log.debug("Forgot the refusal of \(redacted: id) from an earlier socket")
                channels[id]?.heldRefusal = nil
            case .sendAgain:
                log.info("Sending \(redacted: id) again, now a credential is accepted")
                channels[id]?.heldRefusal = nil
                sendControl(.request(subscriptionID: id, filters: channel.filters))
            case .refuse:
                log.warning("\(redacted: url.absoluteString) closed \(redacted: id): \(public: held.reason)")
                channels[id] = nil
                session.removeRequest(id)
                channel.continuation.yield(.closed(held.reason, relay: url))
                channel.continuation.finish()
            }
        }
    }

    /// Does with each event holding a refusal what `release` decides.
    private func releaseHeldPublications(_ release: (HeldRefusal) -> HeldRefusal.Release) {
        for (id, publication) in publications {
            guard let held = publication.heldRefusal else { continue }
            switch release(held) {
            case .hold:
                continue
            case .forget:
                log.debug("Forgot the refusal of \(redacted: id.hexEncodedString()) from an earlier socket")
                publications[id]?.heldRefusal = nil
            case .sendAgain:
                log.info("Publishing \(redacted: id.hexEncodedString()) again, now a credential is accepted")
                publications[id]?.heldRefusal = nil
                sendControl(.event(publication.event))
            case .refuse:
                resolveAll(id, with: .refused(held.reason))
            }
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
