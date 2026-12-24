import NamusKitCore
import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI

/// What a shelf tells VoiceOver of a failure: nothing where nobody asked, as its line is read when VoiceOver gets
/// there, and once that loading again failed after its own Try Again.
extension ShelfTests {
    /// A shelf announced "Couldn't load" each time it moved to its failure line, a load or refresh nobody asked for
    /// included, so a screen of shelves that went offline said it once a shelf, and never said which.
    @Test("A failure nobody asked for isn't announced: VoiceOver reads its line when it gets there")
    func failureNotAnnounced() {
        let heard = HeardAnnouncements()
        let announcer = Announcer { heard.announce($0) }
        let stage = Stage(Self.shelf(.loading, failure: Self.failureLine).environment(\.announcer, announcer))
        stage.show(Self.shelf(.failed, failure: Self.failureLine).environment(\.announcer, announcer))
        stage.show(Self.shelf(.loaded, failure: Self.failureLine).environment(\.announcer, announcer))
        stage.show(Self.shelf(.failed, failure: Self.failureLine).environment(\.announcer, announcer))
        #expect(heard.words.isEmpty)
    }

    @Test("After the shelf's own Try Again, a failure again is announced once, Still couldn't load; a success isn't")
    func retryFailureAnnounced() async throws {
        let heard = HeardAnnouncements()
        let place = ShelfPlace()
        let drawn = DrawnAccessibility(ShelfPlaceView(place: place).environment(\.announcer, Announcer {
            heard.announce($0)
        }))
        // Try Again, as VoiceOver's double tap runs it: the app loads again, then fails again.
        try drawn.activate { $0 == ContentLineLook.retryAccessibility }
        #expect(place.phase.kind == .loading)
        await Self.settle(drawn)
        place.phase = .failed
        await Self.settle(drawn)
        #expect(heard.words == ["Still couldn't load"])
        // The tap is settled: a later failure, after the cards came back, isn't announced.
        place.phase = .loaded
        await Self.settle(drawn)
        place.phase = .failed
        await Self.settle(drawn)
        #expect(heard.words == ["Still couldn't load"])
        // Try Again that brings the cards back says nothing.
        try drawn.activate { $0 == ContentLineLook.retryAccessibility }
        await Self.settle(drawn)
        place.phase = .loaded
        await Self.settle(drawn)
        #expect(heard.words == ["Still couldn't load"])
    }

    /// Draws `drawn` again a few times, letting the change to the app's state reach it, as a screen's next updates do.
    static func settle(_ drawn: DrawnAccessibility) async {
        for _ in 0..<5 {
            await Task.yield()
            drawn.redraw()
        }
    }
}

/// Where a test's shelf stands, as the app's state holds it: failed until its Try Again loads again.
@MainActor
@Observable
final class ShelfPlace {
    /// The shelf's phase.
    var phase = ContentPhase.failed
}

/// A test's shelf in the phase its place holds, whose Try Again loads again, as an app's does.
struct ShelfPlaceView: View {
    let place: ShelfPlace

    var body: some View {
        ShelfTests.shelf(place.phase, failure: ShelfTests.failureLine, onRetry: { place.phase = .loading })
    }
}
