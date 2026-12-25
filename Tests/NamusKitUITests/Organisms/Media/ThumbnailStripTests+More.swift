import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI

/// The strip's last picture under the count of the items it doesn't show, "+21", which opens See All.
extension ThumbnailStripTests {
    @Test("The last picture counts the items past those the strip shows; none where it shows them all or none")
    func moreCount() {
        #expect(ThumbnailStripLook.more(count: 24, shown: 3) == 21)
        #expect(ThumbnailStripLook.more(count: 4, shown: 3) == 1)
        #expect(ThumbnailStripLook.more(count: 3, shown: 3) == nil, "every item shows")
        #expect(ThumbnailStripLook.more(count: nil, shown: 3) == nil, "no count from the app")
        #expect(ThumbnailStripLook.more(count: 1, shown: 3) == nil, "a count under those shown counts them")
        #expect(ThumbnailStripLook.more(count: 24, shown: 0) == nil, "no picture to cover")
    }

    @Test("With See All and more items than it shows, VoiceOver reads the last picture as one button, \"21 more\"")
    func moreReading() {
        let covered = ThumbnailStripLook.accessibility(Self.reading(Self.clip), at: 2, of: 3, isSelected: false)
        let more = ThumbnailStripLook.moreAccessibility(21)
        let values = AppliedAccessibilityReading.values(in: Self.titled(count: 24, seeAll: {}))
        // Two pictures open as pictures, so they count to two: none is promised that VoiceOver never reaches.
        for (index, item) in Self.latest.prefix(2).enumerated() {
            let picture = ThumbnailStripLook.accessibility(Self.reading(item), at: index, of: 2, isSelected: false)
            let ofThree = ThumbnailStripLook.accessibility(Self.reading(item), at: index, of: 3, isSelected: false)
            #expect(values.contains(picture), "\(item.id) reads as itself, \(index + 1) of 2")
            #expect(!values.contains(ofThree), "\(item.id) isn't one of three")
        }
        #expect(ThumbnailStripLook.pictureCount(3, hasMore: true) == 2)
        #expect(ThumbnailStripLook.pictureCount(3, hasMore: false) == 3)
        #expect(ThumbnailStripLook.pictureCount(0, hasMore: true) == 0)
        #expect(values.contains(more))
        #expect(!values.contains(covered), "the covered picture reads as the count")
        // Without See All there's nowhere to open the rest; with every item shown there's no rest.
        let withoutSeeAll = AppliedAccessibilityReading.values(in: Self.titled(count: 24))
        #expect(withoutSeeAll.contains(covered) && !withoutSeeAll.contains(more))
        let whole = AppliedAccessibilityReading.values(in: Self.titled(count: 3, seeAll: {}))
        #expect(whole.contains(covered) && !whole.contains(ThumbnailStripLook.moreAccessibility(0)))
        #expect(!whole.contains { $0.label == more.label })
    }

    @Test("Activating the count runs See All, written at info as overflowTapped; the picture under it isn't opened")
    func moreOpensSeeAll() throws {
        let log = ComponentLog()
        var seen = 0
        var opened: [GalleryItem.ID] = []
        let strip = DrawnAccessibility(
            ThumbnailStrip(String("Media, links and docs"), count: 24, items: Self.latest) {
                opened.append($0)
            } onSeeAll: {
                seen += 1
            }
            .frame(width: 320)
            .log(log.log)
        )
        try strip.activate { $0 == ThumbnailStripLook.moreAccessibility(21) }
        #expect(seen == 1)
        #expect(opened.isEmpty)
        let written = log.sink.entries.filter { $0.category == ThumbnailStripEvents.category }
        #expect(written.map { Written($0) } == [Written(.info, "overflowTapped")])
        #expect(!log.written.contains { $0.message.contains("clip") || $0.message.contains("Media") })
    }

    @Test("Opening the rest from the count is written, then runs the app's See All")
    func openMore() {
        let log = ComponentLog()
        var seen = 0
        ThumbnailStripLook.openMore(events: ThumbnailStripEvents(log: log.log)) { seen += 1 }
        #expect(seen == 1)
        #expect(log.written == [Written(.info, "overflowTapped")])
    }

    @Test(
        "The count covers the last picture alone, at the row's trailing end, in every theme and direction",
        arguments: Theme.Family.allCases, ComponentDirection.directions
    )
    func moreCoversTheLastPicture(family: Theme.Family, direction: LayoutDirection) throws {
        let side: CGFloat = 56
        let spacing: CGFloat = 8
        func row(more: ThumbnailRowMore?) -> some View {
            ThumbnailRow(items: Self.latest, selection: nil, side: side, spacing: spacing, more: more) { _ in }
                .frame(width: 240, height: side)
        }
        let covered = try ComponentDirection.draw(
            row(more: ThumbnailRowMore(count: 21) {}),
            in: family,
            direction: direction
        )
        let plain = try ComponentDirection.draw(row(more: nil), in: family, direction: direction)
        // The pictures' columns as drawn without the count, at two pixels a point: the last picture is the one at the
        // trailing end, the right in left-to-right languages and the left in right-to-left ones. Half the space between
        // two pictures is allowed for a theme's shadow, which still keeps the picture before it out.
        let pictures = (0..<plain.width).filter { column in
            (0..<plain.height).contains { row in plain.colour(column: column, row: row).alpha > 0 }
        }
        let leftmost = try #require(pictures.first)
        let rightmost = try #require(pictures.last)
        let picture = Int(side + spacing / 2) * 2
        let lastColumns = direction == .leftToRight
            ? (rightmost + 1 - picture)...rightmost
            : leftmost...(leftmost + picture - 1)
        let changed = (0..<covered.width).filter { column in
            (0..<covered.height).contains { row in
                covered.colour(column: column, row: row) != plain.colour(column: column, row: row)
            }
        }
        #expect(!changed.isEmpty, "\(family), \(direction): the count draws")
        #expect(
            changed.allSatisfy(lastColumns.contains),
            "\(family), \(direction): only over \(lastColumns), not \(changed.first ?? 0)...\(changed.last ?? 0)"
        )
    }

    @Test(
        "The count is drawn in the script's own digits, whole and inside the picture, at every text size",
        arguments: ScriptSample.all, ScriptRenderingTests.textSizes
    )
    func moreInEachScript(sample: ScriptSample, textSize: DynamicTypeSize) throws {
        let side = ThumbnailStripLook.side(nil, in: ResolvedTheme(theme: .glass, settings: .standard))
        func drawn(_ count: Int, locale: Locale) throws -> ScriptDrawing.Drawn {
            let cover = OverflowCover(count: count, look: ThumbnailStripLook.moreText)
                .frame(width: side, height: side)
            return try ScriptDrawing.draw(cover, textSize: textSize, locale: locale)
        }
        for count in [7, 21, 999] {
            let native = try drawn(count, locale: sample.nativeDigits)
            #expect(!native.overflows, "\(count): \(native.reach)")
            // One digit more: alike only if the count already ended in an ellipsis.
            #expect(ScriptDrawing.differ(native, try drawn(count * 10 + 1, locale: sample.nativeDigits)), "\(count)")
            #expect(ScriptDrawing.differ(native, try drawn(count, locale: sample.latinDigits)), "\(count) digits")
        }
    }

    @Test("The count is written short from a thousand, as a compact count is, so it keeps its size on a small picture")
    func moreIsCompact() {
        #expect(OverflowCoverLook.words(21).spokenWords == "+21")
        #expect(OverflowCoverLook.words(999).spokenWords == "+999")
        #expect(OverflowCoverLook.words(6_400).spokenWords == "+6.4K")
        #expect(OverflowCoverLook.words(1_50_000).spokenWords == "+1.5L", "as India writes a lakh")
        #expect(ThumbnailStripLook.moreAccessibility(6_400).englishLabel == "6,400 more", "VoiceOver hears every digit")
    }

    @Test("At the largest text size the count keeps its size, as the picture under it does")
    func moreKeepsItsSize() throws {
        func ink(at size: DynamicTypeSize) throws -> Int {
            let cover = OverflowCover(count: 21, look: ThumbnailStripLook.moreText)
                .frame(width: 44, height: 44)
                .environment(\.dynamicTypeSize, size)
                .theme(.solid)
            return try #require(OffscreenDrawing.image(of: cover).flatMap(Pixels.init)).ink
        }
        #expect(try ink(at: .accessibility5) == ink(at: .large))
    }
}
