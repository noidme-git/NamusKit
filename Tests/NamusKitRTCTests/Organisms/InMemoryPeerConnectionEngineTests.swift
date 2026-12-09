import Foundation
import Testing
@testable import NamusKitRTC

@Suite(.timeLimit(.minutes(1)))
struct InMemoryPeerConnectionEngineTests {
    let engine = InMemoryPeerConnectionEngine()

    @Test("Two connections with each other's descriptions connect, once, and select the engine's pair")
    func linksTwoConnections() async throws {
        let configuration = PeerConnectionConfiguration()
        let first = try #require(try await engine.makePeerConnection(configuration) as? InMemoryPeerConnection)
        let second = try #require(try await engine.makePeerConnection(configuration) as? InMemoryPeerConnection)
        let offer = try await first.makeOffer(restartsICE: false)
        try await first.setLocalDescription(offer)
        try await second.setRemoteDescription(offer)
        let answer = try await second.makeAnswer()
        try await second.setLocalDescription(answer)
        try await first.setRemoteDescription(answer)
        try await first.setRemoteDescription(answer)

        var events = first.events.makeAsyncIterator()
        var connectedCount = 0
        var pairs: [CandidatePair] = []
        first.emit(.gatheringStateChanged(.new))
        while let event = await next(&events), event != .gatheringStateChanged(.new) {
            if event == .connectionStateChanged(.connected) { connectedCount += 1 }
            if case .pairSelected(let pair) = event { pairs.append(pair) }
        }
        #expect(connectedCount == 1)
        #expect(pairs == [engine.selectedPair])
    }

    @Test("Its local description carries the candidates it gathered")
    func describesItsCandidates() async throws {
        let connection = try await engine.makePeerConnection(PeerConnectionConfiguration())
        #expect(await connection.localDescription() == nil)
        try await connection.setLocalDescription(connection.makeOffer(restartsICE: false))
        let sdp = try #require(await connection.localDescription()).sdp
        #expect(SDP.lines(sdp).filter { $0.hasPrefix("a=candidate:") }.count == engine.candidates.count)
    }

    @Test("An answer needs an offer; a closed connection refuses everything")
    func refusals() async throws {
        let connection = try await engine.makePeerConnection(PeerConnectionConfiguration())
        await #expect(throws: RTCError.invalidDescription) { try await connection.makeAnswer() }
        await connection.close()
        await #expect(throws: RTCError.connectionClosed) { try await connection.makeOffer(restartsICE: false) }
    }

    @Test("A failure set for an operation happens once")
    func failsOnce() async throws {
        engine.failNext(.statistics, with: .engineFailed(code: 9))
        let connection = try await engine.makePeerConnection(PeerConnectionConfiguration())
        await #expect(throws: RTCError.engineFailed(code: 9)) { try await connection.statistics() }
        #expect(try await connection.statistics().isEmpty)
    }
}
