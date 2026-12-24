import NamusKitCore
import NamusKitUITesting
import SwiftUI
@testable import NamusKitUI

extension LogCoverageTests {
    /// Draws a ``TabbedTemplate`` with a header marked to fold, then gone; then folds its header and brings in a held
    /// bar through the events its screen writes.
    static func driveTabbedTemplate(_ log: Log) -> [Written] {
        func tabbed(isShown: Bool = true) -> some View {
            Shown(isShown: isShown) {
                TabbedTemplate(selection: .constant(0), tabs: [0, 1]) { _ in
                    Text(verbatim: appText)
                } pane: { _ in
                    Text(verbatim: appText)
                } header: {
                    Text(verbatim: appText)
                        .foldsOnScroll()
                }
                .frame(width: 390, height: 640)
            }
            .log(log)
        }
        let stage = Stage(tabbed())
        stage.show(tabbed(isShown: false))
        let events = TabbedTemplateEvents(log: log)
        events.chrome(isFolded: true)
        events.barShown()
        return [
            Written(.notice, "appeared phase=loaded"),
            Written(.notice, "disappeared"),
            Written(.debug, "chrome state=folded"),
            Written(.debug, "barShown")
        ]
    }
}
