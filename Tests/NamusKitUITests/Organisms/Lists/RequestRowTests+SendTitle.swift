import NamusKitCore
import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI

extension RequestRowTests {
    /// A row whose request ran out offered the kit's "Send Request", while the profile's bar, given the app's words,
    /// said "Send interest": one act under two names.
    @Test("Given the app's words for sending, the row's send action says them, as the request bar's button does")
    func sendTitle() async throws {
        var chosen: [RequestAction] = []
        let row = RequestRow(
            Self.asha,
            status: .expired,
            date: Self.moment,
            sendTitle: Text(verbatim: "Send interest")
        ) {} perform: { chosen.append($0) }
        let drawn = DrawnAccessibility(row.frame(width: 360))
        try drawn.performAction(named: "Send interest")
        for _ in 0..<20 where chosen.isEmpty {
            await Task.yield()
            drawn.redraw()
        }
        #expect(chosen == [.send])
        let plain = RequestRow(Self.asha, status: .expired, date: Self.moment) {} perform: { _ in }
        try DrawnAccessibility(plain.frame(width: 360)).performAction(named: "Send Request")
    }
}
