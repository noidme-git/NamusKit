import NamusKitCore
import SwiftUI
@testable import NamusKitUI

extension LogCoverageTests {
    /// Draws a ``CategoryBrowserTemplate`` loaded, then offline, then gone.
    static func driveCategoryBrowserTemplate(_ log: Log) -> [Written] {
        func browser(isShown: Bool = true, phase: ContentPhase = .loaded) -> some View {
            Shown(isShown: isShown) {
                CategoryBrowserTemplate(
                    items: RailSplitTests.aisles(3),
                    selection: .constant("aisle-0"),
                    phase: phase
                ) { _ in
                    Text(verbatim: appText)
                } pane: { _ in
                    Text(verbatim: appText)
                }
                .frame(width: 390, height: 640)
            }
            .log(log)
        }
        let stage = Stage(browser())
        stage.show(browser(phase: .offline(lastUpdated: nil)))
        stage.show(browser(isShown: false, phase: .offline(lastUpdated: nil)))
        return [
            Written(.notice, "appeared phase=loaded"),
            Written(.notice, "phaseChanged phase=offline"),
            Written(.notice, "disappeared")
        ]
    }
}
