import NamusKitCore
import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI

/// The bubble's styles, its footer, a deleted item and reply.
extension BubbleTests {
    /// A photo the bubbles hold, drawn as the kit's placeholder: no loader is set.
    static let photo = ImageReference(id: "station-photo")

    @Test("Words sit on the surface; a photo alone sits bare, framed thinly with words round it; emoji alone unframed")
    func framing() {
        #expect(BubbleLook.framing(.standard, isDeleted: false, hasPartsAround: false) == .padded)
        #expect(BubbleLook.framing(.standard, isDeleted: false, hasPartsAround: true) == .padded)
        #expect(BubbleLook.framing(.media, isDeleted: false, hasPartsAround: false) == .bare)
        #expect(BubbleLook.framing(.media, isDeleted: false, hasPartsAround: true) == .thin)
        #expect(BubbleLook.framing(.emoji, isDeleted: false, hasPartsAround: false) == .unframed)
        #expect(BubbleLook.framing(.emoji, isDeleted: false, hasPartsAround: true) == .padded)
        let deleted = BubbleLook.framing(.media, isDeleted: true, hasPartsAround: false)
        #expect(deleted == .padded, "a deleted message says so in words")
        #expect(BubbleLook.framing(.emoji, isDeleted: true, hasPartsAround: false) == .padded)
    }

    @Test("Words round the content are a sender's name where it shows, Forwarded, a quote or a footer")
    func partsAround() {
        #expect(!BubbleLook.hasPartsAround(showsSender: false, isForwarded: false, hasQuote: false, hasFooter: false))
        #expect(BubbleLook.hasPartsAround(showsSender: true, isForwarded: false, hasQuote: false, hasFooter: false))
        #expect(BubbleLook.hasPartsAround(showsSender: false, isForwarded: true, hasQuote: false, hasFooter: false))
        #expect(BubbleLook.hasPartsAround(showsSender: false, isForwarded: false, hasQuote: true, hasFooter: false))
        #expect(BubbleLook.hasPartsAround(showsSender: false, isForwarded: false, hasQuote: false, hasFooter: true))
    }

    @Test("The time sits on a shade over a photo unless words follow it, and under words and under emoji")
    func timePlacement() {
        #expect(BubbleLook.timeIsOverContent(.bare, hasFooter: false))
        #expect(BubbleLook.timeIsOverContent(.thin, hasFooter: false))
        #expect(!BubbleLook.timeIsOverContent(.thin, hasFooter: true), "a caption's words come before the time")
        #expect(!BubbleLook.timeIsOverContent(.padded, hasFooter: false))
        #expect(!BubbleLook.timeIsOverContent(.unframed, hasFooter: false))
    }

    @Test("A reply runs the app's action, written at info with how it was asked for and nothing of the item")
    func reply() {
        #expect(String(localized: BubbleLook.replyWords) == "Reply")
        let log = ComponentLog()
        let events = BubbleEvents(log: log.log)
        var replied = 0
        BubbleLook.reply(source: .gesture, events: events) { replied += 1 }
        BubbleLook.reply(source: .accessibilityAction, events: events) { replied += 1 }
        #expect(replied == 2)
        #expect(log.written == [
            Written(.info, "replied source=gesture"),
            Written(.info, "replied source=accessibilityAction")
        ])
    }

    @Test("Drawn where the app replies, Reply is among the bubble's named actions and replies; elsewhere it isn't")
    func replyDrawn() throws {
        let log = ComponentLog()
        var replied = 0
        let drawn = DrawnAccessibility(
            Bubble(
                side: .leading,
                date: Self.moment,
                onReply: { replied += 1 },
                content: { Text(verbatim: Self.words) }
            )
            .frame(width: 360)
            .log(log.log)
        )
        #expect(drawn.applied.contains(BubbleLook.accessibility(offersRetry: false, offersReply: true)))
        try drawn.performAction(named: "Reply")
        #expect(replied == 1)
        #expect(log.written.contains(Written(.info, "replied source=accessibilityAction")))
        #expect(!log.written.contains { $0.message.contains("station") })
        let without = DrawnAccessibility(Self.bubble())
        #expect(throws: DrawnAccessibility.Missing.self) { try without.performAction(named: "Reply") }
    }

    @Test("A deleted item is one element, as any bubble, and says so in the kit's words for deleted content")
    func deleted() throws {
        #expect(String(localized: try #require(ContentKind.deleted.kitWords)) == "This message was deleted")
        let drawn = DrawnAccessibility(
            Bubble.deleted(side: .leading, run: .first, date: Self.moment, sender: Self.sender).frame(width: 360)
        )
        #expect(drawn.applied.contains(BubbleLook.accessibility(offersRetry: false)))
        #expect(throws: DrawnAccessibility.Missing.self) { try drawn.performAction(named: "Reply") }
    }

    @Test("A footer, a photo alone or with a quote, emoji alone and a deleted item each stay one element")
    func stylesDrawn() {
        let footer = AppliedAccessibilityReading.values(in: Self.translated)
        #expect(footer.contains(BubbleLook.accessibility(offersRetry: false, offersReply: true)))
        let photos = AppliedAccessibilityReading.values(in: Self.photos)
        #expect(photos.contains(BubbleLook.accessibility(offersRetry: false)))
        let emoji = AppliedAccessibilityReading.values(in: Self.emoji)
        #expect(emoji.contains(BubbleLook.accessibility(offersRetry: false)))
    }

    @Test(
        "Its styles, a footer and a deleted item draw in each direction, in every theme",
        arguments: Theme.Family.allCases, ComponentDirection.directions
    )
    func stylesInEachDirection(family: Theme.Family, direction: LayoutDirection) throws {
        // Room around them for an elevated theme's shadow and an outlined or high-contrast theme's edge.
        let all = VStack(spacing: 8) {
            Self.translated
            Self.photos
            Self.emoji
            Bubble.deleted(side: .trailing, date: Self.moment)
        }
        .frame(width: 360)
        .padding(20)
        try ComponentDirection.expectDraws(all, width: 400, height: 900, family: family, direction: direction)
    }

    @Test("At the largest text size a footer, emoji and a deleted item stay inside a narrow screen",
          arguments: ScriptRenderingTests.textSizes)
    func stylesAtLargest(textSize: DynamicTypeSize) throws {
        try ComponentScripts.expectInside(
            VStack(spacing: 8) {
                Self.translated
                Self.emoji
                Bubble.deleted(side: .leading, run: .first, date: Self.moment, sender: Self.sender)
            },
            textSize: textSize,
            width: ComponentScripts.narrowWidth
        )
    }

    /// Someone's words, with their translation under them, which the person may reply to.
    static var translated: some View {
        Bubble(
            side: .leading,
            run: .first,
            date: moment,
            sender: sender,
            footer: Text(verbatim: "En la estación, junto al reloj"),
            onReply: {},
            content: { Text(verbatim: words) }
        )
    }

    /// A photo alone, then the person's photo answering a quote, in a thin frame.
    static var photos: some View {
        VStack(spacing: 8) {
            Bubble(side: .leading, date: moment, style: .media) {
                MediaThumbnail(photo) {}
                    .frame(width: 220)
            }
            Bubble(side: .trailing, date: moment, status: .delivered, style: .media, quote: quote) {
                MediaThumbnail(photo) {}
                    .frame(width: 220)
            }
        }
    }

    /// Two emoji alone, the person's own.
    static var emoji: some View {
        Bubble(side: .trailing, date: moment, status: .read, style: .emoji) {
            Text(verbatim: "🎉🎉")
        }
    }
}
