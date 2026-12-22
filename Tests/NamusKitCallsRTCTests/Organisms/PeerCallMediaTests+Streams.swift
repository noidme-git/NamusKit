import Foundation
import NamusKitTesting
import Testing
@testable import NamusKitCalls
@testable import NamusKitCallsRTC
@testable import NamusKitRTC

// What a call's media hands out: its signals to one loop at a time, each taken only as the loop asks for it, and what
// happens to its calls to every reader of its events.
extension PeerCallMediaTests {
    @Test("A signalling loop cancelled as it waits, and started again, still gets every call's signals")
    func signalsOutliveACancelledReader() async throws {
        let media = makeMedia(engine)
        let reader = Task { for await _ in await media.signals() {} }
        try #require(await eventually { await !media.signalWaits.isEmpty })
        reader.cancel()
        await reader.value

        try await media.start(call(UUID(), .outgoing))
        #expect(await media.nextDescription()?.kind == .offer)
    }

    @Test("A loop waiting for a signal ends as a new loop takes over, and the new loop gets the next signal")
    func aNewLoopTakesOver() async throws {
        let media = makeMedia(engine)
        let old = Task {
            var taken = 0
            for await _ in await media.signals() {
                taken += 1
            }
            return taken
        }
        try #require(await eventually { await !media.signalWaits.isEmpty })
        var next = await media.signals().makeAsyncIterator()
        #expect(await old.value == 0)

        try await media.start(call(UUID(), .outgoing))
        #expect(await next.next()?.sessionDescription?.kind == .offer)
    }

    @Test("A loop that takes one signal and stops leaves the rest to the next loop, in order")
    func aStoppedLoopLosesOnlyWhatItTook() async throws {
        let media = makeMedia(InMemoryPeerConnectionEngine(describesCandidates: false))
        let first = UUID()
        try await media.start(call(first, .outgoing))
        // The call's offer and its two candidates wait for a loop.
        try #require(await eventually { await media.unreadSignals.count == 3 })

        for await signal in await media.signals() {
            #expect(signal.sessionDescription?.kind == .offer)
            break
        }
        var next = await media.signals().makeAsyncIterator()
        let second = UUID()
        try await media.start(call(second, .outgoing))
        let leftOver = [await next.next(), await next.next()]
        #expect(leftOver.map { $0?.callID } == [first, first])
        #expect(leftOver.allSatisfy { $0 != nil && $0?.sessionDescription == nil })
        #expect(await next.next()?.sessionDescription?.kind == .offer)
    }

    @Test("Signals that come while no loop reads wait for the next one, except a stopped call's")
    func unreadSignalsWait() async throws {
        let media = makeMedia(engine)
        let stopped = call(UUID(), .outgoing)
        let kept = call(UUID(), .outgoing)
        try await media.start(stopped)
        try await media.start(kept)
        await media.stop(stopped)

        var signals = await media.signals().makeAsyncIterator()
        let first = await signals.next()
        #expect(first?.callID == kept.id)
        #expect(first?.sessionDescription?.kind == .offer)
    }

    @Test("What a call's data channel brings, and its opening, come out of the media's events")
    func dataChannelEvents() async throws {
        let callID = UUID()
        let caller = makeMedia(engine)
        let callee = makeMedia(engine)
        let calleeEvents = await callee.events()
        let callerEvents = await caller.events()
        try await caller.start(call(callID, .outgoing))
        let offer = try #require(await caller.nextDescription())
        try await caller.session(for: callID)?.openDataChannel(DataChannelConfiguration(label: "control"))
        await callee.prepare(call(callID, .incoming))
        try await callee.receive(offer, for: callID)
        try await caller.receive(#require(await callee.nextDescription()), for: callID)
        _ = await first(in: callerEvents) { $0 == .connectionStateChanged(.connected, callID: callID) }

        try await caller.session(for: callID)?.send(Data([1, 2, 3]), on: "control")
        var seen: [PeerCallMedia.Event] = []
        for await event in calleeEvents {
            seen.append(event)
            if case .dataReceived = event { break }
        }
        #expect(seen.contains(.dataChannelChanged(label: "control", isOpen: true, callID: callID)))
        #expect(seen.contains(.pairSelected(engine.selectedPair, callID: callID)))
        #expect(seen.last == .dataReceived(Data([1, 2, 3]), label: "control", callID: callID))
    }
}
