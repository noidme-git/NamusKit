import NamusKitCore
import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI

/// A shelf's See all and Try Again as it draws them: each shows only where it belongs, and running it, as VoiceOver's
/// double tap, Voice Control's "Tap" and Full Keyboard Access do, runs the app's action and writes it.
extension ShelfTests {
    /// What See all applies: the heading's action, run as its tap.
    static var seeAllReading: ViewAccessibility {
        SectionHeaderLook.actionAccessibility(title: Text(KitWords.seeAll), name: nil)
    }

    /// See all and Try Again were tested only through the helpers they call, so a shelf that stopped passing either
    /// action to what it draws still passed every test.
    @Test("See all shows over the cards, and only where the app gives it; running it runs the app's and writes it")
    func seeAllDrawn() throws {
        let log = ComponentLog()
        let seen = HeldValue(0)
        let drawn = DrawnAccessibility(Self.shelf(onSeeAll: { seen.value += 1 }).log(log.log))
        #expect(drawn.applied.contains(Self.seeAllReading))
        try drawn.activate { $0 == Self.seeAllReading }
        #expect(seen.value == 1)
        #expect(log.written.contains(Written(.info, "seeAllTapped")))
        // Without the app's action, or over anything but cards, there's no See all.
        #expect(!AppliedAccessibilityReading.values(in: Self.shelf()).contains(Self.seeAllReading))
        for phase in [ContentPhase.loading, .failed, .empty] {
            let shelf = Self.shelf(
                phase,
                items: [],
                empty: Self.emptyLine,
                failure: Self.failureLine,
                onRetry: {},
                onSeeAll: {}
            )
            #expect(!AppliedAccessibilityReading.values(in: shelf).contains(Self.seeAllReading), "\(phase)")
        }
    }

    @Test("Try Again shows only on a failed shelf's line where the app can load again; it runs the app's and writes it")
    func retryDrawn() throws {
        let log = ComponentLog()
        let retried = HeldValue(0)
        let failed = Self.shelf(.failed, failure: Self.failureLine, onRetry: { retried.value += 1 })
        let drawn = DrawnAccessibility(failed.log(log.log))
        #expect(drawn.applied.contains(ContentLineLook.retryAccessibility))
        try drawn.activate { $0 == ContentLineLook.retryAccessibility }
        #expect(retried.value == 1)
        #expect(log.written.contains(Written(.info, "retryTapped")))
        // Without the app's action, or anywhere but a failure, there's no Try Again.
        let withoutRetry = Self.shelf(.failed, failure: Self.failureLine)
        #expect(!AppliedAccessibilityReading.values(in: withoutRetry).contains(ContentLineLook.retryAccessibility))
        for phase in [ContentPhase.loading, .loaded, .empty] {
            let shelf = Self.shelf(phase, empty: Self.emptyLine, failure: Self.failureLine, onRetry: {})
            #expect(
                !AppliedAccessibilityReading.values(in: shelf).contains(ContentLineLook.retryAccessibility),
                "\(phase)"
            )
        }
    }
}
