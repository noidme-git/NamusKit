import Foundation
import NamusKitNostr
import NamusKitPlaces
import NamusKitPlacesNostr
import NamusKitTesting
import Testing

/// Withdrawals as the contract and the relays want them: answered once for their key, and mined when a relay asks.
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

    @Test("A relay that asks for proof of work on deletions gets the withdrawal mined to it")
    func proofOfWorkMetOnAWithdrawal() async throws {
        await relay.setPolicy { event in
            event.kind == .deletion && ProofOfWork.credit(of: event) < 8 ? RelayReason("pow: difficulty 8") : nil
        }
        let work = ProofOfWork(targetBits: 8)
        let service = harness.service(configuration: .init(relays: [ServiceSample.relayURL], proofOfWork: work))
        let post = try await service.publish(ServiceSample.draft(), key: ServiceSample.writeKey("umbrella")).post

        try await service.withdraw([.post(post.id)], key: ServiceSample.writeKey("withdraw"))

        let deletion = try #require(await relay.storedEvents.first)
        #expect(await relay.storedEvents.map(\.kind) == [.deletion])
        #expect(deletion.tags(named: "e").compactMap(\.value) == [post.id.rawValue])
        #expect(ProofOfWork.credit(of: deletion) >= 8)
    }
}
