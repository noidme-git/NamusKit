import Foundation
import NamusKitCore

// What the app's signalling asks of a session: ringing, accepting, descriptions, candidates and recovery.
extension PeerSession {
    // MARK: Ringing and accepting

    /// Makes the connection of a callee's ringing call so it gathers its candidates now, if the policy lets this call
    /// gather while it rings: the call then connects the moment it's accepted.
    ///
    /// - Returns: Whether the connection gathers now. False for a stranger's call, which gathers nothing before it's
    ///   accepted, for a caller's session, and when the connection can't be made.
    @discardableResult
    public func prepareWhileRinging() async -> Bool {
        guard case .callee(let trust) = role, !isAccepted, !isClosed else {
            log.debug("Session \(redacted: id) has nothing to prepare: it isn't a ringing call's")
            return false
        }
        guard policy.mayGatherWhileRinging(for: trust) else {
            log.info("""
                Session \(redacted: id) gathers nothing before it's accepted: the caller is a \(public: trust.logName)
                """)
            return false
        }
        guard connection == nil else {
            log.debug("Session \(redacted: id) has its connection already")
            return true
        }
        do {
            _ = try await openConnection(gathersAhead: true)
        } catch {
            log.error("Session \(redacted: id) couldn't prepare its connection: \(error)")
            return false
        }
        log.info("Session \(redacted: id) gathers while it rings")
        return true
    }

    /// The person accepted the call: the session starts sending, and answers the other side's offer if it has one.
    ///
    /// The answer comes out of ``signals``: the first for a stranger's call, whose offer was held; the final one for a
    /// contact's call answered provisionally while it rang. A provisional answer still being made as the call is
    /// accepted is dropped, and only the final one goes. Nothing goes when no offer has come yet: it's answered as it
    /// comes. A caller has nothing to accept.
    ///
    /// - Throws: The engine's errors when the answer can't be made. The call then stays as it was, unaccepted, sending
    ///   nothing and keeping a stranger's offer, so accepting can be tried again.
    public func accept() async throws(RTCError) {
        guard case .callee = role, !isClosed else {
            log.debug("Session \(redacted: id) has nothing to accept")
            return
        }
        guard !isAccepted, !isAcceptPending else {
            log.debug("Session \(redacted: id) is accepted already")
            return
        }
        isAcceptPending = true
        defer { isAcceptPending = false }
        try await negotiating { () async throws(RTCError) in
            // The call is accepted once its answer is out: one that fails leaves it as it was, to accept again.
            do throws(RTCError) {
                if let offer = heldOffer {
                    try await answer(offer, as: .answer)
                    heldOffer = nil
                } else if let connection, remoteDescription?.kind == .offer {
                    try await makeAnswer(on: connection, as: .answer)
                }
            } catch {
                log.warning("Session \(redacted: id) stays unaccepted: its answer failed")
                throw error
            }
            isAccepted = true
            log.info("Session \(redacted: id) was accepted")
            await applySending()
        }
    }

    // MARK: Descriptions

    /// Makes an offer, which comes out of ``signals``: the first of a call, a renegotiation, or an ICE restart.
    ///
    /// - Parameter restartsICE: Whether the offer restarts ICE, gathering new candidates on new sockets.
    /// - Throws: ``RTCError/notAccepted`` for a callee whose call isn't accepted yet: it sends nothing about this
    ///   device before. ``RTCError/connectionClosed`` once closed, and the engine's errors.
    public func makeOffer(restartsICE: Bool = false) async throws(RTCError) {
        guard !isClosed else { throw .connectionClosed }
        guard isAccepted else {
            log.warning("Session \(redacted: id) refused to offer before its call is accepted")
            throw .notAccepted
        }
        try await negotiating { () async throws(RTCError) in
            try await offer(restartsICE: restartsICE)
        }
    }

    /// Takes a description from the other side, after any offer or answer this session is dealing with.
    ///
    /// An offer is answered, and the answer comes out of ``signals``, unless it's a ringing call's that may not connect
    /// before it's accepted: a stranger's offer is held until ``accept()``. A contact's ringing call answers
    /// provisionally, so it connects while it rings. An answer, provisional or final, is set. An offer that crosses
    /// the caller's own is turned away: the caller makes the offers.
    ///
    /// - Throws: ``RTCError/invalidDescription`` for a description that's empty, too large or not SDP, or an answer
    ///   to no offer; ``RTCError/connectionClosed`` once closed; the engine's errors.
    public func receive(_ description: SessionDescription) async throws(RTCError) {
        guard !isClosed else { throw .connectionClosed }
        guard description.isAcceptable else {
            log.warning("Session \(redacted: id) turned away a description it can't take")
            throw .invalidDescription
        }
        try await negotiating { () async throws(RTCError) in
            try await take(description)
        }
    }

    /// Takes a candidate from the other side. One that comes before the other side's description, or before the
    /// description of its ICE generation, is kept until that's set; one taken in its generation already is ignored,
    /// as are one of a generation an ICE restart replaced and any past ``maximumRemoteCandidates`` in a generation.
    public func receive(_ candidate: ICECandidate) async {
        guard !isClosed else { return }
        if let fragment = candidate.usernameFragment, retiredRemoteFragments.contains(fragment) {
            log.debug("Session \(redacted: id) dropped a remote candidate of a past ICE generation")
            return
        }
        guard let connection, remoteDescription != nil, isOfPresentGeneration(candidate) else {
            hold(candidate)
            return
        }
        guard admit(candidate) else { return }
        await add(candidate, to: connection)
    }

    // MARK: Recovery

    /// Gets a lost connection going again, or one that didn't come up: the caller offers again, on the same ICE session
    /// while the connection is still checking pairs, with an ICE restart once it had connected or ICE has failed. It
    /// first waits for a pair selected lately to settle, and makes no offer if the connection came up meanwhile. The
    /// offer comes out of ``signals``.
    ///
    /// Only the caller recovers; a callee asks the caller to, through the app's signalling. A recovery asked for while
    /// one is under way does nothing. Call it again after ``RecoveryPolicy/retryDelay(afterAttempt:)`` if the
    /// connection isn't back.
    ///
    /// - Returns: Whether it made an offer: false when there's nothing to recover, a recovery is under way, or this
    ///   side doesn't recover.
    @discardableResult
    public func recover() async throws(RTCError) -> Bool {
        guard role == .caller else {
            log.debug("Session \(redacted: id) leaves recovery to the caller")
            return false
        }
        guard !isRecovering else {
            log.debug("Session \(redacted: id) is recovering already")
            return false
        }
        guard connection != nil, !isClosed, connectionState != .connected else {
            log.debug("Session \(redacted: id) has nothing to recover: it's \(public: connectionState.logName)")
            return false
        }
        isRecovering = true
        defer { isRecovering = false }
        let due = stopwatch.elapsed
        let earliest = recovery.earliestRecovery(due: due, pairSelected: pairSelectedAt)
        if earliest > due {
            log.debug("Session \(redacted: id) lets its new pair settle for \(earliest - due) before it recovers")
            do {
                try await stopwatch.sleep(until: earliest)
            } catch {
                return false
            }
            guard !isClosed, connectionState != .connected else {
                log.debug("Session \(redacted: id) connected while its pair settled: nothing to recover")
                return false
            }
        }
        let way = recovery.recovery(hasConnected: hasConnected, hasICEFailed: connectionState == .failed)
        recoveryAttempts += 1
        log.warning("Session \(redacted: id) recovers, attempt \(recoveryAttempts): \(public: way.logName)")
        try await negotiating { () async throws(RTCError) in
            try await offer(restartsICE: way == .restartICE)
        }
        return true
    }

    // MARK: One negotiation at a time

    /// Runs `body` once no other offer, answer or remote description is being dealt with, and lets the next waiting
    /// one run after it: a connection's descriptions are set one at a time, in the order they were asked for.
    func negotiating(_ body: () async throws(RTCError) -> Void) async throws(RTCError) {
        if isNegotiating {
            log.debug("Session \(redacted: id) waits for the negotiation under way")
            await withCheckedContinuation { negotiationWaiters.append($0) }
        } else {
            isNegotiating = true
        }
        defer { finishNegotiation() }
        guard !isClosed else { throw .connectionClosed }
        try await body()
    }

    private func finishNegotiation() {
        if negotiationWaiters.isEmpty {
            isNegotiating = false
        } else {
            negotiationWaiters.removeFirst().resume()
        }
    }

    /// Makes an offer and sends it, with no other negotiation under way.
    private func offer(restartsICE: Bool) async throws(RTCError) {
        let connection = try await openConnection(gathersAhead: false)
        if restartsICE {
            startGatheringAgain()
        }
        let offer: SessionDescription
        do {
            offer = try await connection.makeOffer(restartsICE: restartsICE)
        } catch {
            log.error("Session \(redacted: id) couldn't make an offer: \(error)")
            throw error
        }
        let outgoing = try await setLocal(offer, on: connection)
        isAwaitingAnswer = true
        log.info("Session \(redacted: id) made an offer\(public: restartsICE ? " that restarts ICE" : "")")
        send(outgoing)
    }

    /// Takes a description from the other side, with no other negotiation under way.
    private func take(_ description: SessionDescription) async throws(RTCError) {
        switch description.kind {
        case .offer:
            if role == .caller, isAwaitingAnswer {
                log.warning("Session \(redacted: id) turned away an offer that crossed its own")
                throw .invalidDescription
            }
            if case .callee(let trust) = role, !isAccepted, !policy.mayGatherWhileRinging(for: trust) {
                heldOffer = description
                log.info("Session \(redacted: id) holds the offer until the call is accepted")
                return
            }
            try await answer(description, as: isAccepted ? .answer : .provisionalAnswer)
        case .answer, .provisionalAnswer:
            guard let connection, isAwaitingAnswer else {
                log.warning("Session \(redacted: id) turned away an answer to no offer")
                throw .invalidDescription
            }
            try await setRemote(description, on: connection)
            if description.kind == .answer {
                isAwaitingAnswer = false
            }
            log.info("Session \(redacted: id) took the other side's \(public: description.kind.logName)")
        }
    }

    // MARK: Remote candidates

    /// Whether `candidate` belongs to the other side's present ICE generation, as far as its line and the description
    /// tell: a candidate or description that names no generation is taken as the present one's.
    func isOfPresentGeneration(_ candidate: ICECandidate) -> Bool {
        guard let fragment = candidate.usernameFragment, let present = remoteUsernameFragment else { return true }
        return fragment == present
    }

    /// Keeps `candidate` until a description it can be added under is set: once each, and no more than
    /// ``maximumRemoteCandidates``.
    func hold(_ candidate: ICECandidate) {
        let isKept = pendingRemoteCandidates.contains {
            $0.key == candidate.key && $0.usernameFragment == candidate.usernameFragment
        }
        guard !isKept else {
            log.debug("Session \(redacted: id) has that remote candidate already")
            return
        }
        guard pendingRemoteCandidates.count < Self.maximumRemoteCandidates else {
            log.warning("""
                Session \(redacted: id) dropped a remote candidate: it keeps \(Self.maximumRemoteCandidates) already
                """)
            return
        }
        pendingRemoteCandidates.append(candidate)
        if remoteDescription == nil {
            log.debug("Session \(redacted: id) keeps a remote candidate until the other side's description")
        } else {
            log.debug("Session \(redacted: id) keeps a remote candidate until its ICE generation's description")
        }
    }

    /// Whether `candidate` is new in the present generation, and within its ``maximumRemoteCandidates``; counts it if
    /// so.
    func admit(_ candidate: ICECandidate) -> Bool {
        guard !remoteCandidateKeys.contains(candidate.key) else {
            log.debug("Session \(redacted: id) has that remote candidate already")
            return false
        }
        guard remoteCandidateKeys.count < Self.maximumRemoteCandidates else {
            log.warning("""
                Session \(redacted: id) dropped a remote candidate: it has \(Self.maximumRemoteCandidates) already
                """)
            return false
        }
        remoteCandidateKeys.insert(candidate.key)
        return true
    }
}
