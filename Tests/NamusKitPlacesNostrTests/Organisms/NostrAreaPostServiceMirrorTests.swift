import Foundation
import NamusKitCore
import NamusKitNostr
import NamusKitPlaces
import NamusKitPlacesNostr
import NamusKitTesting
import Testing

/// Posts copied to mirrors, and where each went: the app's relay decides a write, a mirror never does, and a
/// withdrawal reaches every relay a post was recorded on, after a relaunch too.
@Suite("Area posts reach the mirrors, and their withdrawals every relay that took them", .timeLimit(.minutes(1)))
struct NostrAreaPostServiceMirrorTests {
    let store = FaultInjectingFileStore()
    let harness: ServiceHarness
    let mirror: InMemoryRelay
    let relays: RelayGroup

    init() {
        harness = ServiceHarness(store: store)
        mirror = InMemoryRelay(url: ServiceSample.mirrorURL, now: { [clock = harness.clock] in clock.date })
        relays = RelayGroup([harness.relay, mirror])
    }

    /// The service over both relays, publishing to the app's and copying to the mirror unless `mirrors` says other.
    func service(
        mirrors: Set<URL> = [ServiceSample.mirrorURL],
        heldAnswer: RelayReason.Pattern? = nil
    ) -> NostrAreaPostService<NoticeCodec> {
        harness.service(
            over: relays,
            configuration: .init(relays: [ServiceSample.relayURL], mirrors: mirrors, heldAnswer: heldAnswer)
        )
    }

    @Test("A post goes to the app's relay, then the mirrors")
    func postGoesToTheRelayThenTheMirrors() async throws {
        let post = try await service().publish(ServiceSample.draft(), key: ServiceSample.writeKey("umbrella")).post

        #expect(await harness.relay.storedEvents.map { $0.id.hexEncodedString() } == [post.id.rawValue])
        #expect(await mirror.storedEvents.map { $0.id.hexEncodedString() } == [post.id.rawValue])
    }

    @Test("A mirror's refusal, or its silence, never fails the write", arguments: [true, false])
    func mirrorNeverFailsTheWrite(isReachable: Bool) async throws {
        await mirror.setPolicy { _ in RelayReason("blocked: not here") }
        await mirror.setReachable(isReachable)

        let publication = try await service().publish(ServiceSample.draft(), key: ServiceSample.writeKey("umbrella"))

        #expect(publication.posted != nil)
        #expect(await mirror.storedEvents.isEmpty)
    }

    @Test("A post the app's relay holds for review isn't copied to the mirrors")
    func heldPostIsntMirrored() async throws {
        await harness.relay.setPolicy { _ in RelayReason("restricted: held for review") }

        let publication = try await service(heldAnswer: ServiceSample.held)
            .publish(ServiceSample.draft(), key: ServiceSample.writeKey("umbrella"))

        #expect(publication.posted == nil)
        #expect(await mirror.receivedEvents.isEmpty)
    }

    @Test("A mirror's acceptance doesn't make a write the app's relay refused")
    func mirrorDoesntDecideTheWrite() async throws {
        await harness.relay.setPolicy { _ in RelayReason("blocked: spam") }

        await #expect(throws: AreaPostError.refused) {
            try await service().publish(ServiceSample.draft(), key: ServiceSample.writeKey("umbrella"))
        }
        #expect(await mirror.receivedEvents.isEmpty)
    }

    @Test("A withdrawal after a relaunch reaches the mirror the post went to, though the app no longer names it")
    func withdrawalReachesEveryRecordedRelay() async throws {
        let post = try await service().publish(ServiceSample.draft(), key: ServiceSample.writeKey("umbrella")).post

        let relaunched = service(mirrors: [])
        try await relaunched.withdraw([.post(post.id)], key: ServiceSample.writeKey("withdraw"))

        #expect(await harness.relay.storedEvents.map(\.kind) == [.deletion])
        #expect(await mirror.storedEvents.map(\.kind) == [.deletion])
    }

    @Test("A withdrawal reaches the mirrors, though where the post went couldn't be kept when it was published")
    func withdrawalReachesTheMirrorsWithoutARecord() async throws {
        let service = service()
        store.fail([.save], with: CoreError.outOfSpace)
        let post = try await service.publish(ServiceSample.draft(), key: ServiceSample.writeKey("umbrella")).post
        store.stopFailing()
        #expect(try store.contentsOfDirectory(at: "area-posts/relays").isEmpty)

        try await service.withdraw([.post(post.id)], key: ServiceSample.writeKey("withdraw"))

        #expect(await harness.relay.storedEvents.map(\.kind) == [.deletion])
        #expect(await mirror.storedEvents.map(\.kind) == [.deletion])
    }

    @Test("A withdrawal that can't read where its posts went is unavailable and sends nothing, so its key goes again")
    func unreadableRecordLeavesTheKeyUnanswered() async throws {
        let post = try await service().publish(ServiceSample.draft(), key: ServiceSample.writeKey("umbrella")).post
        let relaunched = service(mirrors: [])
        let key = ServiceSample.writeKey("withdraw")
        store.fail([.load], with: CoreError.deviceLocked)

        await #expect(throws: AreaPostError.unavailable) {
            try await relaunched.withdraw([.post(post.id)], key: key)
        }
        #expect(await harness.relay.receivedEvents.allSatisfy { $0.kind != .deletion })

        store.stopFailing()
        try await relaunched.withdraw([.post(post.id)], key: key)

        #expect(await harness.relay.storedEvents.map(\.kind) == [.deletion])
        #expect(await mirror.storedEvents.map(\.kind) == [.deletion])
    }

    @Test("A deletion names each post by e, each address by a, and their kinds by k, never a deletion's")
    func deletionCarriesEAndAAndK() async throws {
        let service = service()
        let stored = try await service.publish(ServiceSample.draft(), key: ServiceSample.writeKey("stored")).post
        let draft = ServiceSample.draft("Bicycle", persistence: .replaceable(ServiceSample.key("bicycle")))
        let replaceable = try await service.publish(draft, key: ServiceSample.writeKey("bicycle")).post
        let address = try #require(replaceable.address)

        try await service.withdraw([.post(stored.id), .address(address)], key: ServiceSample.writeKey("withdraw"))

        let deletion = try #require(await harness.relay.storedEvents.first { $0.kind == .deletion })
        #expect(deletion.tags(named: "e").compactMap(\.value) == [stored.id.rawValue])
        #expect(deletion.tags(named: "a").compactMap(\.value) == [address.rawValue])
        #expect(Set(deletion.tags(named: "k").compactMap(\.value)) == ["1", "30000"])
        #expect(await mirror.storedEvents.filter { $0.kind != .deletion }.isEmpty)
    }

    @Test("A mirror the withdrawal didn't reach stays recorded, and the next withdrawal of the post reaches it")
    func unreachedMirrorIsTriedAgain() async throws {
        let service = service()
        let post = try await service.publish(ServiceSample.draft(), key: ServiceSample.writeKey("umbrella")).post
        await mirror.setReachable(false)

        try await service.withdraw([.post(post.id)], key: ServiceSample.writeKey("withdraw"))
        #expect(await mirror.storedEvents.map(\.kind) == [NoticeCodec.stored])

        await mirror.setReachable(true)
        try await service.withdraw([.post(post.id)], key: ServiceSample.writeKey("withdraw again"))
        #expect(await mirror.storedEvents.map(\.kind) == [.deletion])
    }

    @Test("A data wipe erases the events being sent and where each post went")
    func dataWipeErasesWhereEachPostWent() async throws {
        let service = service()
        _ = try await service.publish(ServiceSample.draft(), key: ServiceSample.writeKey("umbrella"))
        #expect(try harness.store.contentsOfDirectory(at: "area-posts/relays").count == 1)
        var registry = Registry()

        service.register(into: &registry)
        let steps = registry.entries(of: DataWipe.Step.self)
        let report = await DataWipe(steps: steps, journal: InMemoryKeyValueStore()).run()

        let ids: Set = ["relay-pool-transport:area-posts/sending", "area-post-service:area-posts/relays"]
        #expect(Set(steps.map(\.id)) == ids)
        #expect(report.isComplete)
        #expect(try harness.store.contentsOfDirectory(at: "area-posts").isEmpty)
    }
}
