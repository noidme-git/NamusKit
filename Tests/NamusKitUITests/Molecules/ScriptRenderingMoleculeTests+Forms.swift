import SwiftUI
import Testing
@testable import NamusKitUI

/// The form and common molecules, with their words in Hindi, Tamil and Telugu, at the default text size and the
/// largest, on a narrow phone: the words show whole, wrapped rather than cut short, and nothing is drawn outside the
/// view.
extension ScriptRenderingMoleculeTests {
    @Test(
        "A phone field draws its code in the script's own digits, inside its frame",
        arguments: ScriptSample.all, ScriptRenderingTests.textSizes
    )
    func phoneField(sample: ScriptSample, textSize: DynamicTypeSize) throws {
        try ComponentScripts.expectNativeDigits(
            PhoneField(code: PhoneFieldTests.india, number: .constant("")) {},
            sample: sample,
            textSize: textSize,
            width: ComponentScripts.narrowWidth
        )
    }

    @Test(
        "A phone field's code goes above its number at accessibility sizes, beside it otherwise",
        arguments: ScriptRenderingTests.textSizes
    )
    func phoneFieldStacks(textSize: DynamicTypeSize) throws {
        let accent = Theme.solid.palette(for: .light)[.accent].text
        let drawn = try ScriptDrawing.draw(
            PhoneField(code: PhoneFieldTests.india, number: .constant("")) {},
            textSize: textSize,
            width: ComponentScripts.narrowWidth
        )
        let codeRows = drawn.frame.rows.filter { row in
            drawn.frame.columns.contains { drawn.pixels.shows(accent, column: $0, row: row) }
        }
        let lastCodeRow = try #require(codeRows.last, "the code draws")
        let middle = drawn.frame.centre.row
        if textSize.isAccessibilitySize {
            #expect(lastCodeRow < middle, "the code sits above the number")
        } else {
            #expect(lastCodeRow > middle, "the code sits beside the number, across the field's middle")
        }
    }

    @Test(
        "A cooldown button's title shows whole, ready and cooling down",
        arguments: ScriptSample.all, ScriptRenderingTests.textSizes
    )
    func cooldownButton(sample: ScriptSample, textSize: DynamicTypeSize) throws {
        try ComponentScripts.checkNarrowTitle(sample.title, textSize: textSize) { title in
            CooldownButton(title, availableAt: .distantPast) {}
        }
        try ComponentScripts.expectInside(
            CooldownButton(Text(verbatim: sample.title), availableAt: .distantFuture) {},
            textSize: textSize,
            width: ComponentScripts.narrowWidth
        )
    }

    @Test(
        "A footnote's words, above its Learn more, show whole",
        arguments: ScriptSample.all, ScriptRenderingTests.textSizes
    )
    func footnote(sample: ScriptSample, textSize: DynamicTypeSize) throws {
        try ComponentScripts.checkNarrowTitle(sample.title, textSize: textSize) { words in
            Footnote(words, learnMore: Text(verbatim: sample.label))
        }
    }

    @Test(
        "The sponsored mark and its button draw inside it in each language",
        arguments: ScriptSample.all, ScriptRenderingTests.textSizes
    )
    func sponsoredMark(sample: ScriptSample, textSize: DynamicTypeSize) throws {
        let locale = try #require(BuiltStrings.languages[sample.language])
        try ComponentScripts.expectInside(
            SponsoredMark {},
            textSize: textSize,
            locale: locale,
            width: ComponentScripts.narrowWidth
        )
    }

    @Test(
        "A bar banner's title, beside its symbol, shows whole and draws over neither",
        arguments: ScriptSample.all, ScriptRenderingTests.textSizes
    )
    func bannerBar(sample: ScriptSample, textSize: DynamicTypeSize) throws {
        try ComponentScripts.checkNarrowTitle(sample.title, textSize: textSize) { title in
            Banner(title, systemImage: "wifi.slash", tone: .warning).bannerStyle(.bar)
        }
    }
}
