import Foundation
import NamusKitCore

// A session's media, data channels, quality and closing.
extension PeerSession {
    // MARK: Media

    /// Moves the session to another tier: the senders' encodings change now. A change of packet time reaches the other
    /// side with the next offer or answer.
    public func setTier(_ tier: QualityTier) async {
        guard tier != tuner.preferences.tier else { return }
        tuner.preferences.tier = tier
        log.notice("Session \(redacted: id) moves to the \(public: tier.logName) tier")
        await applyEncodings()
        await applySending()
    }

    /// Starts or stops sending `kind`, keeping its track: mute, or pause the video. Before a callee's call is
    /// accepted, and while the call is held, nothing is sent either way.
    public func setSending(_ kind: TrackKind, isEnabled: Bool) async {
        if isEnabled {
            pausedTracks.remove(kind)
        } else {
            pausedTracks.insert(kind)
        }
        log.info("Session \(redacted: id) turned \(public: kind.logName) sending \(public: isEnabled ? "on" : "off")")
        await applySending()
    }

    /// Holds the call, sending nothing whatever's paused, or resumes it: what's paused stays paused.
    public func setHeld(_ isHeld: Bool) async {
        guard isHeld != self.isHeld else { return }
        self.isHeld = isHeld
        log.info("Session \(redacted: id) is \(public: isHeld ? "held" : "resumed")")
        await applySending()
    }

    /// Adds a track that sends `kind`, as a voice call turns into a video call. The caller then makes an offer for the
    /// other side to hear of it.
    public func addTrack(_ kind: TrackKind) async throws(RTCError) {
        guard !tracks.contains(kind) else { return }
        tracks.insert(kind)
        log.info("Session \(redacted: id) adds a \(public: kind.logName) track")
        guard let connection else { return }
        do {
            try await connection.addTrack(kind)
        } catch {
            tracks.remove(kind)
            log.error("Session \(redacted: id) couldn't add a \(public: kind.logName) track: \(error)")
            throw error
        }
        await applyEncodings()
        await applySending()
    }

    /// Removes the track that sends `kind`. The caller then makes an offer for the other side to hear of it.
    public func removeTrack(_ kind: TrackKind) async {
        guard tracks.remove(kind) != nil else { return }
        log.info("Session \(redacted: id) removes its \(public: kind.logName) track")
        await connection?.removeTrack(kind)
    }

    // MARK: Data

    /// Opens a data channel: now if the connection is made, otherwise as it's made, so the first offer carries it.
    public func openDataChannel(_ configuration: DataChannelConfiguration) async throws(RTCError) {
        guard !isClosed else { throw .connectionClosed }
        channels.append(configuration)
        log.info("Session \(redacted: id) opens a data channel")
        guard let connection else { return }
        do {
            try await connection.openDataChannel(configuration)
        } catch {
            log.error("Session \(redacted: id) couldn't open a data channel: \(error)")
            throw error
        }
    }

    /// Sends `data` on the open channel with `label`.
    public func send(_ data: Data, on label: String) async throws(RTCError) {
        guard let connection, !isClosed else { throw .dataChannelNotOpen }
        do {
            try await connection.send(data, on: label)
        } catch {
            log.warning("Session \(redacted: id) couldn't send \(data.count) bytes on a data channel: \(error)")
            throw error
        }
        log.debug("Session \(redacted: id) sent \(data.count) bytes on a data channel")
    }

    // MARK: Quality and closing

    /// How the call is doing now, from the connection's statistics; an empty reading before the connection is made.
    public func quality() async throws(RTCError) -> CallQuality {
        guard !isClosed else { throw .connectionClosed }
        guard let connection else { return CallQuality() }
        let entries: [StatisticsEntry]
        do {
            entries = try await connection.statistics()
        } catch {
            log.warning("Session \(redacted: id) couldn't read its statistics: \(error)")
            throw error
        }
        let quality = CallQuality(statistics: entries)
        log.debug("""
            Session \(redacted: id) reads its quality: path \(public: quality.pair?.path.logName ?? "none"), \
            round trip \(quality.roundTrip ?? .zero)
            """)
        return quality
    }

    /// Closes the connection, its tracks and channels, and finishes ``events``. Closing twice does nothing.
    public func close() async {
        guard !isClosed else { return }
        isClosed = true
        eventTask?.cancel()
        eventTask = nil
        opening?.cancel()
        heldOffer = nil
        pendingRemoteCandidates = []
        let connection = self.connection
        self.connection = nil
        await connection?.close()
        if connectionState != .closed {
            connectionState = .closed
            continuation.yield(.connectionStateChanged(.closed))
        }
        continuation.finish()
        signalContinuation.finish()
        log.info("Session \(redacted: id) closed")
    }
}
