import SwiftUI
import Testing
@testable import NamusKitUI

/// The public strip: a section's heading with its count and See all, over the row of pictures.
extension ThumbnailStripTests {
    typealias Written = LogCoverageTests.Written

    /// Two photos and a video, as a conversation's info shows its latest media.
    static let latest = [photos[0], photos[1], clip]

    static func reading(_ item: GalleryItem) -> GalleryItemReading {
        GalleryItemReading(item, stage: .loading, hasLoader: false)
    }

    static func titled(count: Int? = nil, seeAll: (() -> Void)? = nil) -> some View {
        ThumbnailStrip(String("Media, links and docs"), count: count, items: latest, onOpen: { _ in }, onSeeAll: seeAll)
            .frame(width: 320)
    }

    @Test("The heading counts every item there is: the app's count where it gives one, never fewer than it shows")
    func count() {
        #expect(ThumbnailStripLook.count(nil, shown: 3) == 3)
        #expect(ThumbnailStripLook.count(24, shown: 3) == 24, "more than the strip shows")
        #expect(ThumbnailStripLook.count(1, shown: 3) == 3)
    }

    @Test("Activating a picture opens it through the app, written at info with its place; never its identifier or name")
    func open() throws {
        let log = ComponentLog()
        var opened: [GalleryItem.ID] = []
        let strip = DrawnAccessibility(
            ThumbnailStrip(String("Media, links and docs"), count: 24, items: Self.latest) { opened.append($0) }
                .frame(width: 320)
                .log(log.log)
        )
        let video = ThumbnailStripLook.accessibility(Self.reading(Self.clip), at: 2, of: 3, isSelected: false)
        try strip.activate { $0 == video }
        #expect(opened == ["clip"])
        let written = log.sink.entries.filter { $0.category == ThumbnailStripEvents.category }
        #expect(written.map { Written($0) } == [Written(.info, "thumbnailTapped index=2")])
        #expect(!log.written.contains { $0.message.contains("clip") || $0.message.contains("Media") })
    }

    @Test("See all is written at info, then runs the app's action")
    func seeAll() {
        let log = ComponentLog()
        var seen = 0
        ThumbnailStripLook.seeAll(events: ThumbnailStripEvents(log: log.log)) { seen += 1 }
        #expect(seen == 1)
        #expect(log.written == [Written(.info, "seeAllTapped")])
    }

    @Test("See all shows only where the app gives it an action")
    func seeAllOnlyWithAnAction() {
        let seeAll = SectionHeaderLook.actionAccessibility(title: Text(ThumbnailStripLook.seeAllWords), name: nil)
        func actions(_ strip: some View) -> Int {
            AppliedAccessibilityReading.values(in: strip).count { $0 == seeAll }
        }
        #expect(actions(Self.titled(seeAll: {})) == actions(Self.titled()) + 1, "one more button: See all")
    }

    /// See all was proven only through the look's seam, so a body that ran the app's action itself would have lost
    /// the log's entry with every test green.
    @Test("Activating the drawn See all is written at info, then runs the app's action")
    func drawnSeeAll() throws {
        let log = ComponentLog()
        let seen = HeldValue(0)
        let drawn = DrawnAccessibility(
            ThumbnailStrip(String("Media, links and docs"), count: 24, items: Self.latest) { _ in } onSeeAll: {
                seen.value += 1
            }
            .frame(width: 320)
            .log(log.log)
        )
        let seeAll = SectionHeaderLook.actionAccessibility(title: Text(ThumbnailStripLook.seeAllWords), name: nil)
        try drawn.activate { $0 == seeAll }
        #expect(seen.value == 1)
        let own = log.sink.entries.filter { $0.category == ThumbnailStripEvents.category }.map { Written($0) }
        #expect(own == [Written(.info, "seeAllTapped")])
    }

    /// The row built every picture it was given, so an app that passed a conversation's 500 items started 500 loads
    /// for the few on the screen.
    @Test("A long strip loads the pictures near the screen, not every item it's given")
    func longStrip() async {
        let loader = FakeImageLoader(.image)
        let many = (0..<60).map { GalleryItem(id: "photo-\($0)", image: ImageReference(id: "photo-\($0)")) }
        let drawn = DrawnAccessibility(
            ThumbnailStrip(String("Media"), count: 60, items: many) { _ in }
                .frame(width: 320)
                .imageLoader(loader)
        )
        // The settle window: as long as the first loads take to start, and more.
        for _ in 0..<20 {
            await Task.yield()
            drawn.redraw()
        }
        #expect(!loader.pixelSizes.isEmpty, "the pictures on the screen load")
        #expect(loader.pixelSizes.count < 20, "\(loader.pixelSizes.count) of 60 loaded")
    }

    @Test("VoiceOver reads the title and count as one heading, then each picture as a button with its place")
    func accessibility() {
        // Without See all, the last picture isn't covered by the count of the rest (see `moreReading()`).
        let values = AppliedAccessibilityReading.values(in: Self.titled(count: 24))
        #expect(values.count { $0 == SectionHeaderLook.titleAccessibility } == 1)
        for (index, item) in Self.latest.enumerated() {
            let picture = ThumbnailStripLook.accessibility(Self.reading(item), at: index, of: 3, isSelected: false)
            #expect(values.contains(picture), "\(item.id)")
        }
    }

    @Test("With no items it draws nothing and says nothing: no heading, no See all")
    func empty() throws {
        let log = ComponentLog()
        let strip = ThumbnailStrip(String("Photos"), count: 24, items: [], onOpen: { _ in }, onSeeAll: {})
            .frame(width: 320)
        #expect(AppliedAccessibilityReading.values(in: strip).isEmpty)
        _ = Stage(strip.log(log.log))
        #expect(log.written.isEmpty)
    }

    @Test("Its pictures' side and the space between them come from its tokens, over the theme's")
    func tokens() {
        let theme = ResolvedTheme(theme: .solid, settings: .standard)
        let standard = ThumbnailStripMetrics(ThumbnailStripTokens(), in: theme)
        #expect(standard.side == ThumbnailStripLook.side(nil, in: theme))
        #expect(standard.spacing == theme.spacing.xSmall)
        let custom = ThumbnailStripMetrics(ThumbnailStripTokens(side: 64, spacing: 2), in: theme)
        #expect(custom.side == max((64 * theme.density.scale).rounded(), HitArea.minimumSize))
        #expect(custom.spacing == (2 * theme.density.scale).rounded())
        let tiny = ThumbnailStripMetrics(ThumbnailStripTokens(side: 1), in: theme)
        #expect(tiny.side == HitArea.minimumSize, "never under the minimum tap area")
        let overridden = ThumbnailStripTokens(side: 64).overridden(by: ThumbnailStripTokens(spacing: 2))
        #expect(overridden == ThumbnailStripTokens(side: 64, spacing: 2))
    }

    @Test(
        "It draws whole in every theme, from the leading edge in either direction, with See all or without",
        arguments: Theme.Family.allCases, ComponentDirection.directions
    )
    func directions(family: Theme.Family, direction: LayoutDirection) throws {
        let strips = VStack(spacing: 8) {
            Self.titled(count: 24, seeAll: {})
            Self.titled()
        }
        try ComponentDirection.expectDraws(strips, width: 320, height: 200, family: family, direction: direction)
    }

    @Test("At the largest text size it stays inside a narrow screen", arguments: ScriptRenderingTests.textSizes)
    func largest(textSize: DynamicTypeSize) throws {
        try ComponentScripts.expectInside(
            ThumbnailStrip(String("Media"), count: 24, items: Self.latest, onOpen: { _ in }, onSeeAll: {}),
            textSize: textSize,
            width: ComponentScripts.narrowWidth
        )
    }

    @Test(
        "The title in each script shows whole on a narrow phone, at the default size and the largest",
        arguments: ScriptSample.all, ScriptRenderingTests.textSizes
    )
    func scripts(sample: ScriptSample, textSize: DynamicTypeSize) throws {
        try ComponentScripts.checkNarrowTitle(sample.title, textSize: textSize) { title in
            ThumbnailStrip(title, count: 24, items: Self.latest, onOpen: { _ in }, onSeeAll: {})
        }
    }
}
