import NamusKitCore
import SwiftUI
@testable import NamusKitUI

extension LogCoverageTests {
    /// Draws an ``OrderRow`` whose status, lines, actions and identifier are the app's text, then opens it and chooses
    /// its second action through the seams its buttons call, and returns what it writes.
    static func driveOrderRow(_ log: Log) -> [Written] {
        let words = Text(verbatim: appText)
        let line = CartLine(id: appText, title: words, price: Price(amount: 499, currencyCode: "INR"), issue: words)
        let order = OrderSummary(
            id: appText,
            status: words,
            date: Date(timeIntervalSinceReferenceDate: 820_000_000),
            lines: [OrderSummary.Line(line, quantity: 2)]
        )
        let actions = [MenuAction(id: appText, words) {}, MenuAction(id: "second", words) {}]
        _ = Stage(OrderRow(order, actions: actions) {}.frame(width: 360).log(log))
        let events = OrderRowEvents(log: log)
        OrderRowLook.open(appText, events: events) {}
        OrderRowLook.run("second", in: actions, orderID: appText, events: events)
        // An action the row no longer holds writes nothing.
        OrderRowLook.run("gone", in: actions, orderID: appText, events: events)
        return [
            Written(.info, "opened order=<redacted>"),
            Written(.info, "actionTapped index=1 order=<redacted>")
        ]
    }
}
