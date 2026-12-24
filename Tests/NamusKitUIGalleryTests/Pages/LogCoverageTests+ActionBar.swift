import NamusKitCore
import NamusKitUITesting
import SwiftUI
@testable import NamusKitUI

extension LogCoverageTests {
    /// Draws an ``ActionBar`` whose primary the app disables with its reason, then one whose secondary it disables
    /// without saying why, and returns what the bar writes as each shows disabled: for ``driveActionBar(_:)``.
    static func driveActionBarDisabled(_ log: Log) -> [Written] {
        func bar(reason: String?, secondaryEnabled: Bool) -> some View {
            ActionBar(
                primary: BarAction(appText, disabledReason: reason.map { Text(verbatim: $0) }) {},
                secondary: BarAction(appText, isEnabled: secondaryEnabled) {}
            )
            .log(log)
        }
        let stage = Stage(bar(reason: appText, secondaryEnabled: true))
        stage.show(bar(reason: nil, secondaryEnabled: false))
        return [
            Written(.debug, "disabledShown kind=primary hasReason=true"),
            Written(.debug, "disabledShown kind=secondary hasReason=false")
        ]
    }

    /// Draws an ``ActionBar`` with more leading actions than it shows inline, then chooses the second in its menu
    /// through the seam the menu calls, and returns what the bar writes: for ``driveActionBar(_:)``.
    static func driveActionBarLeading(_ log: Log) -> [Written] {
        let leading = [BarAction(appText, systemImage: appText) {}, BarAction(appText) {}, BarAction(appText) {}]
        _ = Stage(ActionBar(leading: leading, primary: BarAction(appText) {}).log(log))
        ActionBarLook.chooseLeading(leading[1], at: 1, events: ActionBarEvents(log: log))
        return [Written(.info, "overflowChosen index=1")]
    }
}
