import NamusKitCore
import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI

/// How long the app's work on a request's action lives: to its end, whatever becomes of the bar, which tells how it
/// went only while it's there.
extension RequestActionBarTests {
    /// The bar the tests tap, on its own, drawn as a profile shows it and announcing to `heard`: a request the person
    /// sent, which they can remind the other person of.
    private static func remindBar(
        heard: HeardAnnouncements,
        _ perform: @escaping @MainActor (RequestAction) async throws -> Void
    ) -> DrawnAccessibility {
        DrawnAccessibility(
            RequestActionBar(status: .sent, actions: [.remind], perform: perform)
                .frame(width: 390)
                .environment(\.announcer, Announcer { heard.announce($0) }),
            theme: .solid
        )
    }

    /// Whether the bar's button waits, reading "In progress", while the app works on its action.
    private static func waits(_ drawn: DrawnAccessibility) -> Bool {
        drawn.applied.contains(ButtonLoadingLook.accessibility(isLoading: true))
    }

    /// The bar went while the app sent a reminder, and the reminder still went: the bar, gone, said "Reminder sent"
    /// all the same, over whatever screen the person had moved to.
    @Test("An action that ends after the bar has gone runs to its end, and the bar says nothing of it")
    func endsAfterTheBarHasGone() async throws {
        let gate = LoadGate()
        let heard = HeardAnnouncements()
        let drawn = Self.remindBar(heard: heard) { _ in await gate.load() }
        try drawn.activate()
        drawn.redraw()
        await settle()
        try #require(gate.started == 1, "the app is sending the reminder")
        try #require(heard.words == ["In progress"], "the button waits")
        drawn.show(false)
        gate.open()
        await settle()
        #expect(gate.finished == 1, "the reminder went")
        #expect(gate.cancelled == 0, "never cut off as the bar went")
        #expect(heard.words == ["In progress"], "nothing more: the bar that would say so has gone")
    }

    @Test("An action that ends while the bar is there is announced, and the bar offers its actions again")
    func endsWhileTheBarIsThere() async throws {
        let gate = LoadGate()
        let heard = HeardAnnouncements()
        let drawn = Self.remindBar(heard: heard) { _ in await gate.load() }
        try drawn.activate()
        drawn.redraw()
        await settle()
        try #require(gate.started == 1)
        drawn.redraw()
        #expect(Self.waits(drawn), "the button waits while the app works")
        gate.open()
        await settle()
        drawn.redraw()
        #expect(heard.words == ["In progress", "Reminder sent"])
        #expect(!Self.waits(drawn))
    }

    /// The app's own cancellation of its work counted as a failure: written at error, and said as "Couldn't do that".
    @Test("An action the app cancels is no failure: nothing is written")
    func cancelledByTheApp() async {
        let log = ComponentLog()
        let events = RequestActionBarEvents(log: log.log)
        let ending = await RequestActionBarLook.run(.remind, events: events) { _ in throw CancellationError() }
        #expect(ending == .cancelled)
        #expect(log.written.isEmpty)
    }
}
