import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI

/// How large type is drawn at each text size, which what's part of the glyphs grows by.
@MainActor
struct TypeScaleTests {
    @Test("Type in every style is drawn its own size at the default text size")
    func defaultSize() {
        for style in [Font.TextStyle.body, .footnote, .caption, .headline, .largeTitle] {
            #expect(TypeScale.scale(of: style, at: .large) == 1, "\(style)")
        }
    }

    /// A layout metric's scale, which the room for a script's marks grew by, grows more slowly than type: the marks
    /// under a footnote's Telugu line passed the room at the largest size.
    @Test(
        "Type is drawn as much larger as it grows, and a smaller style grows faster, where text grows with its size",
        .enabled("Only where text grows with the text size, as on iOS") {
            await OffscreenDrawing.textGrowsWithTextSize
        }
    )
    func asDrawn() throws {
        func width(_ textSize: DynamicTypeSize) throws -> CGFloat {
            let words = Text(verbatim: "Aa Bb Cc Dd Ee Ff Gg").font(.body).environment(\.dynamicTypeSize, textSize)
            return CGFloat(try #require(OffscreenDrawing.image(of: words, scale: 1)).width)
        }
        let drawn = try width(.accessibility5) / width(.large)
        let scale = TypeScale.scale(of: .body, at: .accessibility5)
        // A larger size sets its letters a little closer, so the words come out a little less than that much wider.
        #expect(drawn <= scale && scale <= drawn * 1.1, "drawn \(drawn) times as wide, at \(scale) times the size")
        #expect(TypeScale.scale(of: .footnote, at: .accessibility5) > scale)
    }
}
