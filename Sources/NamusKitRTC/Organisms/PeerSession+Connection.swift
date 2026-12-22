import Foundation
import NamusKitCore

// A session's connection: made once, its descriptions set and tuned, its candidates filtered, its events followed.
extension PeerSession {
    // MARK: The connection

    /// The connection, made now if it isn't yet: once, however many callers wait for it.
    func openConnection(gathersAhead: Bool) async throws(RTCError) -> any PeerConnection {
        if let connection {
            return connection
        }
        let task: Task<Result<any PeerConnection, RTCError>, Never>
        if let opening {
            task = opening
        } else {
            task = Task { await self.makeConnection(gathersAhead: gathersAhead) }
            opening = task
        }
        let result = await task.value
        opening = nil
        return try result.get()
    }

    /// Makes the connection with its tracks and channels, and keeps it only once all of them are set up: a connection
    /// that fails half-way is closed, so the next attempt makes a whole one.
    func makeConnection(gathersAhead: Bool) async -> Result<any PeerConnection, RTCError> {
        let configuration = policy.configuration(gathersAhead: gathersAhead)
        let connection: any PeerConnection
        do {
            connection = try await engine.makePeerConnection(configuration)
        } catch {
            log.error("Session \(redacted: id) couldn't make its connection: \(error)")
            return .failure(error)
        }
        do {
            for kind in TrackKind.allCases where tracks.contains(kind) {
                try await connection.addTrack(kind)
            }
            for channel in channels {
                try await connection.openDataChannel(channel)
            }
        } catch {
            log.error("Session \(redacted: id) couldn't set up its tracks and channels: \(error)")
            await connection.close()
            return .failure(error)
        }
        guard !isClosed else {
            await connection.close()
            return .failure(.connectionClosed)
        }
        if let existing = self.connection {
            await connection.close()
            return .success(existing)
        }
        self.connection = connection
        gathering = GatheringWait(
            iceServers: configuration.iceServers,
            isPooled: gathersAhead,
            relaysOnly: configuration.transportPolicy == .relayOnly
        )
        gatheringStartedAt = gathersAhead ? stopwatch.elapsed : nil
        eventTask = Task { [weak self] in
            for await event in connection.events {
                guard let session = self else { return }
                await session.handle(event)
            }
        }
        log.debug("""
            Session \(redacted: id) made its connection with \(configuration.iceServers.count) servers, \
            gathering ahead \(gathersAhead)
            """)
        await applySending()
        return .success(connection)
    }

    /// Answers `offer` as `kind`. An offer that restarts ICE, with a new username fragment after one was set, restarts
    /// it here too: WebRTC gathers the answer's candidates on new sockets, so they're decided and waited for afresh.
    func answer(_ offer: SessionDescription, as kind: SessionDescription.Kind) async throws(RTCError) {
        let connection = try await openConnection(gathersAhead: false)
        let restartsICE = remoteDescription != nil && SDPLines(offer.sdp).usernameFragment != remoteUsernameFragment
        try await setRemote(offer, on: connection)
        if restartsICE {
            log.info("Session \(redacted: id) answers an offer that restarts ICE")
            startGatheringAgain()
        }
        try await makeAnswer(on: connection, as: kind)
    }

    /// Makes an answer as `kind` and sends it; a provisional one is dropped if the call was accepted meanwhile, as
    /// the final answer goes instead.
    func makeAnswer(on connection: any PeerConnection, as kind: SessionDescription.Kind) async throws(RTCError) {
        let answer: SessionDescription
        do {
            answer = try await connection.makeAnswer()
        } catch {
            log.error("Session \(redacted: id) couldn't make an answer: \(error)")
            throw error
        }
        let outgoing = try await setLocal(SessionDescription(kind: kind, sdp: answer.sdp), on: connection)
        if kind == .provisionalAnswer, isAcceptPending {
            log.debug("Session \(redacted: id) dropped its provisional answer: the final one goes instead")
            return
        }
        log.info("Session \(redacted: id) made its \(public: kind.logName)")
        send(outgoing)
    }

    /// Sets this side's description, waits for the candidates it should carry, and gives it back as it would go out;
    /// ``send(_:)`` sends it.
    func setLocal(
        _ description: SessionDescription,
        on connection: any PeerConnection
    ) async throws(RTCError) -> SessionDescription {
        let tuned = tuner.tunedLocal(description)
        // Candidates gathered while it's set wait for it, as it may carry them; if it can't be set, the description
        // out there already is still the other side's, and trickling goes on after it.
        let trickledAfter = sentCandidateKeys
        sentCandidateKeys = nil
        do {
            try await connection.setLocalDescription(tuned)
        } catch {
            log.error("Session \(redacted: id) couldn't set its \(public: description.kind.logName): \(error)")
            if let trickledAfter {
                sentCandidateKeys = trickleHeldCandidates(after: trickledAfter)
            }
            throw error
        }
        let setAt = stopwatch.elapsed
        if gatheringStartedAt == nil {
            gatheringStartedAt = setAt
        }
        if policy.bundlesCandidates {
            await waitForCandidates(setAt: setAt)
        }
        let current = await connection.localDescription() ?? tuned
        return withOfferedCandidates(current)
    }

    /// Waits until the description has what the call needs, or its time is up (``GatheringWait``).
    func waitForCandidates(setAt: Duration) async {
        while !isClosed, let gathering {
            let now = stopwatch.elapsed
            let start = gatheringStartedAt ?? setAt
            let wait = gathering.wait(
                elapsed: now - start,
                quiet: now - (lastCandidateAt ?? start),
                sinceDescription: now - setAt
            )
            guard wait > .zero else { break }
            do {
                try await stopwatch.sleep(for: min(wait, GatheringWait.settleTime))
            } catch {
                break
            }
        }
        log.debug("Session \(redacted: id) waited \(stopwatch.elapsed - setAt) for its candidates")
    }

    /// `description` with only the candidates the connection offers, in the policy's order.
    func withOfferedCandidates(_ description: SessionDescription) -> SessionDescription {
        var document = SDPLines(description.sdp)
        var left = 0
        document.rewriteCandidates { lines in
            let candidates = lines.compactMap { try? ICECandidate(line: $0) }
            left += lines.count - candidates.count
            let offered = candidates.filter { candidate in
                let verdict = filter.verdict(for: candidate)
                if verdict != .kept {
                    left += 1
                }
                return verdict == .kept
            }
            return policy.ordered(offered).map(\.line)
        }
        if left > 0 {
            log.debug("Session \(redacted: id) left \(left) candidates out of its description")
        }
        return SessionDescription(kind: description.kind, sdp: document.text)
    }

    /// Sends `description`, then the candidates gathered meanwhile that it doesn't carry, each on its own: no candidate
    /// goes before the description it was gathered for.
    func send(_ description: SessionDescription) {
        guard !isClosed else { return }
        signalContinuation.yield(.description(description))
        let carried = SDPLines(description.sdp).candidateLines.compactMap { try? ICECandidate(line: $0.line) }
        sentCandidateKeys = trickleHeldCandidates(after: Set(carried.map(\.key)))
        log.debug("Session \(redacted: id) sends \(carried.count) candidates in its description")
    }

    /// Signals the candidates held while a description was being prepared that the other side lacks, in the policy's
    /// order, after what it has by key in `sent`.
    ///
    /// - Returns: The keys of the candidates the other side has now.
    func trickleHeldCandidates(after sent: Set<String>) -> Set<String> {
        var sent = sent
        let held = policy.ordered(heldCandidates)
        heldCandidates = []
        for candidate in held where sent.insert(candidate.key).inserted {
            signalContinuation.yield(.candidate(candidate))
        }
        return sent
    }

    func startGatheringAgain() {
        filter.startDescription()
        gathering = GatheringWait(
            iceServers: policy.serversInUse,
            isPooled: false,
            relaysOnly: policy.transportPolicy == .relayOnly
        )
        gatheringStartedAt = nil
        lastCandidateAt = nil
        heldCandidates = []
        log.debug("Session \(redacted: id) gathers again for an ICE restart")
    }

    /// Sets the other side's description. One with a new ICE username fragment starts a new remote generation: the
    /// candidates taken and their count start again, those kept for it are added, and the replaced generation's are
    /// dropped as they come.
    func setRemote(_ description: SessionDescription, on connection: any PeerConnection) async throws(RTCError) {
        do {
            try await connection.setRemoteDescription(tuner.tunedRemote(description))
        } catch {
            log.error("""
                Session \(redacted: id) couldn't set the other side's \(public: description.kind.logName): \(error)
                """)
            throw error
        }
        let fragment = SDPLines(description.sdp).usernameFragment
        if remoteDescription != nil, fragment != remoteUsernameFragment {
            log.debug("Session \(redacted: id) takes the other side's new ICE generation")
            remoteCandidateKeys = []
            // A replaced generation has no candidates kept: they're dropped as they come (receive(_:)).
            if let previous = remoteUsernameFragment {
                retiredRemoteFragments.append(previous)
                retiredRemoteFragments.removeFirst(
                    max(0, retiredRemoteFragments.count - Self.maximumRetiredGenerations)
                )
            }
            retiredRemoteFragments.removeAll { $0 == fragment }
        }
        remoteUsernameFragment = fragment
        remoteDescription = description
        await applyEncodings()
        let ready = pendingRemoteCandidates.filter { isOfPresentGeneration($0) }
        pendingRemoteCandidates.removeAll { isOfPresentGeneration($0) }
        if !ready.isEmpty {
            log.debug("Session \(redacted: id) adds the \(ready.count) remote candidates it kept")
        }
        for candidate in ready where admit(candidate) {
            await add(candidate, to: connection)
        }
    }

    func add(_ candidate: ICECandidate, to connection: any PeerConnection) async {
        do {
            try await connection.addRemoteCandidate(candidate)
            log.debug("""
                Session \(redacted: id) added a remote \(public: candidate.kind.logName) \
                \(public: candidate.addressFamily?.logName ?? "hidden") candidate
                """)
        } catch {
            log.warning("Session \(redacted: id)'s connection refused a remote candidate: \(error)")
        }
    }

    /// Sets the senders' encodings for the tier and the other side's decoder, once its description is in.
    func applyEncodings() async {
        guard let connection, let remoteDescription else { return }
        let audio = tuner.audioEncoding(for: remoteDescription)
        do {
            try await connection.setAudioEncoding(audio)
            log.debug("""
                Session \(redacted: id) sends voice at \(audio.bitrate) bps in \(audio.packetTime) packets: \
                redundant \(audio.sendsRedundantAudio), wideband \(audio.prefersWideband), \
                deep redundancy \(audio.usesDeepRedundancy)
                """)
        } catch {
            log.warning("Session \(redacted: id) couldn't set its audio encoding: \(error)")
        }
        guard tracks.contains(.video) else { return }
        guard let video = tuner.preferences.tier.video else {
            log.notice("Session \(redacted: id) pauses its video at the \(public: tuner.preferences.tier.logName) tier")
            return
        }
        do {
            try await connection.setVideoEncoding(video)
            log.debug("Session \(redacted: id) sends video at \(video.bitrate) bps, \(video.width)x\(video.height)")
        } catch {
            log.warning("Session \(redacted: id) couldn't set its video encoding: \(error)")
        }
    }

    /// Whether each track sends: none before a callee's call is accepted or while it's held, the video not at a tier
    /// without it, and nothing the app paused.
    func applySending() async {
        guard let connection else { return }
        for kind in TrackKind.allCases where tracks.contains(kind) {
            let tierAllows = kind == .audio || tuner.preferences.tier.video != nil
            let isEnabled = isAccepted && !isHeld && tierAllows && !pausedTracks.contains(kind)
            await connection.setSending(kind, isEnabled: isEnabled)
        }
    }

    // MARK: Events

    func handle(_ event: PeerConnectionEvent) {
        guard !isClosed else { return }
        switch event {
        case .candidateGathered(let candidate):
            gathered(candidate)
        case .gatheringStateChanged(let state):
            log.debug("Session \(redacted: id) gathering is \(public: state.logName)")
        case .connectionStateChanged(let state):
            changed(to: state)
        case .pairSelected(let pair):
            selected(pair)
        case .dataChannelChanged(let label, let isOpen):
            log.debug("Session \(redacted: id) has a data channel \(public: isOpen ? "open" : "closed")")
            continuation.yield(.dataChannelChanged(label: label, isOpen: isOpen))
        case .dataReceived(let data, let label):
            log.debug("Session \(redacted: id) received \(data.count) bytes on a data channel")
            continuation.yield(.dataReceived(data, label: label))
        }
    }

    func changed(to state: ConnectionState) {
        guard state != connectionState else { return }
        connectionState = state
        if state == .connected {
            hasConnected = true
        }
        let level: LogLevel = switch state {
        case .connected: .info
        case .disconnected: .warning
        case .failed: .error
        case .new, .connecting, .closed: .debug
        }
        log.write("Session \(redacted: id) is \(public: state.logName)", at: level)
        continuation.yield(.connectionStateChanged(state))
    }

    func selected(_ pair: CandidatePair) {
        self.pair = pair
        pairSelectedAt = stopwatch.elapsed
        log.info("""
            Session \(redacted: id) selected a \(public: pair.path.logName) \
            \(public: pair.addressFamily?.logName ?? "hidden") pair
            """)
        continuation.yield(.pairSelected(pair))
    }

    func gathered(_ candidate: ICECandidate) {
        let verdict = filter.verdict(for: candidate)
        let family = candidate.addressFamily?.logName ?? "hidden"
        guard verdict == .kept else {
            log.debug("""
                Session \(redacted: id) left out a \(public: candidate.kind.logName) \(public: family) candidate \
                (\(public: verdict.logName))
                """)
            return
        }
        gathering?.add(candidate)
        lastCandidateAt = stopwatch.elapsed
        log.debug("Session \(redacted: id) gathered a \(public: candidate.kind.logName) \(public: family) candidate")
        if var sent = sentCandidateKeys {
            if sent.insert(candidate.key).inserted {
                sentCandidateKeys = sent
                signalContinuation.yield(.candidate(candidate))
            }
        } else {
            heldCandidates.append(candidate)
        }
    }
}
