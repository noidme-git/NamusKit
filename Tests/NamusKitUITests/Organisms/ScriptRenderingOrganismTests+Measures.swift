import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI

/// The measures, places and contacts organisms, with their words in Hindi, Tamil and Telugu, at the default text size
/// and the largest, on a narrow phone: the words show whole, wrapped rather than cut short, and nothing is drawn
/// outside the view.
extension ScriptRenderingOrganismTests {
    @Test(
        "A threshold note's sentence shows whole over its bar",
        arguments: ScriptSample.all, ScriptRenderingTests.textSizes
    )
    func thresholdNote(sample: ScriptSample, textSize: DynamicTypeSize) throws {
        try ComponentScripts.checkNarrowTitle(sample.title, textSize: textSize) { sentence in
            ThresholdNote(sentence, progress: 1)
        }
    }

    @Test(
        "A completeness card's next step, or All done, shows whole beside or under its ring, in the script's digits",
        arguments: ScriptSample.all, ScriptRenderingTests.textSizes
    )
    func completenessCard(sample: ScriptSample, textSize: DynamicTypeSize) throws {
        try ComponentScripts.checkNarrowTitle(sample.title, textSize: textSize) { step in
            CompletenessCard(value: 0.6, nextStep: step) {}
        }
        let card = CompletenessCard(value: 0.7, nextStep: Text(verbatim: sample.label)) {}
        try ComponentScripts.expectInside(
            card,
            textSize: textSize,
            locale: sample.nativeDigits,
            width: ComponentScripts.narrowWidth
        )
        // The ring grows half as large again at most, and its value with the text, so where text grows to the
        // largest sizes the value no longer fits inside the ring even shrunk, and isn't drawn.
        let textGrows = OffscreenDrawing.textGrowsWithTextSize
        try withKnownIssue("""
            The ring's limit: at accessibility text sizes on iOS its value doesn't fit inside it, so it isn't shown; \
            VoiceOver still reads it
            """) {
            let isNative = try ComponentScripts.drawsNativeDigits(
                card,
                sample: sample,
                textSize: textSize,
                width: ComponentScripts.narrowWidth
            )
            #expect(isNative, "drawn in the script's digits")
        } when: {
            textGrows && textSize.isAccessibilitySize
        }
        // Complete, the kit's "All done" and its checkmark, one part, beside the ring or under it.
        try ComponentScripts.expectInside(
            CompletenessCard(value: 1, nextStep: Text(verbatim: sample.label)) {},
            textSize: textSize,
            locale: Locale(identifier: sample.language),
            width: ComponentScripts.narrowWidth
        )
    }

    @Test(
        "A table draws inside a narrow phone; at the largest size its rows stack and a long title shows whole",
        arguments: ScriptSample.all, ScriptRenderingTests.textSizes
    )
    func dataTable(sample: ScriptSample, textSize: DynamicTypeSize) throws {
        func table(_ title: Text) -> DataTable {
            DataTable(
                columns: [
                    DataTable.Column(id: "label", title: Text(verbatim: sample.label)),
                    DataTable.Column(id: "title", title: title)
                ],
                rows: [
                    DataTable.Row(id: "one", header: Text(verbatim: sample.label), cells: [Text(verbatim: sample.name)])
                ]
            )
        }
        try ComponentScripts.expectInside(
            table(Text(verbatim: sample.title)),
            textSize: textSize,
            width: ComponentScripts.narrowWidth
        )
        guard textSize.isAccessibilitySize else { return }
        try ComponentScripts.checkNarrowTitle(sample.title, textSize: textSize, make: table)
    }

    @Test(
        "A place's name and address show whole beside its symbol, or under it, and its distance in the script's digits",
        arguments: ScriptSample.all, ScriptRenderingTests.textSizes
    )
    func placeRow(sample: ScriptSample, textSize: DynamicTypeSize) throws {
        try ComponentScripts.checkNarrowTitle(sample.title, textSize: textSize) { name in
            PlaceRow(name, address: Text(verbatim: sample.label), index: 0) {}
        }
        let place = PlaceRow(
            Text(verbatim: sample.label),
            distance: Measurement(value: 7, unit: .kilometers),
            index: 0,
            isChosen: true
        ) {}
        try ComponentScripts.expectNativeDigits(
            place,
            sample: sample,
            textSize: textSize,
            width: ComponentScripts.narrowWidth
        )
    }

    @Test(
        "A shared contact's line shows whole under the name, with its buttons inside a narrow phone",
        arguments: ScriptSample.all, ScriptRenderingTests.textSizes
    )
    func sharedContactCard(sample: ScriptSample, textSize: DynamicTypeSize) throws {
        try ComponentScripts.checkNarrowTitle(sample.title, textSize: textSize) { line in
            SharedContactCard(sample.name, subtitle: line, relation: .unknown) {} onAction: { _ in }
        }
    }
}
