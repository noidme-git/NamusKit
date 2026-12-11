import Foundation
import NamusKitCore
import NamusKitPlaces
import NamusKitTesting
import Observation
import Synchronization
import Testing
@testable import NamusKitPlacesUI

@MainActor
@Suite("Live-location sharing and Low Power Mode", .timeLimit(.minutes(1)))
struct LiveLocationLowPowerTests {
    let world = World()

    /// A model sharing with `recipients`, the device at home.
    func sharing(
        with recipients: [String] = ["chat-a"],
        stopPolicy: SharingStopPolicy = .standard
    ) async throws -> LiveLocationModel {
        world.report(Spot.home)
        let model = world.sharing(stopPolicy: stopPolicy)
        for recipient in recipients {
            model.toggleRecipient(recipient)
        }
        try await model.startSharing()
        return model
    }

    func saved() throws -> [SavedShare] {
        guard let data = world.store.load("places-ui.live-shares") else { return [] }
        return try SavedShares.decode(data)
    }

    @Test("Low Power Mode stops every share when the policy says so, and says why")
    func lowPower() async throws {
        let model = try await sharing(with: ["a", "b"], stopPolicy: SharingStopPolicy(stopsInLowPowerMode: true))
        await model.setLowPowerMode(true)
        #expect(model.isLowPowerModeOn)
        #expect(model.shares.map(\.phase) == [.ended(.lowPowerMode), .ended(.lowPowerMode)])
        #expect(world.sender.sent.filter(\.isEnd).count == 2)
    }
    @Test("Low Power Mode leaves shares on by default")
    func lowPowerByDefault() async throws {
        let model = try await sharing()
        await model.setLowPowerMode(true)
        #expect(model.isSharing)
    }
    @Test("While Low Power Mode stops shares, none starts, and the screen can tell")
    func lowPowerRefusesStart() async throws {
        world.report(Spot.home)
        let model = world.sharing(stopPolicy: SharingStopPolicy(stopsInLowPowerMode: true))
        await model.setLowPowerMode(true)
        model.toggleRecipient("chat-a")
        #expect(model.canStart == false)
        await #expect(throws: PlacesUIError.lowPowerMode) { try await model.startSharing() }
        #expect(model.sharingError == .lowPowerMode)
        #expect(model.shares.isEmpty)
        #expect(world.sender.sent.isEmpty)

        await model.setLowPowerMode(false)
        #expect(model.canStart)
        try await model.startSharing()
        #expect(model.isSharing)
    }
    @Test("Low Power Mode stops a share still starting, and its recipient is told it's over")
    func lowPowerStopsStartingShare() async throws {
        world.report(Spot.home)
        world.sender.hold(sequence: 0)
        let model = world.sharing(stopPolicy: SharingStopPolicy(stopsInLowPowerMode: true))
        model.toggleRecipient("chat-a")
        let starting = Task { try await model.startSharing() }
        await world.sender.waitUntilHolding()
        await model.setLowPowerMode(true)
        await #expect(throws: PlacesUIError.cancelled) { try await starting.value }
        #expect(model.isSharing == false)
        #expect(world.sender.cancelled == [0])
        #expect(world.sender.sent.map(\.endReason) == [.stopped])
        #expect(try saved().isEmpty)
    }
}
