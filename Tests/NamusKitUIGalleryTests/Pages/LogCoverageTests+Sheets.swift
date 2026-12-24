import NamusKitCore
import NamusKitUITesting
import SwiftUI
@testable import NamusKitUI

extension LogCoverageTests {
    /// Draws a ``SheetTemplate`` as it shows, then gone, as when it's swiped down; then at an accessibility text size,
    /// where it opens at the large detent, shown and gone again.
    static func driveSheetTemplate(_ log: Log) -> [Written] {
        func sheet(isShown: Bool, textSize: DynamicTypeSize = .large) -> some View {
            Shown(isShown: isShown) {
                SheetTemplate(Text(verbatim: appText)) {
                    Text(verbatim: appText)
                }
                .frame(width: 358, height: 480)
            }
            .environment(\.dynamicTypeSize, textSize)
            .log(log)
        }
        let stage = Stage(sheet(isShown: true))
        stage.show(sheet(isShown: false))
        stage.show(sheet(isShown: true, textSize: .accessibility3))
        stage.show(sheet(isShown: false, textSize: .accessibility3))
        return [
            Written(.notice, "presented detent=medium"),
            Written(.info, "closed source=elsewhere"),
            Written(.notice, "presented detent=large"),
            Written(.info, "closed source=elsewhere")
        ]
    }
}
