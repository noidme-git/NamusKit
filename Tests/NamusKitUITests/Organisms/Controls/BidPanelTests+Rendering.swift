import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI

/// The bid panel drawn whole: in every theme and direction, at the largest text size, and in each script; and how its
/// highest bid changes.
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
                words: Self.words,
                problem: ValidationMessage(String("Bid at least ₹12,500"), reason: .tooShort),
                placeBid: { _ in nil }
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
            words: words,
            placeBid: { _ in nil }
        )
        try ComponentScripts.expectNativeDigits(
            panel,
            sample: sample,
            textSize: textSize,
            width: ComponentScripts.narrowWidth
        )
    }

    /// The highest bid jumped from one amount to the next as another person bid, unless the app animated its whole
    /// state. The Mac draws no animation off screen, so the choice is read where the panel's source makes it.
    @Test("The highest bid rolls to the next as the app's state changes, timed by the theme's motion")
    func highestBidRolls() throws {
        let path = "Organisms/Controls/BidPanel.swift"
        let file = try #require(try KitSources.files(withExtension: "swift").first { $0.path == path })
        let code = KitSources.code(of: file.text)
        #expect(code.contains(/PriceText\(current, emphasis: \.prominent\)\s*\.motion\(\.standard, value: current\)/))
        #expect(try ContentTransitionSources.changesNumbersThroughTheOwner("Molecules/Text/PriceText.swift"))
    }
}
