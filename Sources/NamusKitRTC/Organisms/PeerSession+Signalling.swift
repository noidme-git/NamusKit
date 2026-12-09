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
            log.notice("""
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

    /// The person accepted the call: the session starts sending, and answers the other side's offer if it held it.
    ///
    /// - Returns: The answer to send: the first for a stranger's call, whose offer was held; the final one for a
    ///   contact's call answered provisionally while it rang; nil when no offer has come yet, or for a caller.
    public func accept() async throws(RTCError) -> SessionDescription? {
        guard case .callee = role, !isClosed else {
            log.debug("Session \(redacted: id) has nothing to accept")
            return nil
        }
        guard !isAccepted else {
            log.debug("Session \(redacted: id) is accepted already")
            return nil
        }
        isAccepted = true
        log.info("Session \(redacted: id) was accepted")
        let answer: SessionDescription?
        if let offer = heldOffer {
            heldOffer = nil
            answer = try await answering(offer, as: .answer)
        } else if let connection, remoteDescription?.kind == .offer {
            answer = try await makeAnswer(on: connection, as: .answer)
        } else {
            answer = nil
        }
        await applySending()
        return answer
    }

    // MARK: Descriptions

    /// Makes an offer: the first of a call, a renegotiation, or an ICE restart.
    ///
    /// - Parameter restartsICE: Whether the offer restarts ICE, gathering new candidates on new sockets.
    /// - Returns: The offer to send, with the candidates gathered for it so far.
    public func makeOffer(restartsICE: Bool = false) async throws(RTCError) -> SessionDescription {
        guard !isClosed else { throw .connectionClosed }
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
        log.info("Session \(redacted: id) made an offer\(public: restartsICE ? " that restarts ICE" : "")")
        return outgoing
    }

    /// Takes a description from the other side.
    ///
    /// An offer is answered, unless it's a ringing call's that may not connect before it's accepted: a stranger's
    /// offer is held until ``accept()``. A contact's ringing call answers provisionally, so it connects while it rings.
    /// An answer, provisional or final, is set.
    ///
    /// - Returns: The answer to send, or nil.
    /// - Throws: ``RTCError/invalidDescription`` for a description that's empty, too large or not SDP, or an answer
    ///   without an offer; the engine's errors.
    public func receive(_ description: SessionDescription) async throws(RTCError) -> SessionDescription? {
        guard !isClosed else { throw .connectionClosed }
        guard description.isAcceptable else {
            log.warning("Session \(redacted: id) turned away a description it can't take")
            throw .invalidDescription
        }
        switch description.kind {
        case .offer:
            if case .callee(let trust) = role, !isAccepted, !policy.mayGatherWhileRinging(for: trust) {
                heldOffer = description
                log.info("Session \(redacted: id) holds the offer until the call is accepted")
                return nil
            }
            return try await answering(description, as: isAccepted ? .answer : .provisionalAnswer)
        case .answer, .provisionalAnswer:
            guard let connection else {
                log.warning("Session \(redacted: id) turned away an answer to no offer")
                throw .invalidDescription
            }
            try await setRemote(description, on: connection)
            log.info("Session \(redacted: id) took the other side's \(public: description.kind.logName)")
            return nil
        }
    }

    /// Takes a candidate from the other side. One that comes before the other side's description is kept until it's
    /// set; one that came before is ignored, as are any past ``maximumRemoteCandidates``.
    public func receive(_ candidate: ICECandidate) async {
        guard !isClosed else { return }
        guard !remoteCandidateKeys.contains(candidate.key) else {
            log.debug("Session \(redacted: id) has that remote candidate already")
            return
        }
        guard remoteCandidateKeys.count < Self.maximumRemoteCandidates else {
            log.warning("""
                Session \(redacted: id) dropped a remote candidate: it has \(Self.maximumRemoteCandidates) already
                """)
            return
        }
        remoteCandidateKeys.insert(candidate.key)
        guard let connection, remoteDescription != nil else {
            pendingRemoteCandidates.append(candidate)
            log.debug("Session \(redacted: id) keeps a remote candidate until the other side's description")
            return
        }
        await add(candidate, to: connection)
    }

    // MARK: Recovery

    /// Gets a lost connection going again, or one that didn't come up: the caller offers again, on the same ICE session
    /// while the connection is still checking pairs, with an ICE restart once it had connected or ICE has failed. It
    /// first waits for a pair selected lately to settle, and makes no offer if the connection came up meanwhile.
    ///
    /// Only the caller recovers; a callee asks the caller to, through the app's signalling. Call it again after
    /// ``RecoveryPolicy/retryDelay(afterAttempt:)`` if the connection isn't back.
    ///
    /// - Returns: The offer to send, or nil when there's nothing to recover or this side doesn't recover.
    public func recover() async throws(RTCError) -> SessionDescription? {
        guard role == .caller else {
            log.debug("Session \(redacted: id) leaves recovery to the caller")
            return nil
        }
        guard connection != nil, !isClosed, connectionState != .connected else {
            log.debug("Session \(redacted: id) has nothing to recover: it's \(public: connectionState.logName)")
            return nil
        }
        let due = stopwatch.elapsed
        let earliest = recovery.earliestRecovery(due: due, pairSelected: pairSelectedAt)
        if earliest > due {
            log.debug("Session \(redacted: id) lets its new pair settle for \(earliest - due) before it recovers")
            do {
                try await stopwatch.sleep(until: earliest)
            } catch {
                return nil
            }
            guard !isClosed, connectionState != .connected else {
                log.debug("Session \(redacted: id) connected while its pair settled: nothing to recover")
                return nil
            }
        }
        let way = recovery.recovery(hasConnected: hasConnected, iceFailed: connectionState == .failed)
        recoveryAttempts += 1
        log.warning("Session \(redacted: id) recovers, attempt \(recoveryAttempts): \(public: way.logName)")
        return try await makeOffer(restartsICE: way == .restartICE)
    }
}
