import Testing
@testable import NamusKitUI

/// The rule that a list an app passes to a view that shows each element by its value holds no element twice.
struct ArrayUniquedTests {
    @Test("Each element is kept once, where it first comes, in order", arguments: [
        ([3, 1, 3, 2, 1], [3, 1, 2]),
        ([1, 2, 3], [1, 2, 3]),
        ([], [])
    ])
    func firstOfEach(given: [Int], kept: [Int]) {
        #expect(given.uniqued() == kept)
    }
}
