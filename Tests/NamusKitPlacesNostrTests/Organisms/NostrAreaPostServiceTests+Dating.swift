import Foundation
import NamusKitNostr
import NamusKitPlaces
import NamusKitPlacesNostr
import NamusKitTesting
import Testing

/// Writes at one address in one second, as the contract wants them: each dated so the relays and readers keep it,
/// though relays keep the lower event ID of two versions with one date, and take with a deletion what's dated up to it.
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
}
