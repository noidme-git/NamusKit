import Foundation
import Testing
@testable import NamusKitUI

struct QuotaTests {
    @Test("An unlimited allowance has no count, no meter, and never runs out")
    func unlimited() {
        #expect(Quota.unlimited.shownRemaining == nil)
        #expect(Quota.unlimited.fractionRemaining == nil)
        #expect(!Quota.unlimited.isExhausted)
    }

    @Test("What's left shows as the app counts it, never below zero nor above the total", arguments: [
        (Quota.limited(remaining: 3, total: 10), 3),
        (.limited(remaining: 0, total: 10), 0),
        (.limited(remaining: -2, total: 10), 0),
        (.limited(remaining: 12, total: 10), 10),
        (.limited(remaining: 5), 5),
        (.limited(remaining: -1), 0),
        (.limited(remaining: 4, total: -3), 0)
    ])
    func remaining(quota: Quota, shown: Int) {
        #expect(quota.shownRemaining == shown)
    }

    @Test("An allowance runs out only when nothing is left")
    func exhausted() {
        #expect(Quota.limited(remaining: 0, total: 5).isExhausted)
        #expect(Quota.limited(remaining: -1).isExhausted)
        #expect(!Quota.limited(remaining: 1, total: 5).isExhausted)
        #expect(!Quota.limited(remaining: 1).isExhausted)
    }

    @Test("A meter shows the fraction left of a total above zero", arguments: [
        (Quota.limited(remaining: 3, total: 4), 0.75),
        (.limited(remaining: 0, total: 4), 0),
        (.limited(remaining: 9, total: 4), 1)
    ])
    func fraction(quota: Quota, expected: Double) {
        #expect(quota.fractionRemaining == expected)
    }

    @Test("Without a total above zero, there's no meter")
    func noMeter() {
        #expect(Quota.limited(remaining: 3).fractionRemaining == nil)
        #expect(Quota.limited(remaining: 0, total: 0).fractionRemaining == nil)
    }

    @Test("An allowance's band, all a log writes of it: some left, none left, or unlimited", arguments: [
        (Quota.limited(remaining: 3, total: 5), Quota.Band.some),
        (.limited(remaining: 1), .some),
        (.limited(remaining: 0), .none),
        (.limited(remaining: -2, total: 5), .none),
        (.limited(remaining: 4, total: 0), .none),
        (.unlimited, .unlimited)
    ])
    func band(quota: Quota, band: Quota.Band) {
        #expect(quota.band == band)
    }

    @Test("An allowance renewing at another date has changed")
    func renewal() {
        let date = Date(timeIntervalSince1970: 1_000)
        #expect(
            Quota.limited(remaining: 1, renewalDate: date)
                != .limited(remaining: 1, renewalDate: date.addingTimeInterval(3_600))
        )
    }

    @Test("An allowance with an end date, such as a package's last day, counts as one without")
    func endDate() {
        let end = Date(timeIntervalSince1970: 1_000)
        let ending = Quota.limited(remaining: 2, total: 5, endDate: end)
        #expect(!ending.isExhausted)
        #expect(ending.shownRemaining == 2)
        #expect(ending.fractionRemaining == 0.4)
        #expect(ending.band == .some)
        #expect(ending != .limited(remaining: 2, total: 5), "the end is part of the allowance")
        #expect(Quota.limited(remaining: 0, endDate: end).isExhausted)
    }
}
