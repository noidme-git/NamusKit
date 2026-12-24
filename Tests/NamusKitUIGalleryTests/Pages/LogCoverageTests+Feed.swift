import NamusKitCore
import NamusKitUITesting
import SwiftUI
@testable import NamusKitUI

extension LogCoverageTests {
    /// Draws a ``PagedFeedTemplate`` on its first page, then gone; then opens an item's pinned sheet and turns the
    /// sound on through the events its buttons and its sheet write.
    static func drivePagedFeedTemplate(_ log: Log) -> [Written] {
        func feed(isShown: Bool = true) -> some View {
            Shown(isShown: isShown) {
                PagedFeedTemplate([0, 1].map(FeedItem.init), position: .constant(nil)) { _ in
                    Text(verbatim: appText)
                } page: { _, _, _ in
                    Text(verbatim: appText)
                } overlay: { _ in
                    Text(verbatim: appText)
                }
                .frame(width: 390, height: 640)
            }
            .log(log)
        }
        let stage = Stage(feed())
        stage.show(feed(isShown: false))
        let events = PagedFeedTemplateEvents(log: log)
        events.pinnedOpened(1)
        events.muted(false)
        return [
            Written(.notice, "appeared phase=loaded"),
            Written(.debug, "page index=0"),
            Written(.notice, "disappeared"),
            Written(.info, "pinnedOpened index=1"),
            Written(.info, "muted isOn=false")
        ]
    }

    /// An item of a feed the drive draws.
    private struct FeedItem: Identifiable {
        let id: Int
    }
}
