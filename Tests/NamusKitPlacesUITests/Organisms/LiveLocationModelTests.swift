import Foundation
import NamusKitCore
import NamusKitPlaces
import NamusKitTesting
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
        try await model.start()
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
        #expect(model.lastError == .durationNotOffered)
        model.selectDuration(minute * 60)
        #expect(model.selectedDuration == minute * 60)
        model.selectPrecision(.exact)
        #expect(model.selectedPrecision == .exact)
    }

    @Test("Choosing recipients stops at the policy's limit, and taking one off makes room")
    func recipientLimit() {
        let model = world.sharing(recipientPolicy: RecipientPolicy(maximumRecipients: 2))
        #expect(model.canStart == false)
        model.toggleRecipient("a")
        model.toggleRecipient("b")
        model.toggleRecipient("c")
        #expect(model.selectedRecipients == ["a", "b"])
        #expect(model.lastError == .tooManyRecipients(limit: 2))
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
        let model = world.sharing(recipientPolicy: RecipientPolicy(maximumRecipients: 1))
        model.toggleRecipient("a")
        try await model.start()
        model.toggleRecipient("b")
        #expect(model.selectedRecipients.isEmpty)
        #expect(model.lastError == .tooManyRecipients(limit: 1))
    }

    @Test("Starting with nobody chosen is refused")
    func noRecipients() async {
        let model = world.sharing()
        await #expect(throws: PlacesUIError.noRecipients) { try await model.start() }
        #expect(model.lastError == .noRecipients)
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
            let sent = world.delivery.sent(to: share.recipient)
            #expect(sent.count == 1)
            #expect(sent.first?.share == share.id)
            #expect(sent.first?.update.sequence == 0)
            #expect(sent.first?.update.endDate == share.endDate)
        }
        #expect(model.activeShare(with: "chat-a")?.recipient == "chat-a")
        #expect(try saved().map(\.nextSequence) == [1, 1])
    }

    @Test("A share whose first update can't go doesn't start, and isn't kept")
    func sendFails() async throws {
        world.report(Spot.home)
        world.delivery.fail(for: "chat-a")
        let model = world.sharing()
        model.toggleRecipient("chat-a")
        model.toggleRecipient("chat-b")
        await #expect(throws: PlacesUIError.sendFailed) { try await model.start() }
        #expect(model.shares.map(\.recipient) == ["chat-b"])
        #expect(try saved().map(\.recipient) == ["chat-b"])
        #expect(model.lastError == .sendFailed)
    }

    @Test("Without permission, nothing starts")
    func notAuthorized() async {
        let world = World(authorization: LocationAuthorization(access: .denied))
        let model = world.sharing()
        model.toggleRecipient("chat-a")
        await #expect(throws: PlacesUIError.notAuthorized(.denied)) { try await model.start() }
        #expect(model.shares.isEmpty)
        #expect(world.delivery.sent.isEmpty)
    }

    @Test("A second share with a recipient is refused by default, and the others start")
    func refuseSecond() async throws {
        let model = try await sharing()
        let first = try #require(model.shares.first)
        model.toggleRecipient("chat-a")
        model.toggleRecipient("chat-b")
        await #expect(throws: PlacesUIError.alreadySharing) { try await model.start() }
        #expect(model.activeShare(with: "chat-a")?.id == first.id)
        #expect(model.activeShare(with: "chat-b") != nil)
    }

    @Test("A policy that replaces ends the old share, and starts a new one")
    func replaceSecond() async throws {
        let model = try await sharing(stopPolicy: SharingStopPolicy(replacesActiveShare: true))
        let first = try #require(model.shares.first)
        model.toggleRecipient("chat-a")
        try await model.start()
        let second = try #require(model.activeShare(with: "chat-a"))
        #expect(second.id != first.id)
        #expect(model.shares.map(\.id) == [second.id])
        let sent = world.delivery.sent(to: "chat-a")
        #expect(sent.map(\.share) == [first.id, first.id, second.id])
        #expect(sent[1].endReason == .stopped)
        #expect(sent[2].update.sequence == 0)
    }

    // MARK: Ending

    @Test("Stopping hands the end over, shows why, and takes the share off the list after its lifetime")
    func stop() async throws {
        let model = try await sharing()
        let share = try #require(model.shares.first)
        await model.stop(share.id)
        #expect(model.shares.first?.phase == .ended(.stopped))
        #expect(model.isSharing == false)
        #expect(world.delivery.sent.last?.endReason == .stopped)
        #expect(world.delivery.sent.last?.update.sequence == 1)
        #expect(try saved().isEmpty)
        await settle()
        await world.clock.waitForSleepers(count: 1)
        world.clock.advance(by: .seconds(30))
        await waitUntil { model.shares.isEmpty }
    }

    @Test("With no lifetime, an ended share goes at once")
    func noLifetime() async throws {
        let model = try await sharing(stopPolicy: SharingStopPolicy(endedShareLifetime: .zero))
        await model.stopAll()
        #expect(model.shares.isEmpty)
    }

    @Test("Stopping a share that isn't on does nothing")
    func stopUnknown() async throws {
        let model = try await sharing()
        await model.stop(UUID())
        #expect(model.shares.first?.phase == .sharing)
    }

    @Test("A share ends when its time runs out")
    func expires() async throws {
        let model = try await sharing()
        await settle()
        world.clock.advance(by: minute * 15)
        await waitUntil { model.shares.first?.phase == .ended(.expired) }
        #expect(world.delivery.sent.last?.endReason == .expired)
    }

    @Test("A share ends when the person takes the permission away")
    func permissionRevoked() async throws {
        let model = try await sharing()
        world.source.setAuthorization(LocationAuthorization(access: .denied))
        await waitUntil { model.shares.first?.phase == .ended(.permissionRevoked) }
        #expect(world.delivery.sent.last?.endReason == .authorizationRevoked)
    }

    @Test("Low Power Mode stops every share when the policy says so, and says why")
    func lowPower() async throws {
        let model = try await sharing(with: ["a", "b"], stopPolicy: SharingStopPolicy(stopsInLowPowerMode: true))
        await model.setLowPowerMode(true)
        #expect(model.isLowPowerModeOn)
        #expect(model.shares.map(\.phase) == [.ended(.lowPowerMode), .ended(.lowPowerMode)])
        #expect(world.delivery.sent.filter(\.isEnd).count == 2)
    }

    @Test("Low Power Mode leaves shares on by default")
    func lowPowerByDefault() async throws {
        let model = try await sharing()
        await model.setLowPowerMode(true)
        #expect(model.isSharing)
    }

    @Test("A recipient whose share ended can be shared with again, and the ended one goes")
    func shareAgain() async throws {
        let model = try await sharing()
        let first = try #require(model.shares.first)
        await model.stop(first.id)
        model.toggleRecipient("chat-a")
        try await model.start()
        #expect(model.shares.count == 1)
        #expect(model.shares.first?.id != first.id)
        #expect(model.shares.first?.phase == .sharing)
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
        try await model.start()
        return (model, try #require(model.shares.first))
    }

    @Test("Extending carries the share on with the later end, numbered on, and the recipient never sees it end")
    func extend() async throws {
        let (model, share) = try await sharing()
        try await model.extend(share.id, by: minute * 60)
        let endDate = share.endDate.adding(minute * 60)
        #expect(model.shares.first?.endDate == endDate)
        #expect(model.shares.first?.phase == .sharing)
        #expect(model.shares.first?.id == share.id)
        let sent = world.delivery.sent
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
        try await model.extend(share.id, by: minute * 15)
        await settle()
        world.clock.advance(by: minute * 15)
        await settle()
        #expect(model.shares.first?.phase == .sharing)
        world.clock.advance(by: minute * 15)
        await waitUntil { model.shares.first?.phase == .ended(.expired) }
        #expect(world.delivery.sent.filter(\.isEnd).map(\.endReason) == [.expired])
    }

    @Test("A share that can't carry on ends, and the held end goes after all")
    func extendFails() async throws {
        let (model, share) = try await sharing()
        world.delivery.failLocations(fromSequence: 2)
        await #expect(throws: PlacesUIError.sendFailed) { try await model.extend(share.id, by: minute * 15) }
        #expect(model.shares.first?.phase == .ended(.failed(.sendFailed)))
        let end = try #require(world.delivery.sent.last)
        #expect(end.endReason == .stopped)
        #expect(end.update.sequence == 1)
        #expect(end.share == share.id)
        #expect(model.lastError == .sendFailed)
    }

    @Test("Extending by a duration not offered, or past the maximum, is refused, and the share goes on")
    func extendRefused() async throws {
        let (model, share) = try await sharing(for: minute * 480)
        await #expect(throws: PlacesUIError.durationNotOffered) { try await model.extend(share.id, by: minute * 7) }
        await #expect(throws: PlacesUIError.durationNotOffered) { try await model.extend(share.id, by: minute * 15) }
        #expect(model.shares.first?.phase == .sharing)
        #expect(world.delivery.sent.count == 1)
    }

    @Test("Extending a share that isn't on is refused")
    func extendNotSharing() async throws {
        let (model, share) = try await sharing()
        await #expect(throws: PlacesUIError.notSharing) { try await model.extend(UUID(), by: minute * 15) }
        await model.stop(share.id)
        await #expect(throws: PlacesUIError.notSharing) { try await model.extend(share.id, by: minute * 15) }
    }
}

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
        let sent = try #require(world.delivery.sent.first)
        #expect(sent.share == saved.id)
        #expect(sent.update.sequence == 5)
        #expect(sent.update.endDate == saved.endDate)

        await model.restore()
        #expect(world.delivery.sent.count == 1)
    }

    @Test("A saved share whose time ran out meanwhile sends only its end")
    func restoreExpired() async throws {
        let saved = savedShare(endingIn: -60)
        try save([saved])
        let model = world.sharing()
        await model.restore()
        #expect(world.delivery.sent.map(\.endReason) == [.expired])
        #expect(world.delivery.sent.first?.update.sequence == 5)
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
}
