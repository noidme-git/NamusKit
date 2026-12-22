import Foundation
import Testing
@testable import NamusKitNotifications

struct MuteLengthTests {
    @Test func theLengthsOfferedByDefaultAreEightHoursAWeekAndAlways() {
        #expect(MuteLength.standardChoices == [.eightHours, .oneWeek, .always])
        #expect(MuteLength.standardChoices.map(\.duration) == [.seconds(28_800), .seconds(604_800), nil])
        #expect(MuteLength(.seconds(28_800)) == .eightHours)
    }

    @Test func aMuteForAWhileEndsThatLongAfterItStarts() {
        let start = Date(timeIntervalSince1970: 1_000_000)

        #expect(MuteLength.eightHours.end(startingAt: start) == start.addingTimeInterval(28_800))
        #expect(MuteLength(.milliseconds(1_500)).end(startingAt: start) == start.addingTimeInterval(1.5))
    }

    @Test func aMuteUntilUnmutedNeverEnds() {
        #expect(MuteLength.always.end(startingAt: Date(timeIntervalSince1970: 0)) == .distantFuture)
    }
}
