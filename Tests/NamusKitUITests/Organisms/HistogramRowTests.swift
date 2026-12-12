import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

@MainActor
struct HistogramRowTests {
    @Test("The bar fills to the share within 0 and 1, and to nothing for a share that isn't a number")
    func shownFraction() {
        #expect(HistogramRowLook.shownFraction(0.67) == 0.67)
        #expect(HistogramRowLook.shownFraction(-0.2) == 0)
        #expect(HistogramRowLook.shownFraction(1.4) == 1)
        #expect(HistogramRowLook.shownFraction(.nan) == 0)
    }

    @Test("VoiceOver reads the words, then the count with the app's noun and the share rounded down to a whole percent")
    func spokenWords() {
        let noun: (Int) -> Text = { Text(verbatim: $0 == 1 ? "rating" : "ratings") }
        let value = HistogramRowLook.value(count: 812, noun: noun, fraction: 0.679)
        let accessibility = HistogramRowLook.accessibility(
            title: Text(verbatim: "5 stars"),
            value: value,
            isSelected: true,
            isInteractive: true
        )
        #expect(accessibility.spokenGivenLabel == "5 stars")
        #expect(accessibility.value?.spokenEnglish == "812 ratings, 67%")
        #expect(accessibility.traits.contains(.isSelected))
        #expect(accessibility.element == .asDrawn, "a row people act on is the button the system reads")
        #expect(accessibility.inputLabels.map(\.spokenEnglish) == ["5 stars"], "Voice Control answers to its words")
    }

    @Test("A row people don't act on is one element read by its words, with nothing for Voice Control")
    func readOnly() {
        let accessibility = HistogramRowLook.accessibility(
            title: Text(verbatim: "1 star"),
            value: HistogramRowLook.value(count: 0, noun: nil, fraction: 0),
            isSelected: false,
            isInteractive: false
        )
        #expect(accessibility.element == .ignoringParts)
        #expect(accessibility.value?.spokenEnglish == "0, 0%")
        #expect(!accessibility.traits.contains(.isSelected))
        #expect(accessibility.inputLabels.isEmpty)
    }

    @Test("A tap writes the bucket at info, then runs the action; selecting it writes at debug; never its words")
    func logs() {
        let log = ComponentLog()
        var taps = 0
        HistogramRowLook.tap(bucket: 4, events: HistogramRowEvents(log: log.log)) { taps += 1 }
        HistogramRowEvents(log: log.log).selected(bucket: 4, isSelected: true)
        #expect(taps == 1)
        #expect(log.written == [
            LogCoverageTests.Written(.info, "tapped bucket=4"),
            LogCoverageTests.Written(.debug, "selected bucket=4 isSelected=true")
        ])
        #expect(log.sink.entries.allSatisfy { $0.category == HistogramRowEvents.category })
    }

    @Test(
        "The words sit at the leading edge, in every theme and both directions",
        arguments: Theme.Family.allCases, ComponentDirection.directions
    )
    func leadingWords(family: Theme.Family, direction: LayoutDirection) throws {
        let row = HistogramRow(ComponentDirection.probe(ComponentDirection.red), fraction: 0.5, count: 12, bucket: 5) {}
            .frame(width: 240)
        try ComponentDirection.expect(
            ComponentDirection.red,
            isLeading: true,
            in: row,
            family: family,
            direction: direction
        )
    }

    @Test(
        "Words in Hindi, Tamil and Telugu show whole beside the count, at every text size, on a narrow phone",
        arguments: ScriptSample.all, ScriptRenderingTests.textSizes
    )
    func scripts(sample: ScriptSample, textSize: DynamicTypeSize) throws {
        try ComponentScripts.checkNarrowTitle(sample.title, textSize: textSize) { title in
            HistogramRow(title, fraction: 0.4, count: 1_204, bucket: 5) {}
        }
    }

    @Test("The count is drawn in the script's own digits and stays inside the row", arguments: ScriptSample.all)
    func nativeDigits(sample: ScriptSample) throws {
        try ComponentScripts.expectNativeDigits(
            HistogramRow(Text(verbatim: sample.label), fraction: 0.4, count: 1_204, bucket: 5),
            sample: sample,
            textSize: .accessibility5,
            width: ComponentScripts.narrowWidth
        )
    }
}
