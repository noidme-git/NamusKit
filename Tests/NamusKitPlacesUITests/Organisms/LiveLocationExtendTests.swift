import Foundation
import NamusKitCore
import NamusKitPlaces
import NamusKitTesting
import Observation
import Synchronization
import Testing
@testable import NamusKitPlacesUI

@MainActor
@Suite("Extending a live location", .timeLimit(.minutes(1)))
struct LiveLocationExtendTests {
    let world = World()
    let minute = Duration.seconds(60)

    func sharing(for duration: Duration = .seconds(15 * 60)) async throws -> (LiveLocationModel, LiveShare) {
        world.report(Spot.home)
        let model = world.sharing()
        model.toggleRecipient("chat-a")
        model.selectDuration(duration)
        try await model.startSharing()
        return (model, try #require(model.shares.first))
    }

    @Test("Extending carries the share on with the later end, numbered on, and the recipient never sees it end")
    func extend() async throws {
        let (model, share) = try await sharing()
        try await model.extendSharing(share.id, by: minute * 60)
        let endDate = share.endDate.adding(minute * 60)
        #expect(model.shares.first?.endDate == endDate)
        #expect(model.shares.first?.phase == .sharing)
        #expect(model.shares.first?.id == share.id)
        let sent = world.sender.sent
        #expect(sent.contains(where: \.isEnd) == false)
        #expect(sent.map(\.share) == [share.id, share.id])
        #expect(sent.map(\.update.sequence) == [0, 2])
        #expect(sent.last?.update.endDate == endDate)
        let saved = try SavedShares.decode(#require(world.store.load("places-ui.live-shares")))
        #expect(saved.map(\.endDate) == [endDate])
    }

    @Test("An extended share runs to its new end, and ends once")
    func extendedExpires() async throws {
        let (model, share) = try await sharing()
        try await model.extendSharing(share.id, by: minute * 15)
        await world.clock.waitForSleepers(count: 2)
        world.clock.advance(by: minute * 15)
        await settle()
        #expect(model.shares.first?.phase == .sharing)
        world.clock.advance(by: minute * 15)
        #expect(await eventually { model.shares.first?.phase == .ended(.expired) })
        // The share shows its end before the sender takes it; a second end would follow within the settle window.
        #expect(await eventually { world.sender.sent.contains(where: \.isEnd) })
        await settle()
        #expect(world.sender.sent.filter(\.isEnd).map(\.endReason) == [.expired])
    }

    @Test("A share that can't carry on ends, and the held end goes after all")
    func extendFails() async throws {
        let (model, share) = try await sharing()
        world.sender.failLocations(fromSequence: 2)
        await #expect(throws: PlacesUIError.sendFailed) { try await model.extendSharing(share.id, by: minute * 15) }
        #expect(model.shares.first?.phase == .ended(.failed(.sendFailed)))
        let end = try #require(world.sender.sent.last)
        #expect(end.endReason == .stopped)
        #expect(end.update.sequence == 1)
        #expect(end.share == share.id)
        #expect(model.sharingError == .sendFailed)
    }

    @Test("Extending by a duration not offered, or past the maximum, is refused, and the share goes on")
    func extendRefused() async throws {
        let (model, share) = try await sharing(for: minute * 480)
        for duration in [minute * 7, minute * 15] {
            await #expect(throws: PlacesUIError.durationNotOffered) {
                try await model.extendSharing(share.id, by: duration)
            }
        }
        #expect(model.shares.first?.phase == .sharing)
        #expect(world.sender.sent.count == 1)
    }

    @Test("Extending a share that isn't on is refused")
    func extendNotSharing() async throws {
        let (model, share) = try await sharing()
        await #expect(throws: PlacesUIError.notSharing) { try await model.extendSharing(UUID(), by: minute * 15) }
        await model.stopSharing(share.id)
        await #expect(throws: PlacesUIError.notSharing) { try await model.extendSharing(share.id, by: minute * 15) }
    }
}

@MainActor
@Suite("Stopping and replacing a share while it's extended", .timeLimit(.minutes(1)))
struct LiveLocationExtendRaceTests {
    let world = World()
    let minute = Duration.seconds(60)

    func sharing(stopPolicy: SharingStopPolicy = .standard) async throws -> (LiveLocationModel, LiveShare) {
        world.report(Spot.home)
        let model = world.sharing(stopPolicy: stopPolicy)
        model.toggleRecipient("chat-a")
        try await model.startSharing()
        return (model, try #require(model.shares.first))
    }

    @Test("Stopping while the share being replaced stops ends it once, and returns once the recipient is told")
    func stopWhileReplacing() async throws {
        let (model, share) = try await sharing()
        let extending = Task { try await model.extendSharing(share.id, by: minute * 15) }
        // The extension's first wait is for the share it replaces to stop: the stop is asked for then.
        #expect(await eventually { model.runs[share.id]?.isExtending == true })
        await model.stopSharing(share.id)
        #expect(model.shares.first?.phase == .ended(.stopped))
        let ends = world.sender.sent.filter(\.isEnd)
        #expect(ends.map(\.endReason) == [.stopped])
        #expect(ends.first?.update.sequence == 1)
        await #expect(throws: PlacesUIError.cancelled) { try await extending.value }
        #expect(model.sharingError == .cancelled)
        #expect(world.store.load("places-ui.live-shares") == nil)
    }

    @Test("Stopping while the longer share sends its first update ends it once, with that share's end")
    func stopWhileStartingLonger() async throws {
        let (model, share) = try await sharing()
        world.sender.hold(sequence: 2)
        // Its end is held too, so the extension gives up while that end is still on its way.
        world.sender.hold(sequence: 3)
        let extending = Task { try await model.extendSharing(share.id, by: minute * 15) }
        await world.sender.waitUntilHolding()
        let stopping = Task { await model.stopSharing(share.id) }
        #expect(await eventually { world.sender.cancelled == [2] })
        await world.sender.waitUntilHolding()
        await settle()
        #expect(world.sender.sent.contains(where: \.isEnd) == false)
        world.sender.release()
        await stopping.value
        #expect(model.shares.first?.phase == .ended(.stopped))
        let ends = world.sender.sent.filter(\.isEnd)
        #expect(ends.map(\.endReason) == [.stopped])
        #expect(ends.first?.update.sequence == 3)
        await #expect(throws: PlacesUIError.cancelled) { try await extending.value }
    }

    @Test("Stopping while the longer share sends its first update ends it once, however long its end takes to go")
    func stopWhileStartingLongerSlowEnd() async throws {
        let (model, share) = try await sharing()
        world.sender.hold(sequence: 2)
        let extending = Task { try await model.extendSharing(share.id, by: minute * 15) }
        await world.sender.waitUntilHolding()
        world.sender.hold(sequence: 3)
        let stopping = Task { await model.stopSharing(share.id) }
        // The longer share's first update is cancelled, and its own end is on its way: the held end mustn't go too.
        #expect(await eventually { world.sender.cancelled == [2] })
        await world.sender.waitUntilHolding()
        await settle()
        world.sender.release()
        await stopping.value
        let ends = world.sender.sent.filter(\.isEnd)
        #expect(ends.map(\.endReason) == [.stopped])
        #expect(ends.first?.update.sequence == 3)
        await #expect(throws: PlacesUIError.cancelled) { try await extending.value }
    }

    @Test("A second extension while one is under way is refused, and the first carries on")
    func secondExtension() async throws {
        let (model, share) = try await sharing()
        world.sender.hold(sequence: 2)
        let extending = Task { try await model.extendSharing(share.id, by: minute * 15) }
        await world.sender.waitUntilHolding()
        await #expect(throws: PlacesUIError.notSharing) { try await model.extendSharing(share.id, by: minute * 15) }
        world.sender.release()
        try await extending.value
        #expect(model.shares.first?.phase == .sharing)
        #expect(model.shares.first?.endDate == share.endDate.adding(minute * 15))
    }

    @Test("Replacing a share being extended stops it, and the new one starts")
    func replaceWhileExtending() async throws {
        let (model, share) = try await sharing(stopPolicy: SharingStopPolicy(replacesActiveShare: true))
        world.sender.hold(sequence: 2)
        let extending = Task { try await model.extendSharing(share.id, by: minute * 15) }
        await world.sender.waitUntilHolding()
        model.toggleRecipient("chat-a")
        try await model.startSharing()
        await #expect(throws: PlacesUIError.cancelled) { try await extending.value }
        let replacement = try #require(model.activeShare(with: "chat-a"))
        #expect(replacement.id != share.id)
        #expect(model.shares.map(\.id) == [replacement.id])
        #expect(world.sender.sent(to: "chat-a").filter { $0.share == share.id }.filter(\.isEnd).count == 1)
    }

    @Test("An extension with no location in time ends the share, and tells the recipient why")
    func extensionWithoutLocation() async throws {
        let (model, share) = try await sharing()
        // The location the source has is now too old for the longer share's first update.
        world.clock.advance(by: minute * 3)
        let extending = Task { try await model.extendSharing(share.id, by: minute * 15) }
        // The longer share waits for its first location: its first-location timeout and its expiry are then the
        // clock's only sleepers, the replaced share's gone.
        #expect(await eventually {
            guard let run = model.runs[share.id], run.generation == 1, case .starting = run.share.state else {
                return false
            }
            return world.clock.sleeperCount == 2
        })
        world.clock.advance(by: .seconds(15))
        await #expect(throws: PlacesUIError.locationUnavailable) { try await extending.value }
        #expect(model.shares.first?.phase == .ended(.locationUnavailable))
        let end = try #require(world.sender.sent.last)
        #expect(end.endReason == .locationUnavailable)
        #expect(end.update.sequence == 1)
    }
}
