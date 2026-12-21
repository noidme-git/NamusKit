import SwiftUI
import Testing
@testable import NamusKitUI

/// The bid panel drawn whole: in every theme and direction, at the largest text size, and in each script.
extension BidPanelTests {
    @Test(
        "It draws whole in every theme, in either direction, open and ended",
        arguments: Theme.Family.allCases, ComponentDirection.directions
    )
    func directions(family: Theme.Family, direction: LayoutDirection) throws {
        let panels = VStack(spacing: 8) {
            Self.face(bid: Self.rupees(13_000))
            Self.face(Self.state(isClosed: true, reserve: .met, standing: .won))
        }
        .padding(20)
        try ComponentDirection.expectDraws(panels, width: 430, height: 560, family: family, direction: direction)
    }

    @Test("At the largest text size it stays inside a narrow phone", arguments: ScriptRenderingTests.textSizes)
    func largest(textSize: DynamicTypeSize) throws {
        try ComponentScripts.expectInside(
            BidPanelFace(
                state: Self.state(),
                now: Self.now,
                bid: .constant(Self.rupees(13_000)),
                suggestedBids: Self.suggestions,
                refusal: ValidationMessage(String("Bid at least ₹12,500"), reason: .tooShort),
                words: Self.words,
                placeBid: { _ in }
            ),
            textSize: textSize,
            width: ComponentScripts.narrowWidth
        )
    }

    @Test(
        "Its words and amounts in each script show inside a narrow phone, in the script's digits",
        arguments: ScriptSample.all, ScriptRenderingTests.textSizes
    )
    func scripts(sample: ScriptSample, textSize: DynamicTypeSize) throws {
        let words = BidPanel.Words(
            currentBid: Text(verbatim: sample.label),
            bids: { _ in Text(verbatim: sample.label) },
            standing: { _ in LocalizedStringResource(stringLiteral: sample.title) },
            reserve: { _ in LocalizedStringResource(stringLiteral: sample.label) },
            ended: Text(verbatim: sample.label),
            maximumBid: Text(verbatim: sample.label),
            placeBid: Text(verbatim: sample.label)
        )
        let panel = BidPanelFace(
            state: Self.state(),
            now: Self.now,
            bid: .constant(nil),
            suggestedBids: Self.suggestions,
            refusal: nil,
            words: words,
            placeBid: { _ in }
        )
        try ComponentScripts.expectNativeDigits(
            panel,
            sample: sample,
            textSize: textSize,
            width: ComponentScripts.narrowWidth
        )
    }
}
