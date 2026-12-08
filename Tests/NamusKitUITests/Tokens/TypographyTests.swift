import SwiftUI
import Testing
@testable import NamusKitUI

struct TypographyTests {
    /// The text styles available on iOS and macOS.
    static let styles: [Font.TextStyle] = [
        .largeTitle, .title, .title2, .title3, .headline, .subheadline, .body, .callout, .footnote, .caption, .caption2
    ]

    @Test("The standard typography is the system font in its default design")
    func standard() {
        #expect(Typography.standard.design == .default)
        #expect(Typography.standard.fontFamily == nil)
        #expect(Typography() == .standard)
    }

    @Test("A design or a custom family is kept")
    func choices() {
        #expect(Typography(design: .rounded).design == .rounded)
        #expect(Typography(design: .rounded).fontFamily == nil)
        #expect(Typography(fontFamily: "Inter").fontFamily == "Inter")
        #expect(Typography(fontFamily: "Inter").design == .default)
    }

    @Test("Every text style has the system's size at the default text size", arguments: zip(TypographyTests.styles, [
        // iOS: the Large (default) content size category.
        34, 28, 22, 20, 17, 15, 17, 16, 13, 12, 11
    ] as [CGFloat]))
    func pointSizes(style: Font.TextStyle, iOSSize: CGFloat) {
        #if os(macOS)
        let macOSSizes: [Font.TextStyle: CGFloat] = [
            .largeTitle: 26, .title: 22, .title2: 17, .title3: 15, .headline: 13, .subheadline: 11,
            .body: 13, .callout: 12, .footnote: 10, .caption: 10, .caption2: 10
        ]
        #expect(Typography.pointSize(of: style) == macOSSizes[style])
        #else
        #expect(Typography.pointSize(of: style) == iOSSize)
        #endif
    }

    @Test("Headlines are emphasised and everything else is regular", arguments: TypographyTests.styles)
    func weights(style: Font.TextStyle) {
        let weight = Typography.weight(of: style)
        if style == .headline {
            #expect(weight != .regular)
        } else {
            #expect(weight == .regular)
        }
    }

    @Test("Text sizes shrink from the large title to the smallest caption")
    func sizesDescend() {
        let styles: [Font.TextStyle] = [.largeTitle, .title, .title2, .title3, .body, .footnote, .caption2]
        let sizes = styles.map(Typography.pointSize(of:))
        for (larger, smaller) in zip(sizes, sizes.dropFirst()) {
            #expect(larger >= smaller)
        }
    }

    @Test("A custom family gives a different font from the system's")
    func customFamily() {
        #expect(Typography(fontFamily: "Inter").font(.body) != Typography.standard.font(.body))
        #expect(Typography(design: .serif).font(.body) != Typography.standard.font(.body))
    }
}
