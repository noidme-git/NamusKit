import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI

struct RatingSymbolTests {
    /// A share given to a symbol, and the fill it draws.
    struct FillCase: Sendable, CustomTestStringConvertible {
        let share: Double
        let fill: RatingFill

        var testDescription: String {
            "\(share)"
        }
    }

    @Test("A symbol is empty at 0 or below, full at 1 or above, and filled by the share between", arguments: [
        FillCase(share: 0, fill: .empty),
        FillCase(share: -0.5, fill: .empty),
        FillCase(share: -.infinity, fill: .empty),
        FillCase(share: .nan, fill: .empty),
        FillCase(share: 0.5, fill: .partial(0.5)),
        FillCase(share: 0.01, fill: .partial(0.01)),
        FillCase(share: 0.99, fill: .partial(0.99)),
        FillCase(share: 1, fill: .full),
        FillCase(share: 3, fill: .full),
        FillCase(share: .infinity, fill: .full)
    ])
    func fill(of testCase: FillCase) {
        let fill = RatingFill(testCase.share)
        #expect(fill == testCase.fill)
        #expect((0...1).contains(fill.share))
    }

    @Test("In a row showing 4.3, the first four symbols are full, the fifth filled to 0.3, and any after it empty")
    func row() {
        let fills = (1...6).map { RatingFill(position: $0, rating: 4.3) }
        #expect(Array(fills.prefix(4)) == Array(repeating: .full, count: 4))
        #expect(abs(fills[4].share - 0.3) < 1e-9)
        #expect(fills[5] == .empty)
    }

    @Test("A whole rating fills whole symbols; none, or one that isn't a number, fills none", arguments: [0.0, 3, 5])
    func wholeRatings(rating: Double) {
        let fills = (1...5).map { RatingFill(position: $0, rating: rating) }
        #expect(fills.filter { $0 == .full }.count == Int(rating))
        #expect(fills.allSatisfy { $0 == .full || $0 == .empty })
        #expect((1...5).allSatisfy { RatingFill(position: $0, rating: .nan) == .empty })
    }

    @Test("A displayed symbol sits beside subheadline text; one people rate with is title-sized")
    func sizes() {
        #expect(RatingSymbol.Size.display.textStyle == .subheadline)
        #expect(RatingSymbol.Size.input.textStyle == .title)
    }

    @Test("A displayed symbol grows with the text at every size; one people rate with, to the second accessibility one")
    func textSizes() {
        let display = RatingSymbol.Size.display.textSizes
        #expect(display.lowerBound == DynamicTypeSize.allCases.first && display.upperBound == .accessibility5)
        let input = RatingSymbol.Size.input.textSizes
        #expect(input.lowerBound == DynamicTypeSize.allCases.first && input.upperBound == .accessibility2)
    }

    /// A row of five title-sized stars grew past a phone's width at the largest text sizes.
    @Test(
        "A symbol people rate with is drawn no larger at the largest text size than at the second accessibility size",
        .enabled("Only where text grows with the text size, as on iOS") {
            await OffscreenDrawing.textGrowsWithTextSize
        }
    )
    @MainActor
    func inputStopsGrowing() throws {
        func image(_ textSize: DynamicTypeSize) throws -> CGImage {
            let symbol = RatingSymbol(fill: 1, size: .input).theme(.solid).dynamicTypeSize(textSize)
            return try #require(OffscreenDrawing.image(of: symbol, scale: 1))
        }
        let largest = try image(.accessibility5)
        let stopped = try image(.accessibility2)
        #expect(largest.width == stopped.width && largest.height == stopped.height)
    }
}

struct RatingSymbolAccessibilityTests {
    @Test("VoiceOver skips it, since the view showing the rating reads all of it")
    func hidden() {
        #expect(RatingSymbol.accessibility.isHidden)
        #expect(!RatingSymbol.accessibility.isControl)
    }
}
