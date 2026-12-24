import NamusKitCore
import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI

/// A footer the app may or may not have as it runs, and the words a deleted item draws.
extension BubbleTests {
    /// A translation the app hasn't got for this item: no footer, though the app's code can show one.
    static let noTranslation: String? = nil

    /// The person's own bubble of `style` holding `content`, with `footer` under it where the app has one as it runs.
    static func bubble(style: BubbleStyle, footer: String?, content: () -> some View) -> some View {
        Bubble(
            side: .trailing,
            date: moment,
            status: .read,
            style: style,
            footer: footer.map { Text(verbatim: $0) },
            content: content
        )
        .frame(width: 360)
    }

    /// The same bubble, with no footer at all.
    static func bubble(style: BubbleStyle, content: () -> some View) -> some View {
        Bubble(side: .trailing, date: moment, status: .read, style: style, content: content)
            .frame(width: 360)
    }

    /// A photo, 220 points wide.
    static var photoContent: some View {
        MediaThumbnail(photo) {}
            .frame(width: 220)
    }

    /// Two emoji.
    static var emojiContent: Text {
        Text(verbatim: "🎉🎉")
    }

    /// A media bubble with no translation drew in a thin frame, its time under the photo, and two emoji on a padded
    /// bubble: the footer counted by its type, which a footer builder's `if let` gave whether or not the app had a
    /// translation. The footer is now a `Text?`, there or not as the app runs.
    @Test("With no footer as the app runs, a photo alone draws bare with its time over it, and emoji alone unframed")
    func footerAbsentAtRuntime() throws {
        let photo = try ScriptDrawing.draw(Self.bubble(style: .media, footer: Self.noTranslation) {
            Self.photoContent
        }, textSize: .large)
        let barePhoto = try ScriptDrawing.draw(Self.bubble(style: .media) { Self.photoContent }, textSize: .large)
        #expect(ScriptDrawing.differ(photo, barePhoto) == false, "a photo with no footer is bare, its time over it")
        let captioned = try ScriptDrawing.draw(Self.bubble(style: .media, footer: "Platform 3") {
            Self.photoContent
        }, textSize: .large)
        #expect(ScriptDrawing.differ(captioned, barePhoto), "a footer frames the photo thinly, its time under it")

        let emoji = try ScriptDrawing.draw(Self.bubble(style: .emoji, footer: Self.noTranslation) {
            Self.emojiContent
        }, textSize: .large)
        let bareEmoji = try ScriptDrawing.draw(Self.bubble(style: .emoji) { Self.emojiContent }, textSize: .large)
        #expect(ScriptDrawing.differ(emoji, bareEmoji) == false, "emoji with no footer draw unframed")
        let translated = try ScriptDrawing.draw(Self.bubble(style: .emoji, footer: "Party") {
            Self.emojiContent
        }, textSize: .large)
        #expect(ScriptDrawing.differ(translated, bareEmoji), "a footer puts emoji on the bubble's surface")
    }

    /// The deleted item said its words through a `Label` the tests never read off the drawing.
    @Test("A deleted item draws the kit's words for deleted content, read without its symbol, the time after them")
    func deletedWordsDrawn() {
        let applied = AppliedAccessibilityReading.values(in: Self.deletedBubble.frame(width: 360))
        let words = applied.map(AccessibilityWords.init)
        #expect(words.contains { $0.label == "This message was deleted" }, "\(words)")
        #expect(applied.contains(BubbleLook.deletedAccessibility))
        #expect(BubbleLook.deletedAccessibility.element == .ignoringParts, "the symbol says what the words do")
    }

    /// Someone's deleted item, the first of their run in a group.
    static var deletedBubble: some View {
        Bubble.deleted(side: .leading, run: .first, date: moment, sender: sender)
    }
}
