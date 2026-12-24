import Foundation
import NamusKitCore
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

    /// Settles the socket's credentials when the logins and the relay haven't finished with them in time: keys whose
    /// login isn't signed yet, or that it gave no verdict on, count as refused, their signers are asked no longer,
    /// and a socket it never challenged has none accepted. Then no refusal held on the socket waits any longer: what a
    /// key accepted since lifts goes again, and the rest is refused. A socket the traffic has moved off meanwhile has
    /// nothing left to settle: its refusals are forgotten.
    private func credentialDeadlinePassed(token: UInt64) {
        guard let deadline = credentialDeadline, deadline.token == token else { return }
        credentialDeadline = nil
        switch session.settleCredentials(on: deadline.socket) {
        case .notAsked?:
            log.warning("\(redacted: url.absoluteString) asked for credentials but sent no challenge")
        case .answering(let signing, let pending, _)?:
            if !signing.isEmpty {
                log.warning("""
                    \(signing.count) credentials' logins to \(redacted: url.absoluteString) weren't signed in time
                    """)
            }
            if !pending.isEmpty {
                log.warning("\(redacted: url.absoluteString) gave no verdict on \(pending.count) credentials")
            }
        case .settled?, nil:
            // A verdict that settles the socket stops its wait first. Without a phase, a new socket has taken the
            // traffic over since, and was sent what this one refused: those refusals are only forgotten.
            break
        }
        releaseHeldRefusals(isFinal: true)
    }

    /// Answers the relay's challenge with a login for each key (NIP-42), each sent once its signer signs it, and waits
    /// at most ``Configuration/credentialTimeout`` from now for the logins and the relay's verdicts on them.
    func respond(toChallenge challenge: String) {
        let credentials = session.withState { $0.credentials }
        guard !credentials.isEmpty else {
            log.debug("\(redacted: url.absoluteString) sent a challenge, and there are no credentials to present")
            return
        }
        lastToken += 1
        let token = lastToken
        let answered: @Sendable (RelayCredential.Login) async -> Void = { [weak self] login in
            await self?.take(login, token: token)
        }
        let date = now()
        let task = Task { [url, stopwatch] in
            await RelayCredential.logIn(
                credentials,
                to: url,
                challenge: challenge,
                at: date,
                on: stopwatch,
                answered: answered
            )
        }
        let socket = session.startLogin(
            RelaySession.Login(token: token, task: task),
            signing: credentials.map(\.publicKey)
        )
        startCredentialDeadline(on: socket)
        log.info("Presenting \(credentials.count) credentials to \(redacted: url.absoluteString)")
    }

    /// Takes what came of a credential's login for the open socket's login `token`: sends it when it's signed, and
    /// once no login or verdict is left to come, ends what waited for them. A login that comes after its socket's
    /// login has ended, or for an older challenge, is dropped.
    func take(_ login: RelayCredential.Login, token: UInt64) {
        let response = try? login.response.get()
        let isSettled = session.withState { state -> Bool? in
            guard state.login?.token == token, state.credentialPhase.takeLogin(of: login.publicKey, id: response?.id)
            else { return nil }
            if case .settled = state.credentialPhase {
                return true
            }
            return false
        }
        guard let isSettled else {
            log.debug("Dropped a login to \(redacted: url.absoluteString) that came after its socket's login ended")
            return
        }
        Self.report(login, to: url, in: log)
        if let response {
            sendControl(.challengeResponse(response))
        }
        if isSettled {
            // Every login failed: none is to have a verdict.
            stopCredentialDeadline()
            releaseHeldRefusals(isFinal: true)
        }
    }

    /// Logs what came of `login` to `relay`, on any socket: tags that failed, and a signer that didn't sign.
    static func report(_ login: RelayCredential.Login, to relay: URL, in log: Log) {
        if let failure = login.tagsFailure {
            log.warning("""
                A credential's login tags for \(redacted: relay.absoluteString) failed: \(failure); its login goes \
                without them
                """)
        }
        if case .failure(let error) = login.response {
            log.error("A signer didn't sign a login to \(redacted: relay.absoluteString): \(error)")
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
}
