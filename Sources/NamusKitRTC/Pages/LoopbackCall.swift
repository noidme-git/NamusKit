import Foundation
import NamusKitCore

/// A call between two sessions on one device, over ``InMemoryPeerConnectionEngine``: a runnable example of the whole
/// exchange, with no WebRTC binary, network or sound.
///
/// Each side's ``PeerSession/signals`` are carried to the other, in order, as an app's signalling carries them:
/// descriptions and candidates both ways. The caller offers; the callee rings, answers provisionally as a contact's call
/// may, and is accepted; a data channel carries a message. Run it to see the kit's logs for a call, or read it as the
/// shape of an app's signalling code.
///
/// ```swift
/// let pair = try await LoopbackCall.run(log: log)
/// ```
public enum LoopbackCall {
    /// Runs the call to the moment both sides connect and a message crosses, then closes them. A call that hasn't
    /// carried its message within `timeout` is closed, so the example never waits for ever.
    ///
    /// - Parameters:
    ///   - timeout: How long the call has to connect and carry its message.
    ///   - clock: The clock that times the call.
    ///   - log: Where the call writes: the example under "rtc.example", the sessions under "rtc.session".
    /// - Returns: The pair the caller's media goes over, or nil when the call didn't connect in time.
    public static func run(
        timeout: Duration = .seconds(10),
        clock: some Clock<Duration> = ContinuousClock(),
        log: Log = .disabled
    ) async throws(RTCError) -> CandidatePair? {
        var configured = log
        configured.category = "rtc.example"
        let exampleLog = configured
        let stopwatch = Stopwatch(clock)
        let engine = InMemoryPeerConnectionEngine()
        // Descriptions go at once, and candidates follow them on their own, as trickle ICE has them.
        let policy = ICEPolicy(bundlesCandidates: false)
        let caller = PeerSession(engine: engine, role: .caller, policy: policy, clock: clock, log: log)
        let callee = PeerSession(engine: engine, role: .callee(.contact), policy: policy, clock: clock, log: log)
        exampleLog.info("The loopback call starts")

        // The app's signalling: what each side signals reaches the other, in order.
        let carrying = [
            Task { await carry(caller.signals, to: callee, log: exampleLog) },
            Task { await carry(callee.signals, to: caller, log: exampleLog) }
        ]
        // The bound: closing both sides ends every wait below.
        let deadline = Task {
            try? await stopwatch.sleep(for: timeout)
            guard !Task.isCancelled else { return }
            exampleLog.warning("The loopback call ran out of time")
            await caller.close()
            await callee.close()
        }

        let pair: CandidatePair?
        do {
            pair = try await call(from: caller, to: callee, log: exampleLog)
        } catch {
            exampleLog.error("The loopback call failed: \(error)")
            deadline.cancel()
            await caller.close()
            await callee.close()
            throw error
        }
        deadline.cancel()
        await caller.close()
        await callee.close()
        for task in carrying {
            await task.value
        }
        exampleLog.info("The loopback call ended")
        return pair
    }

    /// The call itself: offer, accept, wait for the channel, and send a message across it.
    private static func call(
        from caller: PeerSession,
        to callee: PeerSession,
        log: Log
    ) async throws(RTCError) -> CandidatePair? {
        try await caller.openDataChannel(DataChannelConfiguration(label: "example"))
        await callee.prepareWhileRinging()
        try await caller.makeOffer()
        try await callee.accept()
        log.debug("The loopback call sent its offer, and the callee accepted")

        let message = Task<Data?, Never> {
            for await event in callee.events {
                if case .dataReceived(let data, _) = event {
                    return data
                }
            }
            return nil
        }
        var isOpen = false
        for await event in caller.events {
            if case .dataChannelChanged(_, true) = event {
                isOpen = true
                break
            }
        }
        guard isOpen else {
            message.cancel()
            log.notice("The loopback call closed before its channel opened")
            return nil
        }
        log.debug("The loopback call connected, and its channel opened")
        try await caller.send(Data("hello".utf8), on: "example")
        let received = await message.value
        log.info("The loopback call carried \(received?.count ?? 0) bytes")
        return await caller.pair
    }

    /// Carries what one side signals to the other, as an app's signalling would.
    private static func carry(_ signals: AsyncStream<PeerSession.Signal>, to session: PeerSession, log: Log) async {
        for await signal in signals {
            switch signal {
            case .description(let description):
                do {
                    try await session.receive(description)
                } catch {
                    log.warning("The loopback call couldn't hand over a description: \(error)")
                }
            case .candidate(let candidate):
                await session.receive(candidate)
            }
        }
    }
}
