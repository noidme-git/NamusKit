import Testing
@testable import NamusKitUI

struct BadgeTests {
    @Test("A count badge shows nothing, the count, or the maximum with a plus sign", arguments: [
        (0, 99, BadgeCount.hidden),
        (-3, 99, .hidden),
        (1, 99, .exact(1)),
        (99, 99, .exact(99)),
        (100, 99, .overflow(maximum: 99)),
        (12_345, 99, .overflow(maximum: 99)),
        (9, 9, .exact(9)),
        (10, 9, .overflow(maximum: 9)),
        (Int.max, 999, .overflow(maximum: 999)),
    ] as [(Int, Int, BadgeCount)])
    func counts(count: Int, maximum: Int, shown: BadgeCount) {
        #expect(BadgeCount(count: count, maximum: maximum) == shown)
    }

    @Test("A maximum below 1 is treated as 1")
    func smallMaximum() {
        #expect(BadgeCount(count: 1, maximum: 0) == .exact(1))
        #expect(BadgeCount(count: 2, maximum: -5) == .overflow(maximum: 1))
    }
}
