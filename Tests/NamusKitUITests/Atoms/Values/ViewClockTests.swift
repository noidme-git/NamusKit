import NamusKitCore
import NamusKitTesting
import SwiftUI
import Testing
@testable import NamusKitUI

@MainActor
struct ViewClockTests {
    @Test("A view clock's stopwatch times on the clock it's given, so a test moves a view's time by hand")
    func timesOnItsClock() {
        let clock = ManualClock()
        let stopwatch = ViewClock(clock).stopwatch()
        #expect(stopwatch.elapsed == .zero)
        clock.advance(by: .seconds(4))
        #expect(stopwatch.elapsed == .seconds(4))
    }

    /// A test's clock stands still until the test moves it; the system's moves on its own, within a few reads.
    @Test("The environment's view clock is the system's, which moves on its own, unless a test puts its own")
    func defaultIsTheSystems() {
        let stopwatch = EnvironmentValues().viewClock.stopwatch()
        let moves = (0..<1_000_000).contains { _ in stopwatch.elapsed > .zero }
        #expect(moves)
        #expect(stopwatch.elapsed < .seconds(60), "a stopwatch that starts now")
    }
}
