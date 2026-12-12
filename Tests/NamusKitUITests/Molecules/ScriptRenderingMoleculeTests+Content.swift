import SwiftUI
import Testing
@testable import NamusKitUI

/// The content molecules, with their words in Hindi, Tamil and Telugu, at the default text size and the largest, at
/// their ideal width and on a narrow phone: the words show whole, wrapped rather than cut short, over nothing but the
/// view's background, and nothing is drawn outside the view.
extension ScriptRenderingMoleculeTests {
    @Test(
        "A section header's title, beside its count and action, shows whole and draws over neither",
        arguments: ScriptSample.all, ScriptRenderingTests.textSizes
    )
    func sectionHeader(sample: ScriptSample, textSize: DynamicTypeSize) throws {
        try ComponentScripts.checkNarrowTitle(sample.title, textSize: textSize) { title in
            SectionHeader(title, count: 12, actionTitle: Text(verbatim: sample.label)) {}
        }
    }

    @Test(
        "Words shown whole show every line, and draw over nothing",
        arguments: ScriptSample.all, ScriptRenderingTests.textSizes
    )
    func expandableText(sample: ScriptSample, textSize: DynamicTypeSize) throws {
        try ComponentScripts.checkNarrowTitle(sample.title, textSize: textSize) { title in
            ExpandableText(title, collapsedLines: 2, isExpanded: .constant(true))
        }
    }
}
