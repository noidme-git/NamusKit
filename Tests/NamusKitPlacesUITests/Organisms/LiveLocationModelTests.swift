import Foundation
import NamusKitCore
import NamusKitPlaces
import NamusKitTesting
import Observation
import Synchronization
import Testing
@testable import NamusKitPlacesUI

@MainActor
@Suite("Live-location sharing", .timeLimit(.minutes(1)))
struct LiveLocationModelTests {
    let world = World()
    let minute = Duration.seconds(60)

    /// A model sharing with `recipients`, the device at home.
    func sharing(
        with recipients: [String] = ["chat-a"],
        duration: Duration? = nil,
        stopPolicy: SharingStopPolicy = .standard
    ) async throws -> LiveLocationModel {
        world.report(Spot.home)
        let model = world.sharing(stopPolicy: stopPolicy)
        for recipient in recipients {
            model.toggleRecipient(recipient)
        }
        if let duration {
            model.selectDuration(duration)
        }
        try await model.startSharing()
        return model
    }

    func saved() throws -> [SavedShare] {
        guard let data = world.store.load("places-ui.live-shares") else { return [] }
        return try SavedShares.decode(data)
    }

    // MARK: The sheet

    @Test("The sheet starts on the default duration and precision, and refuses a duration it doesn't offer")
    func sheetDefaults() {
        let model = world.sharing()
        #expect(model.selectedDuration == minute * 15)
        #expect(model.selectedPrecision == .district)
        model.selectDuration(minute * 7)
        #expect(model.selectedDuration == minute * 15)
        #expect(model.sharingError == .durationNotOffered)
        model.selectDuration(minute * 60)
        #expect(model.selectedDuration == minute * 60)
        model.selectPrecision(.exact)
        #expect(model.selectedPrecision == .exact)
    }

    @Test("Choosing recipients stops at the policy's limit, and taking one off makes room")
    func recipientLimit() {
        let model = world.sharing(recipientPolicy: SharingRecipientPolicy(maximumRecipients: 2))
        #expect(model.canStart == false)
        model.toggleRecipient("a")
        model.toggleRecipient("b")
        model.toggleRecipient("c")
        #expect(model.selectedRecipients == ["a", "b"])
        #expect(model.sharingError == .tooManyRecipients(limit: 2))
        #expect(model.canStart)
        model.toggleRecipient("b")
        model.toggleRecipient("c")
        #expect(model.selectedRecipients == ["a", "c"])
        model.clearRecipients()
        #expect(model.selectedRecipients.isEmpty)
    }

    @Test("The limit counts the shares already on")
    func limitCountsActiveShares() async throws {
        world.report(Spot.home)
        let model = world.sharing(recipientPolicy: SharingRecipientPolicy(maximumRecipients: 1))
        model.toggleRecipient("a")
        try await model.startSharing()
        model.toggleRecipient("b")
        #expect(model.selectedRecipients.isEmpty)
        #expect(model.sharingError == .tooManyRecipients(limit: 1))
    }

    @Test("Starting with nobody chosen is refused")
    func noRecipients() async {
        let model = world.sharing()
        await #expect(throws: PlacesUIError.noRecipients) { try await model.startSharing() }
        #expect(model.sharingError == .noRecipients)
    }

    // MARK: Starting

    @Test("Starting shares with each recipient, from its first update, and clears the choice")
    func start() async throws {
        let model = try await sharing(with: ["chat-a", "chat-b"], duration: minute * 60)
        #expect(model.shares.count == 2)
        #expect(model.isSharing)
        #expect(model.selectedRecipients.isEmpty)
        for share in model.shares {
            #expect(share.phase == .sharing)
            #expect(share.endDate == world.clock.date.adding(minute * 60))
            #expect(share.startDate == world.clock.date)
            let sent = world.sender.sent(to: share.recipient)
            #expect(sent.count == 1)
            #expect(sent.first?.share == share.id)
            #expect(sent.first?.update.sequence == 0)
            #expect(sent.first?.update.endDate == share.endDate)
        }
        #expect(model.activeShare(with: "chat-a")?.recipient == "chat-a")
        // The store isn't written at each update: the next sequence number is noted every few.
        #expect(try saved().map(\.nextSequence) == [0, 0])
    }

    @Test("A share whose first update can't go doesn't start, and isn't kept")
    func sendFails() async throws {
        world.report(Spot.home)
        world.sender.fail(for: "chat-a")
        let model = world.sharing()
        model.toggleRecipient("chat-a")
        model.toggleRecipient("chat-b")
        await #expect(throws: PlacesUIError.sendFailed) { try await model.startSharing() }
        #expect(model.shares.map(\.recipient) == ["chat-b"])
        #expect(try saved().map(\.recipient) == ["chat-b"])
        #expect(model.sharingError == .sendFailed)
    }

    @Test("Without permission, nothing starts")
    func notAuthorized() async {
        let world = World(authorization: LocationAuthorization(access: .denied))
        let model = world.sharing()
        model.toggleRecipient("chat-a")
        await #expect(throws: PlacesUIError.notAuthorized(.denied)) { try await model.startSharing() }
        #expect(model.shares.isEmpty)
        #expect(world.sender.sent.isEmpty)
    }

    @Test("A second share with a recipient is refused by default, and the others start")
    func refuseSecond() async throws {
        let model = try await sharing()
        let first = try #require(model.shares.first)
        model.toggleRecipient("chat-a")
        model.toggleRecipient("chat-b")
        await #expect(throws: PlacesUIError.alreadySharing) { try await model.startSharing() }
        #expect(model.activeShare(with: "chat-a")?.id == first.id)
        #expect(model.activeShare(with: "chat-b") != nil)
    }

    @Test("A policy that replaces ends the old share, and starts a new one")
    func replaceSecond() async throws {
        let model = try await sharing(stopPolicy: SharingStopPolicy(replacesActiveShare: true))
        let first = try #require(model.shares.first)
        model.toggleRecipient("chat-a")
        try await model.startSharing()
        let second = try #require(model.activeShare(with: "chat-a"))
        #expect(second.id != first.id)
        #expect(model.shares.map(\.id) == [second.id])
        let sent = world.sender.sent(to: "chat-a")
        #expect(sent.map(\.share) == [first.id, first.id, second.id])
        #expect(sent[1].endReason == .stopped)
        #expect(sent[2].update.sequence == 0)
    }

    // MARK: Ending

    @Test("Stopping hands the end over, shows why, and takes the share off the list after its lifetime")
    func stop() async throws {
        let model = try await sharing()
        let share = try #require(model.shares.first)
        await model.stopSharing(share.id)
        #expect(model.shares.first?.phase == .ended(.stopped))
        #expect(model.isSharing == false)
        #expect(world.sender.sent.last?.endReason == .stopped)
        #expect(world.sender.sent.last?.update.sequence == 1)
        #expect(try saved().isEmpty)
        await world.clock.waitForSleepers(count: 1)
        world.clock.advance(by: .seconds(30))
        #expect(await eventually { model.shares.isEmpty })
    }

    @Test("With no lifetime, an ended share goes at once")
    func noLifetime() async throws {
        let model = try await sharing(stopPolicy: SharingStopPolicy(endedShareLifetime: .zero))
        await model.stopSharingAll()
        #expect(model.shares.isEmpty)
    }

    @Test("Stopping a share that isn't on does nothing")
    func stopUnknown() async throws {
        let model = try await sharing()
        await model.stopSharing(UUID())
        #expect(model.shares.first?.phase == .sharing)
    }

    @Test("A share ends when its time runs out")
    func expires() async throws {
        let model = try await sharing()
        // The share's expiry and its heartbeat.
        await world.clock.waitForSleepers(count: 2)
        world.clock.advance(by: minute * 15)
        #expect(await eventually { model.shares.first?.phase == .ended(.expired) })
        // The share shows its end as it queues it: the sender takes it after.
        #expect(await eventually { world.sender.sent.last?.endReason == .expired })
    }

    @Test("A share ends when the person takes the permission away")
    func authorizationRevoked() async throws {
        let model = try await sharing()
        world.source.setAuthorization(LocationAuthorization(access: .denied))
        #expect(await eventually { model.shares.first?.phase == .ended(.authorizationRevoked) })
        #expect(await eventually { world.sender.sent.last?.endReason == .authorizationRevoked })
    }

    @Test("A recipient whose share ended can be shared with again, and the ended one goes")
    func shareAgain() async throws {
        let model = try await sharing()
        let first = try #require(model.shares.first)
        await model.stopSharing(first.id)
        model.toggleRecipient("chat-a")
        try await model.startSharing()
        #expect(model.shares.count == 1)
        #expect(model.shares.first?.id != first.id)
        #expect(model.shares.first?.phase == .sharing)
    }

    @Test("A screen bound to whether it can start sees a share end free a place under the limit")
    func canStartFollowsShares() async throws {
        let saved = SavedShare(
            id: UUID(),
            recipient: "chat-a",
            precision: .district,
            startDate: world.clock.date,
            endDate: world.clock.date.addingTimeInterval(600),
            nextSequence: 0
        )
        world.store.save(try SavedShares.encode([saved]), to: "places-ui.live-shares")
        world.report(Spot.home)
        let model = world.sharing(recipientPolicy: SharingRecipientPolicy(maximumRecipients: 2))
        model.toggleRecipient("chat-b")
        model.toggleRecipient("chat-c")
        await model.restore()
        #expect(model.canStart == false)

        let changed = Flag()
        withObservationTracking {
            _ = model.canStart
        } onChange: {
            changed.set()
        }
        await model.stopSharing(saved.id)
        #expect(changed.isSet)
        #expect(model.canStart)
    }

    // MARK: Viewers

    @Test("Views are kept once for each viewer, the latest first; older, earlier and unknown ones are dropped")
    func viewers() async throws {
        let model = try await sharing()
        let share = try #require(model.shares.first)
        let now = world.clock.date
        model.noteViewed(by: "ada", in: share.id, at: now.addingTimeInterval(10))
        model.noteViewed(by: "bob", in: share.id, at: now.addingTimeInterval(20))
        model.noteViewed(by: "ada", in: share.id, at: now.addingTimeInterval(30))
        model.noteViewed(by: "bob", in: share.id, at: now.addingTimeInterval(5))
        model.noteViewed(by: "cleo", in: share.id, at: now.addingTimeInterval(-60))
        model.noteViewed(by: "dev", in: UUID(), at: now)
        #expect(model.shares.first?.viewers == [
            LiveShare.Viewer(id: "ada", lastViewed: now.addingTimeInterval(30)),
            LiveShare.Viewer(id: "bob", lastViewed: now.addingTimeInterval(20))
        ])
    }
}
