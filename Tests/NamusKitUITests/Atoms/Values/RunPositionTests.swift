import Testing
@testable import NamusKitUI

struct RunPositionTests {
    @Test("An item's position follows from the items on each side", arguments: [
        (false, false, RunPosition.alone),
        (false, true, RunPosition.first),
        (true, true, RunPosition.middle),
        (true, false, RunPosition.last)
    ])
    func position(continuesPrevious: Bool, continuesNext: Bool, expected: RunPosition) {
        let position = RunPosition(continuesPrevious: continuesPrevious, continuesNext: continuesNext)
        #expect(position == expected)
        #expect(position.continuesPrevious == continuesPrevious)
        #expect(position.continuesNext == continuesNext)
    }

    @Test("Every position comes from exactly one pair of neighbours")
    func everyPositionOnce() {
        let made = [false, true].flatMap { previous in
            [false, true].map { RunPosition(continuesPrevious: previous, continuesNext: $0) }
        }
        #expect(Set(made) == Set(RunPosition.allCases))
        #expect(made.count == RunPosition.allCases.count)
    }
}
