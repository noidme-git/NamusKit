import Foundation
import NamusKitCore
import NamusKitNostr
import NamusKitPlaces
import NamusKitPlacesNostr
import NamusKitTesting
import Testing

/// Posts copied to mirrors, and where each went: the app's relay decides a publish, a mirror never does, and a
/// withdrawal reaches every relay a post was recorded on, after a relaunch too, sent again while one may take it later.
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

    @Test("A mirror the withdrawal didn't reach leaves it pending at the copies, and the same key then reaches it")
    func unreachedMirrorGetsTheSameWithdrawalAgain() async throws {
        let service = service()
        let post = try await service.publish(ServiceSample.draft(), key: ServiceSample.writeKey("umbrella")).post
        let key = ServiceSample.writeKey("withdraw")
        await mirror.setReachable(false)

        await #expect(throws: AreaPostError.copiesPending) {
            try await service.withdraw([.post(post.id)], key: key)
        }
        #expect(await mirror.storedEvents.map(\.kind) == [NoticeCodec.stored])

        await mirror.setReachable(true)
        try await service.withdraw([.post(post.id)], key: key)
        #expect(await mirror.storedEvents.map(\.kind) == [.deletion])
    }

    // MARK: What the record of a post keeps

    /// The cells of ``ServiceSample/scope(_:)`` that the one record of where a post went names.
    func cellsRecorded() throws -> [String] {
        let names = try store.contentsOfDirectory(at: "area-posts/relays")
        try #require(names.count == 1, "One post was published, so one record is kept")
        let record = try #require(try store.load("area-posts/relays/\(names[0])"))
        let text = try #require(String(bytes: record, encoding: .utf8))
        return ServiceSample.scope().cells.map(\.rawValue).filter { text.contains("\"\($0)\"") }
    }

    @Test("Signed by one key, a post's record keeps none of its cells, as no cell says who withdraws it")
    func recordUnderOneSignerKeepsNoCell() async throws {
        _ = try await service().publish(ServiceSample.draft(), key: ServiceSample.writeKey("umbrella"))

        #expect(try cellsRecorded().isEmpty)
    }

    @Test("Signed for each cell, a post's record keeps only its signer's cell, which withdraws it after a relaunch")
    func recordUnderASignerForEachCellKeepsOnlyItsCell() async throws {
        let signing = AreaSigning.perCell(length: 5) { cell in
            FakeSigner(PrivateKey(testSeed: "alice/\(cell.rawValue)"))
        }
        // Reads go to the group's first relay, which is sent nothing, so only the record says whose post it is.
        let reader = InMemoryRelay(url: URL(string: "wss://reader.example.net")!)
        let relays = RelayGroup([reader, harness.relay])
        let post = try await harness.service(signing: signing, over: relays)
            .publish(ServiceSample.draft(), key: ServiceSample.writeKey("umbrella")).post

        #expect(try cellsRecorded() == ["u4pru"])

        let relaunched = harness.service(signing: signing, over: relays)
        try await relaunched.withdraw([.post(post.id)], key: ServiceSample.writeKey("withdraw"))

        let deletion = try #require(await harness.relay.storedEvents.first)
        #expect(await harness.relay.storedEvents.map(\.kind) == [.deletion])
        #expect(deletion.author == PrivateKey(testSeed: "alice/u4pru").publicKey)
    }

    @Test("A record kept before records held deletions still reads, so its withdrawal reaches the relays it names")
    func recordWithoutDeletionsStillReads() async throws {
        let post = try await service().publish(ServiceSample.draft(), key: ServiceSample.writeKey("umbrella")).post
        let names = try store.contentsOfDirectory(at: "area-posts/relays")
        let path = "area-posts/relays/\(try #require(names.first))"
        let record = try #require(try store.load(path))
        let text = try #require(String(bytes: record, encoding: .utf8))
        let older = text.replacingOccurrences(of: ",\"deletions\":{}", with: "")
            .replacingOccurrences(of: "\"deletions\":{},", with: "")
        try #require(older != text, "The record keeps no deletion, and now doesn't name them")
        try store.save(Data(older.utf8), to: path)

        try await service(mirrors: []).withdraw([.post(post.id)], key: ServiceSample.writeKey("withdraw"))

        #expect(await mirror.storedEvents.map(\.kind) == [.deletion])
    }

    // MARK: Data wipe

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
