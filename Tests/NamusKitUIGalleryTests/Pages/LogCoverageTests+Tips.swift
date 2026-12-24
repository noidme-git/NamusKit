import NamusKitCore
import NamusKitUITesting
import SwiftUI
@testable import NamusKitUI

extension LogCoverageTests {
    /// Draws a tip on the theme's card, shows another tip in its place, taps its second action and closes it, and
    /// returns what it writes. The card is the one ``TipCardStyle`` draws for each tip, fed plain values, as TipKit's
    /// datastore is the app's.
    static func driveTip(_ log: Log) -> [Written] {
        let actions = [
            TipCardStyle.Action(id: appText, title: Text(verbatim: appText)) {},
            TipCardStyle.Action(id: "second " + appText, title: Text(verbatim: appText)) {}
        ]
        func card(id: String) -> some View {
            TipCardStyle.Card(
                tipID: id,
                image: Image(systemName: appText),
                title: Text(verbatim: appText),
                message: Text(verbatim: appText),
                actions: actions,
                close: {}
            )
            .log(log)
        }
        let stage = Stage(card(id: appText))
        stage.show(card(id: "next " + appText))
        // Taps go through the seams the card's buttons call.
        let events = TipCardEvents(log: log)
        TipCardStyle.Card.perform(actions[1], at: 1, events: events)
        TipCardStyle.Card.close({}, events: events)
        return [
            Written(.debug, "shown id=<redacted>"),
            Written(.debug, "shown id=<redacted>"),
            Written(.info, "actionTapped index=1"),
            Written(.info, "dismissed")
        ]
    }
}
