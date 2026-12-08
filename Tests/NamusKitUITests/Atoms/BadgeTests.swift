import Testing
@testable import NamusKitUI

struct BadgeTests {
    /// A count, the largest the badge shows, and what it shows.
    struct CountCase {
        var count: Int
        var maximum = 99
        var shown: BadgeCount
    }

    @Test("A count badge shows nothing, the count, or the maximum with a plus sign", arguments: [
        CountCase(count: 0, shown: .hidden),
        CountCase(count: -3, shown: .hidden),
        CountCase(count: 1, shown: .exact(1)),
        CountCase(count: 99, shown: .exact(99)),
        CountCase(count: 100, shown: .overflow(maximum: 99)),
        CountCase(count: 12_345, shown: .overflow(maximum: 99)),
        CountCase(count: 9, maximum: 9, shown: .exact(9)),
        CountCase(count: 10, maximum: 9, shown: .overflow(maximum: 9)),
        CountCase(count: Int.max, maximum: 999, shown: .overflow(maximum: 999))
    ])
    func counts(of testCase: CountCase) {
        #expect(BadgeCount(count: testCase.count, maximum: testCase.maximum) == testCase.shown)
    }

    @Test("A maximum below 1 is treated as 1")
    func smallMaximum() {
        #expect(BadgeCount(count: 1, maximum: 0) == .exact(1))
        #expect(BadgeCount(count: 2, maximum: -5) == .overflow(maximum: 1))
    }
}
