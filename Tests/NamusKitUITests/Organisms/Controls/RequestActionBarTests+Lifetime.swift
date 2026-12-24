import NamusKitCore
import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI

/// How long the app's work on a request's action lives: to its end, whatever becomes of the bar, which tells how it
/// went only while it's there.
extension RequestActionBarTests {
    /// The bar the tests tap, on its own: a request the person sent, which they can remind the other person of.
    private static func remindBar(_ perform: @escaping @MainActor (RequestAction) async throws -> Void) -> some View {
        RequestActionBar(status: .sent, actions: [.remind], perform: perform)
            .frame(width: 390)
    }

    /// The bar went while the app sent a reminder, and the reminder still went: the bar, gone, said "Reminder sent"
    /// all the same, over whatever screen the person had moved to.
    @Test("An action that ends after the bar has gone runs to its end, and the bar says nothing of it")
    func endsAfterTheBarHasGone() async throws {
        let gate = LoadGate()
        let heard = HeardAnnouncements()
        let drawn = DrawnRequestBar(Self.remindBar { _ in await gate.load() }, heard: heard)
        try drawn.tapFirstButton()
        drawn.redraw()
        await settle()
        try #require(gate.started == 1, "the app is sending the reminder")
        try #require(heard.words == ["In progress"], "the button waits")
        drawn.takeAway()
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
        let drawn = DrawnRequestBar(Self.remindBar { _ in await gate.load() }, heard: heard)
        try drawn.tapFirstButton()
        drawn.redraw()
        await settle()
        try #require(gate.started == 1)
        drawn.redraw()
        #expect(drawn.waits, "the button waits while the app works")
        gate.open()
        await settle()
        drawn.redraw()
        #expect(heard.words == ["In progress", "Reminder sent"])
        #expect(!drawn.waits)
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

/// A request's bar drawn off screen and kept drawn, as a profile shows it, announcing to a test: its first button
/// tapped as VoiceOver's activation does, and the bar taken away, as a screen that goes is.
@MainActor
private final class DrawnRequestBar<Bar: View> {
    private let bar: Bar
    private let heard: HeardAnnouncements
    private let found: FoundPerformers
    private let renderer: ImageRenderer<Shown<AnyView>>

    /// Draws `bar`, announcing to `heard`.
    init(_ bar: Bar, heard: HeardAnnouncements) {
        let found = FoundPerformers()
        self.bar = bar
        self.heard = heard
        self.found = found
        renderer = ImageRenderer(content: Self.shown(bar, isShown: true, heard: heard, found: found))
        redraw()
    }

    /// Whether the bar's button waits, reading "In progress", while the app works on its action.
    var waits: Bool {
        found.performers.contains { $0.accessibility == ButtonLoadingLook.accessibility(isLoading: true) }
    }

    /// Activates the first button that runs an action of its own, as a double tap with VoiceOver does.
    func tapFirstButton() throws {
        let performer = try #require(found.performers.first { $0.accessibility.activation != nil })
        performer.perform(try #require(performer.accessibility.activation))
    }

    /// Draws the bar again, as its state now stands.
    func redraw() {
        _ = renderer.cgImage
    }

    /// Takes the bar away, as a screen that goes does.
    func takeAway() {
        renderer.content = Self.shown(bar, isShown: false, heard: heard, found: found)
        redraw()
    }

    private static func shown(
        _ bar: Bar,
        isShown: Bool,
        heard: HeardAnnouncements,
        found: FoundPerformers
    ) -> Shown<AnyView> {
        Shown(isShown: isShown) {
            AnyView(
                bar
                    .environment(\.announcer, Announcer { heard.announce($0) })
                    .theme(.solid)
                    .overlayPreferenceValue(AppliedAccessibilityActions.self) { performers -> Color in
                        found.performers = performers
                        return Color.clear
                    }
            )
        }
    }
}

/// What a drawing applied, with what runs each value's actions.
private final class FoundPerformers {
    var performers: [AppliedAccessibilityActions.Performer] = []
}
