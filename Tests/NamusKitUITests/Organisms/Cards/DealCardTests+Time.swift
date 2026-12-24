import NamusKitCore
import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI

/// The deal card's times as they run on the system's clock: the countdown to its end, which a grid of cards keeps
/// quiet, and the time to its start, which never warns.
extension DealCardTests {
    /// The deals in a grid often end together, so a card that announced its countdown would talk over the others.
    @Test("Its countdown is read when VoiceOver reaches it, and never announced as its phase changes")
    func countdownStaysQuiet() {
        let log = ComponentLog()
        let heard = HeardAnnouncements()
        // The countdown reads the system's clock, so the ends are set from it, hours apart from the warning's edge.
        let start = Date.now
        func card(endingIn seconds: TimeInterval) -> some View {
            Self.face(at: start, ends: start.addingTimeInterval(seconds))
                .environment(\.announcer, Announcer { heard.announce($0) })
                .environment(\.locale, Locale(identifier: "en"))
                .log(log.log)
        }
        let stage = Stage(card(endingIn: 3 * Self.hour))
        stage.show(card(endingIn: 30 * 60))
        let countdown = log.sink.entries.filter { $0.category == CountdownEvents.category }.map(\.message)
        #expect(countdown.contains("phaseChanged phase=endingSoon"), "its countdown started warning")
        #expect(heard.words.isEmpty, "and said nothing")
        #expect(!countdown.contains { $0.hasPrefix("announced") })
    }

    /// Nothing ends at a deal's start, so the time to it keeps the plain look to the last second.
    @Test("The time to its start never turns the warning's colour, even in the last hour before it")
    func startNeverWarns() {
        let log = ComponentLog()
        let start = Date.now
        let opening = DealCard.Opening(start.addingTimeInterval(30 * 60), label: Text(verbatim: "Starts in"))
        let card = Self.face(at: start, ends: start.addingTimeInterval(5 * Self.hour), opening: opening)
        _ = AppliedAccessibilityReading.values(in: card.log(log.log))
        let countdown = log.sink.entries.filter { $0.category == CountdownEvents.category }.map(\.message)
        #expect(countdown == ["appeared phase=running"])
    }
}
