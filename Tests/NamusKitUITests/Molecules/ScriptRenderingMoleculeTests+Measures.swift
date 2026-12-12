import SwiftUI
import Testing
@testable import NamusKitUI

/// The scale indicator, with its words in Hindi, Tamil and Telugu, at the default text size and the largest, on a
/// narrow phone: the words show whole, wrapped rather than cut short, and nothing is drawn outside the view.
extension ScriptRenderingMoleculeTests {
    @Test(
        "A scale's words at its ends and middle show whole, side by side or stacked",
        arguments: ScriptSample.all, ScriptRenderingTests.textSizes
    )
    func scaleIndicator(sample: ScriptSample, textSize: DynamicTypeSize) throws {
        try ComponentScripts.checkNarrowTitle(sample.title, textSize: textSize) { words in
            ScaleIndicator(
                value: 0.6,
                leading: words,
                center: Text(verbatim: sample.label),
                trailing: Text(verbatim: sample.label),
                accessibilityValue: words
            )
        }
    }
}
