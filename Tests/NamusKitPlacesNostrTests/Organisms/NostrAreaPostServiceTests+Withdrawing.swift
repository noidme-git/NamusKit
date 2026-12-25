import Foundation
import NamusKitNostr
import NamusKitPlaces
import NamusKitPlacesNostr
import NamusKitTesting
import Testing

/// Withdrawals as the contract wants them: answered once for their key.
extension NostrAreaPostServiceTests {
    // MARK: Withdrawing

    @Test("A withdrawal sent again with its key while the first is still signing waits for it, so one deletion goes")
    func withdrawalWithItsKeyInFlightWaitsForTheFirst() async throws {
        let post = try await harness.service().publish(ServiceSample.draft(), key: ServiceSample.writeKey("umbrella"))
            .post
        let signer = FakeSigner(ServiceSample.alice, delay: .seconds(1), clock: clock)
        let service = harness.service(signing: .single(signer))
        let key = ServiceSample.writeKey("withdraw")

        async let first: Void = service.withdraw([.post(post.id)], key: key)
        async let second: Void = service.withdraw([.post(post.id)], key: key)
        await clock.waitForSleepers(count: 1)
        clock.advance(by: .seconds(1))
        try await first
        try await second

        #expect(signer.requests.count == 1, "The deletion was made and signed once")
        #expect(await relay.receivedEvents.filter { $0.kind == .deletion }.count == 1)
    }

}
