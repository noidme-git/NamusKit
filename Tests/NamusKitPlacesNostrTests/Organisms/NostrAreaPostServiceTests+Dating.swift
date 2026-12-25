import Foundation
import NamusKitNostr
import NamusKitPlaces
import NamusKitPlacesNostr
import NamusKitTesting
import Testing

/// Writes at one address in one second, as the contract wants them: each dated so the relays and readers keep it,
/// though relays keep the lower event ID of two versions with one date, and take with a deletion what's dated up to it;
/// and writes just after one mined for a relay, whose date mining moved on by the time it took.
extension NostrAreaPostServiceTests {
    // MARK: Dating

    @Test("A new version made in the second of the one before is dated a second after it, and the relay keeps it")
    func newVersionInTheSameSecondIsKept() async throws {
        let service = harness.service()
        var draft = ServiceSample.draft("Bicycle", persistence: .replaceable(ServiceSample.key("bicycle")))
        let first = try await service.publish(draft, key: ServiceSample.writeKey("first")).post
        draft.body = Notice(text: "Bicycle, with lights")

        let second = try await service.publish(draft, key: ServiceSample.writeKey("second")).post

        let address = try #require(second.address)
        #expect(second.creationDate == first.creationDate.addingTimeInterval(1))
        #expect(await relay.storedEvents.map { $0.id.hexEncodedString() } == [second.id.rawValue])
        #expect(try await service.posts([.address(address)]) == [second])
    }

    @Test("A withdrawal made in the second of a version dated ahead of the clock is dated with it, and takes it")
    func withdrawalTakesAVersionDatedAhead() async throws {
        let service = harness.service()
        let draft = ServiceSample.draft("Bicycle", persistence: .replaceable(ServiceSample.key("bicycle")))
        _ = try await service.publish(draft, key: ServiceSample.writeKey("first"))
        let second = try await service.publish(draft, key: ServiceSample.writeKey("second")).post
        let address = try #require(second.address)
        try #require(second.creationDate > clock.date)

        try await service.withdraw([.address(address)], key: ServiceSample.writeKey("withdraw"))

        let deletion = try #require(await relay.storedEvents.first { $0.kind == .deletion })
        #expect(deletion.createdAt == second.creationDate)
        #expect(await relay.storedEvents.map(\.kind) == [.deletion])
        #expect(try await service.posts([.address(address)]).isEmpty)
    }

    @Test("A version published in the second its address was withdrawn is dated after the withdrawal, and is kept")
    func versionAfterAWithdrawalInTheSameSecondIsKept() async throws {
        let service = harness.service()
        let draft = ServiceSample.draft("Bicycle", persistence: .replaceable(ServiceSample.key("bicycle")))
        let first = try await service.publish(draft, key: ServiceSample.writeKey("first")).post
        let address = try #require(first.address)
        try await service.withdraw([.address(address)], key: ServiceSample.writeKey("withdraw"))

        let again = try await service.publish(draft, key: ServiceSample.writeKey("again")).post

        let deletion = try #require(await relay.storedEvents.first { $0.kind == .deletion })
        #expect(again.creationDate > deletion.createdAt)
        #expect(try await service.posts([.address(address)]) == [again])
    }

    @Test("A stored post is dated when it's made, whatever was published just before it")
    func storedPostAtItsMoment() async throws {
        let service = harness.service()
        let draft = ServiceSample.draft("Bicycle", persistence: .replaceable(ServiceSample.key("bicycle")))
        _ = try await service.publish(draft, key: ServiceSample.writeKey("first"))
        _ = try await service.publish(draft, key: ServiceSample.writeKey("second"))

        let notice = try await service.publish(ServiceSample.draft(), key: ServiceSample.writeKey("notice")).post

        #expect(notice.creationDate == clock.date)
    }

    // MARK: Dating mined writes

    @Test("A withdrawal made just after a version mined for a relay is dated no earlier than the version, and takes it")
    func withdrawalTakesAMinedVersion() async throws {
        await askForWork { $0.content == "Bicycle" }
        let service = minedService()
        let draft = ServiceSample.draft("Bicycle", persistence: .replaceable(ServiceSample.key("bicycle")))
        let version = try await service.publish(draft, key: ServiceSample.writeKey("first")).post
        let address = try #require(version.address)
        try #require(miningTookItsTime, "Mining's time moved the version's date on")

        try await service.withdraw([.address(address)], key: ServiceSample.writeKey("withdraw"))

        let deletion = try #require(await relay.storedEvents.first { $0.kind == .deletion })
        #expect(deletion.createdAt >= version.creationDate)
        #expect(await relay.storedEvents.map(\.kind) == [.deletion])
        #expect(try await service.posts([.address(address)]).isEmpty)
    }

    @Test("An edit made just after a version mined for a relay is dated after the version, and the relay keeps it")
    func editAfterAMinedVersionIsKept() async throws {
        await askForWork { $0.content == "Bicycle" }
        let service = minedService()
        var draft = ServiceSample.draft("Bicycle", persistence: .replaceable(ServiceSample.key("bicycle")))
        let first = try await service.publish(draft, key: ServiceSample.writeKey("first")).post
        try #require(miningTookItsTime, "Mining's time moved the version's date on")
        draft.body = Notice(text: "Bicycle, with lights")

        let edit = try await service.publish(draft, key: ServiceSample.writeKey("second")).post

        let address = try #require(edit.address)
        #expect(edit.creationDate > first.creationDate)
        #expect(await relay.storedEvents.map { $0.id.hexEncodedString() } == [edit.id.rawValue])
        #expect(try await service.posts([.address(address)]) == [edit])
    }

    @Test("A version published just after a withdrawal mined for a relay is dated after the withdrawal, and is kept")
    func versionAfterAMinedWithdrawalIsKept() async throws {
        await askForWork { $0.kind == .deletion }
        let service = minedService()
        let draft = ServiceSample.draft("Bicycle", persistence: .replaceable(ServiceSample.key("bicycle")))
        let first = try await service.publish(draft, key: ServiceSample.writeKey("first")).post
        let address = try #require(first.address)
        try await service.withdraw([.address(address)], key: ServiceSample.writeKey("withdraw"))
        try #require(miningTookItsTime, "Mining's time moved the withdrawal's date on")

        let again = try await service.publish(draft, key: ServiceSample.writeKey("again")).post

        let deletion = try #require(await relay.storedEvents.first { $0.kind == .deletion })
        #expect(again.creationDate > deletion.createdAt)
        #expect(try await service.posts([.address(address)]) == [again])
    }

    /// The work the relay asks for in the tests of mined writes: 16 bits, given time enough to find them.
    static let work = ProofOfWork(targetBits: 16, timeLimit: .seconds(10))

    /// How long mining an event takes in the tests of mined writes: more than two seconds, so the event's date moves
    /// on by two whole seconds.
    static let miningTime = Duration.milliseconds(2_200)

    /// The service publishing to the app relay, mined to ``work`` when the relay asks for it, in ``miningTime``.
    func minedService() -> NostrAreaPostService<NoticeCodec> {
        harness.service(
            configuration: .init(relays: [ServiceSample.relayURL], proofOfWork: Self.work),
            miningOn: MiningClock(over: clock, taking: Self.miningTime)
        )
    }

    /// Has the app relay ask the events `needsWork` picks for ``work``, until they're mined to it.
    func askForWork(from needsWork: @escaping @Sendable (Event) -> Bool) async {
        await relay.setPolicy { event in
            needsWork(event) && ProofOfWork.credit(of: event) < Self.work.targetBits
                ? RelayReason("pow: difficulty \(Self.work.targetBits)") : nil
        }
    }

    /// Whether mining took ``miningTime``, which it does when its first round of tries doesn't find the work: only
    /// mining moves the test's clock here.
    var miningTookItsTime: Bool {
        clock.date > clock.startDate.addingTimeInterval(2)
    }
}
