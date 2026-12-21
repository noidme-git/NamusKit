import NamusKitCore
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
}
