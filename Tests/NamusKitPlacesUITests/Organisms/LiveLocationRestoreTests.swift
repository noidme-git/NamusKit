import Foundation
import NamusKitCore
import NamusKitPlaces
import NamusKitTesting
import Observation
import Synchronization
import Testing
@testable import NamusKitPlacesUI

@MainActor
@Suite("Carrying shares on after a relaunch", .timeLimit(.minutes(1)))
struct LiveLocationRestoreTests {
    let world = World()

    func save(_ shares: [SavedShare]) throws {
        world.store.save(try SavedShares.encode(shares), to: "places-ui.live-shares")
    }

    func savedShare(endingIn seconds: TimeInterval, nextSequence: Int = 5) -> SavedShare {
        SavedShare(
            id: UUID(),
            recipient: "chat-a",
            precision: .exact,
            startDate: world.clock.date.addingTimeInterval(-600),
            endDate: world.clock.date.addingTimeInterval(seconds),
            nextSequence: nextSequence
        )
    }

    @Test("A saved share carries on with its identifier, end date and numbering")
    func restore() async throws {
        let saved = savedShare(endingIn: 1_200)
        try save([saved])
        world.report(Spot.home)
        let model = world.sharing()
        await model.restore()
        #expect(model.shares.map(\.id) == [saved.id])
        #expect(model.shares.first?.phase == .sharing)
        #expect(model.shares.first?.endDate == saved.endDate)
        let sent = try #require(world.sender.sent.first)
        #expect(sent.share == saved.id)
        #expect(sent.update.sequence == 5 + SavedShares.sequenceReserve)
        #expect(sent.update.endDate == saved.endDate)

        await model.restore()
        #expect(world.sender.sent.count == 1)
    }

    @Test("A saved share whose time ran out meanwhile sends only its end")
    func restoreExpired() async throws {
        let saved = savedShare(endingIn: -60)
        try save([saved])
        let model = world.sharing()
        await model.restore()
        #expect(world.sender.sent.map(\.endReason) == [.expired])
        #expect(world.sender.sent.first?.update.sequence == 5 + SavedShares.sequenceReserve)
        #expect(model.shares.first?.phase == .ended(.expired))
        #expect(world.store.load("places-ui.live-shares") == nil)
    }

    @Test("Saved shares that can't be read are removed, and nothing starts")
    func restoreDamaged() async {
        world.store.save(Data("{".utf8), to: "places-ui.live-shares")
        let model = world.sharing()
        await model.restore()
        #expect(model.shares.isEmpty)
        #expect(world.store.load("places-ui.live-shares") == nil)
        #expect(world.logged(.warning, "places-ui.sharing", "Removed saved shares that couldn't be read"))
    }

    @Test("A saved share that can't start without the permission tells its recipient it ended, and why")
    func restoreNotAuthorized() async throws {
        let world = World(authorization: LocationAuthorization(access: .denied))
        let saved = SavedShare(
            id: UUID(),
            recipient: "chat-a",
            precision: .exact,
            startDate: world.clock.date.addingTimeInterval(-600),
            endDate: world.clock.date.addingTimeInterval(1_200),
            nextSequence: 5
        )
        world.store.save(try SavedShares.encode([saved]), to: "places-ui.live-shares")
        let model = world.sharing()
        await model.restore()
        let end = try #require(world.sender.sent.only)
        #expect(end.share == saved.id)
        #expect(end.endReason == .authorizationRevoked)
        #expect(end.update.sequence == 5 + SavedShares.sequenceReserve)
        #expect(end.update.endDate == saved.endDate)
        #expect(model.shares.map(\.phase) == [.ended(.authorizationRevoked)])
        #expect(model.sharingError == .notAuthorized(.denied))
        #expect(world.store.load("places-ui.live-shares") == nil)
    }

    @Test("A saved share with no location in time tells its recipient it ended, and why")
    func restoreNoLocation() async throws {
        let saved = savedShare(endingIn: 1_200)
        try save([saved])
        let model = world.sharing()
        let restoring = Task { await model.restore() }
        // The share's first-location timeout and its expiry.
        await world.clock.waitForSleepers(count: 2)
        world.clock.advance(by: .seconds(15))
        await restoring.value
        let end = try #require(world.sender.sent.only)
        #expect(end.endReason == .locationUnavailable)
        #expect(end.update.sequence == 5 + SavedShares.sequenceReserve)
        #expect(model.shares.map(\.phase) == [.ended(.locationUnavailable)])
        #expect(model.sharingError == .locationUnavailable)
    }

    @Test("With Low Power Mode on and a policy that stops for it, saved shares end, and say why")
    func restoreInLowPowerMode() async throws {
        let saved = savedShare(endingIn: 1_200)
        try save([saved])
        world.report(Spot.home)
        let model = world.sharing(stopPolicy: SharingStopPolicy(stopsInLowPowerMode: true))
        await model.setLowPowerMode(true)
        await model.restore()
        let end = try #require(world.sender.sent.only)
        #expect(end.endReason == .stopped)
        #expect(model.shares.map(\.phase) == [.ended(.lowPowerMode)])
        #expect(world.store.load("places-ui.live-shares") == nil)
    }
}

extension Array {
    /// The one element, or nil when there are none or several.
    var only: Element? {
        count == 1 ? first : nil
    }
}

/// A flag one task sets and another reads.
final class Flag: Sendable {
    private let value = Mutex(false)

    var isSet: Bool {
        value.withLock { $0 }
    }

    func set() {
        value.withLock { $0 = true }
    }
}
