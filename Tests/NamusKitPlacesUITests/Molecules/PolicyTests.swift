import Foundation
import NamusKitPlaces
import Testing
@testable import NamusKitPlacesUI

@Suite("The share sheet's durations")
struct SharingDurationsTests {
    let now = Date(timeIntervalSince1970: 1_767_225_600)
    let minute = Duration.seconds(60)

    @Test("The standard offers 15 minutes, an hour and 8 hours, starting on the shortest")
    func standard() {
        let durations = SharingDurations.standard
        #expect(durations.choices == [minute * 15, minute * 60, minute * 480])
        #expect(durations.defaultChoice == minute * 15)
        #expect(durations.maximum == minute * 480)
    }

    @Test("Choices are sorted, each once, and the default and maximum follow them")
    func sortedAndUnique() {
        let durations = SharingDurations(choices: [minute * 60, minute * 5, minute * 60], defaultChoice: minute * 60)
        #expect(durations.choices == [minute * 5, minute * 60])
        #expect(durations.defaultChoice == minute * 60)
        #expect(durations.maximum == minute * 60)
        #expect(durations.offers(minute * 5))
        #expect(durations.offers(minute * 7) == false)
    }

    @Test("Extending adds the whole duration to the end")
    func extendAdds() {
        let end = now.adding(minute * 10)
        #expect(SharingDurations.standard.extendedEnd(of: end, by: minute * 60, now: now) == end.adding(minute * 60))
    }

    @Test("Extending never takes the end past the maximum from now")
    func extendCaps() {
        let end = now.adding(minute * 450)
        let capped = SharingDurations.standard.extendedEnd(of: end, by: minute * 60, now: now)
        #expect(capped == now.adding(minute * 480))
    }

    @Test("Extending adds nothing to a share at the maximum, or by a duration not offered")
    func extendRefuses() {
        let atMost = now.adding(minute * 480)
        #expect(SharingDurations.standard.extendedEnd(of: atMost, by: minute * 15, now: now) == nil)
        #expect(SharingDurations.standard.extendedEnd(of: now.adding(minute), by: minute * 7, now: now) == nil)
    }

    @Test("An end that has passed is extended from now")
    func passedEnd() {
        let passed = now.adding(minute * -5)
        #expect(SharingDurations.standard.extendedEnd(of: passed, by: minute * 15, now: now) == now.adding(minute * 15))
    }

    @Test("Extension choices are those that fit whole under the maximum")
    func extensionChoices() {
        let durations = SharingDurations.standard
        let soon = now.adding(minute * 10)
        #expect(durations.extensionChoices(forShareEndingAt: soon, now: now) == [minute * 15, minute * 60])
        #expect(durations.extensionChoices(forShareEndingAt: now.adding(minute * 470), now: now).isEmpty)
    }
}

@Suite("Who a live location is shared with")
struct SharingRecipientPolicyTests {
    @Test("Nobody chosen is refused")
    func nobody() {
        #expect(SharingRecipientPolicy.standard.refusal(forSharingWith: [], whileSharingWith: ["a"]) == .noRecipients)
    }

    @Test("The limit counts the shares on, and a recipient in both once")
    func limit() {
        let policy = SharingRecipientPolicy(maximumRecipients: 2)
        #expect(policy.refusal(forSharingWith: ["a", "b"], whileSharingWith: []) == nil)
        #expect(policy.refusal(forSharingWith: ["a", "b"], whileSharingWith: ["a"]) == nil)
        #expect(policy.refusal(forSharingWith: ["b"], whileSharingWith: ["a", "c"]) == .tooManyRecipients(limit: 2))
        #expect(SharingRecipientPolicy.standard.maximumRecipients == 10)
    }
}

@Suite("When shares stop")
struct SharingStopPolicyTests {
    @Test("The standard refuses a second share, shares on in Low Power Mode, and lists an ended share for 30 s")
    func standard() {
        let policy = SharingStopPolicy.standard
        #expect(policy.replacesActiveShare == false)
        #expect(policy.stopsShares(lowPowerModeOn: true) == false)
        #expect(policy.endedShareLifetime == .seconds(30))
    }

    @Test("Low Power Mode stops shares only when it comes on and the policy says so")
    func lowPower() {
        let policy = SharingStopPolicy(stopsInLowPowerMode: true)
        #expect(policy.stopsShares(lowPowerModeOn: true))
        #expect(policy.stopsShares(lowPowerModeOn: false) == false)
    }
}

@Suite("The channels for a radius")
struct ChannelCoverTests {
    @Test("The precision is the coarsest that still lands in the right cell", arguments: [
        (1, LocationPrecision.district), (5, .district), (6, .neighborhood), (7, .exact), (12, .exact)
    ])
    func precision(_ length: Int, _ expected: LocationPrecision) {
        #expect(ChannelCover.precision(forCellLength: length) == expected)
    }

    @Test("The cell length is Places' length for the radius")
    func cellLength() {
        #expect(ChannelCover.cellLength(for: .kilometers(1)) == Geohash.length(covering: .kilometers(1)))
        #expect(ChannelCover.cellLength(for: .kilometers(1)) == 5)
        #expect(ChannelCover.cellLength(for: .meters(300)) == 6)
        #expect(ChannelCover.cellLength(for: .meters(100)) == 7)
    }

    @Test("The channels are the cell the point is in, then all eight around it")
    func block() {
        let channels = ChannelCover.channels(around: Spot.home, length: 6)
        #expect(channels.count == 9)
        #expect(channels[0].isCurrent)
        #expect(channels[0].geohash.contains(Spot.home))
        #expect(channels.dropFirst().map(\.direction) == Geohash.Direction.allCases.map { $0 })
        for channel in channels.dropFirst() {
            #expect(channel.geohash == channels[0].geohash.neighbor(channel.direction!))
        }
        #expect(Set(channels.map(\.geohash)).count == 9)
    }

    @Test("Next to a pole, the cells that would cross it are left out")
    func pole() {
        let channels = ChannelCover.channels(around: Spot.pole, length: 4)
        #expect(channels.count == 6)
        #expect(channels[0].isCurrent)
    }

    @Test("A radius makes channels only when it's finite and longer than zero")
    func radius() {
        #expect(ChannelCover.isRadius(.meters(1)))
        #expect(ChannelCover.isRadius(.zero) == false)
        #expect(ChannelCover.isRadius(.meters(-1)) == false)
        #expect(ChannelCover.isRadius(.meters(.infinity)) == false)
        #expect(ChannelCover.isRadius(.meters(.nan)) == false)
    }
}

@Suite("Saved shares")
struct SavedSharesTests {
    let share = SavedShare(
        id: UUID(),
        recipient: "chat-1",
        precision: .neighborhood,
        startDate: Date(timeIntervalSince1970: 1_767_225_600),
        endDate: Date(timeIntervalSince1970: 1_767_229_200),
        nextSequence: 7
    )

    @Test("They read back as they were written")
    func roundTrip() throws {
        #expect(try SavedShares.decode(SavedShares.encode([share])) == [share])
    }

    @Test("Damaged data, or data from a newer version, doesn't read")
    func unreadable() throws {
        #expect(throws: DecodingError.self) { try SavedShares.decode(Data("{".utf8)) }
        let newer = Data(#"{"version":2,"shares":[]}"#.utf8)
        #expect(throws: SavedShares.UnsupportedVersion.self) { try SavedShares.decode(newer) }
    }
}
