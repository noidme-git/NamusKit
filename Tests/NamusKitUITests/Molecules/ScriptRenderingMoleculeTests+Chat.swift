import SwiftUI
import Testing
@testable import NamusKitUI

/// The conversation molecules, with their words in Hindi, Tamil and Telugu, at the default text size and the largest,
/// at their ideal width and on a narrow phone: the words show whole, wrapped rather than cut short, over nothing but
/// the view's background, and nothing is drawn outside the view.
extension ScriptRenderingMoleculeTests {
    @Test(
        "A notice's words, beside its symbol and action, show whole and draw over neither",
        arguments: ScriptSample.all, ScriptRenderingTests.textSizes
    )
    func inlineNotice(sample: ScriptSample, textSize: DynamicTypeSize) throws {
        try ComponentScripts.checkNarrowTitle(sample.title, textSize: textSize) { title in
            InlineNotice(title, systemImage: "lock.fill", action: InlineNotice.Action(Text(verbatim: sample.label)) {})
        }
        try ComponentScripts.checkNarrowTitle(sample.title, textSize: textSize) { title in
            InlineNotice(title, style: .band)
        }
    }

    @Test(
        "A message's flags, \"Edited\" and time, in the kit's words in the script's language, stay whole and inside",
        arguments: ScriptSample.all, ScriptRenderingTests.textSizes
    )
    func timestampLine(sample: ScriptSample, textSize: DynamicTypeSize) throws {
        let locale = try #require(BuiltStrings.languages[sample.language])
        let line = TimestampLine(
            Date(timeIntervalSince1970: 1_796_000_000),
            status: .read,
            flags: [.edited, .starred, .pinned, .disappearing, .protected]
        )
        try ComponentScripts.expectInside(line, textSize: textSize, locale: locale)
        try ComponentScripts.expectInside(line, textSize: textSize, locale: locale, width: ComponentScripts.narrowWidth)
    }
}
