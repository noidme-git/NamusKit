import Foundation
import NamusKitCore

/// A call between two sessions on one device, over ``InMemoryPeerConnectionEngine``: a runnable example of the whole
/// exchange, with no WebRTC binary, network or sound.
///
/// The caller offers, the callee rings, answers provisionally as a contact's call may, and is accepted; candidates go
/// both ways as signalling would carry them; a data channel carries a message. Run it to see the kit's logs for a call,
/// or read it as the shape of an app's signalling code.
///
/// ```swift
/// let pair = try await LoopbackCall.run(log: log)
/// ```
public enum LoopbackCall {
    /// Runs the call to the moment both sides connect and a message crosses, then closes them.
    ///
    /// - Parameter log: Where the call writes: the example under "rtc.example", the sessions under "rtc.session".
    /// - Returns: The pair the caller's media goes over.
    public static func run(log: Log = .disabled) async throws(RTCError) -> CandidatePair? {
        var exampleLog = log
        exampleLog.category = "rtc.example"
        let engine = InMemoryPeerConnectionEngine()
        let caller = PeerSession(engine: engine, role: .caller, log: log)
        let callee = PeerSession(engine: engine, role: .callee(.contact), log: log)
        exampleLog.info("The loopback call starts")

        try await caller.openDataChannel(DataChannelConfiguration(label: "example"))
        let offer = try await caller.makeOffer()
        await callee.prepareWhileRinging()
        if let provisional = try await callee.receive(offer) {
            _ = try await caller.receive(provisional)
        }
        if let answer = try await callee.accept() {
            _ = try await caller.receive(answer)
        }
        exampleLog.debug("The loopback call exchanged its descriptions")

        let message = Task<Data?, Never> {
            for await event in callee.events {
                if case .dataReceived(let data, _) = event {
                    return data
                }
            }
            return nil
        }
        for await event in caller.events {
            if case .dataChannelChanged(_, true) = event {
                break
            }
        }
        try await caller.send(Data("hello".utf8), on: "example")
        let received = await message.value
        exampleLog.info("The loopback call carried \(received?.count ?? 0) bytes")

        let pair = await caller.pair
        await caller.close()
        await callee.close()
        exampleLog.info("The loopback call ended")
        return pair
    }
}
