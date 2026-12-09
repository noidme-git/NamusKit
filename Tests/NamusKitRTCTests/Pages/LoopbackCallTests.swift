import NamusKitTesting
import Testing
@testable import NamusKitRTC

@Suite(.timeLimit(.minutes(1)))
struct LoopbackCallTests {
    @Test("The example call connects directly over IPv6 and carries its message")
    func runs() async throws {
        let pair = try await LoopbackCall.run(clock: ManualClock())
        #expect(pair == CandidatePair(local: .host, remote: .host, addressFamily: .ipv6))
        #expect(pair?.path == .direct)
    }
}
