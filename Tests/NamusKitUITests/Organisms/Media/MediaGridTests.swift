import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

@MainActor
struct MediaGridTests {
    typealias Written = LogCoverageTests.Written
    private typealias Look = MediaGridLook

    /// Two months: three photos in December, then a video and a photo in November.
    static let sections = [
        MediaGrid.Section(id: "2026-12", title: Text(verbatim: "December"), items: [
            GalleryItem(id: "beach-0", image: ImageReference(id: "beach-0")),
            GalleryItem(id: "beach-1", image: ImageReference(id: "beach-1")),
            GalleryItem(id: "beach-2", image: ImageReference(id: "beach-2"))
        ]),
        MediaGrid.Section(id: "2026-11", title: Text(verbatim: "November"), items: [
            GalleryItem(id: "clip", image: ImageReference(id: "clip"), kind: .video(length: .seconds(42))),
            GalleryItem(id: "hills", image: ImageReference(id: "hills"))
        ])
    ]

    static let nothing: (GalleryItem.ID) -> Void = { _ in }

    @Test("A tap opens the item through the app, written at info with its place among all the grid's items")
    func opens() {
        let log = ComponentLog()
        var opened: [GalleryItem.ID] = []
        Look.open("clip", in: Self.sections, events: MediaGridEvents(log: log.log)) { opened.append($0) }
        #expect(opened == ["clip"])
        #expect(log.written == [Written(.info, "opened index=3")])
    }

    @Test("While it selects, a tap ticks or unticks the item instead, written with whether it's ticked now")
    func toggles() {
        let log = ComponentLog()
        let selection = HeldValue<Set<GalleryItem.ID>>([])
        let events = MediaGridEvents(log: log.log)
        Look.toggle("beach-1", in: Self.sections, selection: selection.binding, events: events)
        #expect(selection.value == ["beach-1"])
        Look.toggle("hills", in: Self.sections, selection: selection.binding, events: events)
        Look.toggle("beach-1", in: Self.sections, selection: selection.binding, events: events)
        #expect(selection.value == ["hills"])
        #expect(log.written == [
            Written(.info, "toggled isOn=true index=1"),
            Written(.info, "toggled isOn=true index=4"),
            Written(.info, "toggled isOn=false index=1")
        ])
        #expect(!log.written.contains { $0.message.contains("beach") || $0.message.contains("hills") })
    }

    @Test("It asks the app for more once the last item shows, never while the app is loading more already")
    func needsMore() {
        #expect(Look.needsMore(after: "hills", in: Self.sections, isLoadingMore: false))
        #expect(!Look.needsMore(after: "hills", in: Self.sections, isLoadingMore: true))
        #expect(!Look.needsMore(after: "beach-2", in: Self.sections, isLoadingMore: false), "the end of a month")
        #expect(!Look.needsMore(after: "clip", in: [], isLoadingMore: false))
        let log = ComponentLog()
        var asked = 0
        Look.askForMore(sections: Self.sections.count, events: MediaGridEvents(log: log.log)) { asked += 1 }
        #expect(asked == 1)
        #expect(log.written == [Written(.debug, "needsMore sections=2")])
    }

    @Test("Tiles are at least the tokens' side at the theme's density, twice that at accessibility text sizes")
    func tileSide() {
        let standard = ResolvedTheme(theme: .solid, settings: .standard)
        let large = ResolvedTheme(theme: .solid, settings: AccessibilityPreferences(dynamicTypeSize: .accessibility3))
        let side = MediaGridMetrics(MediaGridTokens(), in: standard).tileSide
        #expect(side == (88 * standard.density.scale).rounded())
        #expect(MediaGridMetrics(MediaGridTokens(), in: large).tileSide == side * 2, "fewer columns at large sizes")
        #expect(MediaGridMetrics(MediaGridTokens(), in: standard).spacing == standard.spacing.xxSmall)
        let custom = MediaGridMetrics(MediaGridTokens(tileMinimumSide: 120, spacing: 6), in: standard)
        #expect(custom.tileSide == (120 * standard.density.scale).rounded())
        #expect(custom.spacing == (6 * standard.density.scale).rounded())
        let overridden = MediaGridTokens(tileMinimumSide: 100).overridden(by: MediaGridTokens(spacing: 1))
        #expect(overridden == MediaGridTokens(tileMinimumSide: 100, spacing: 1))
    }

    /// A tile's side had no floor but zero, so a token of 0 laid out dozens of columns of slivers, and one of 30 about
    /// eleven columns of tiles too small to tap.
    @Test("A tile is never smaller than the least tap area, whatever the tokens say, and twice that at large sizes")
    func tileSideFloor() {
        let standard = ResolvedTheme(theme: .solid, settings: .standard)
        let large = ResolvedTheme(theme: .solid, settings: AccessibilityPreferences(dynamicTypeSize: .accessibility3))
        for side in [-4, 0, HitArea.minimumSize / 2] {
            let tokens = MediaGridTokens(tileMinimumSide: side)
            #expect(MediaGridMetrics(tokens, in: standard).tileSide == HitArea.minimumSize, "\(side)")
            #expect(MediaGridMetrics(tokens, in: large).tileSide == HitArea.minimumSize * 2, "\(side)")
        }
    }

    @Test("It writes each section's heading as it shows, by its place, and nothing of what the sections hold")
    func sectionsShown() {
        let log = ComponentLog()
        _ = Stage(MediaGrid(Self.sections, onOpen: Self.nothing).frame(width: 360).log(log.log))
        // Its thumbnails' pictures write under their own categories. A lazy grid makes its headings in no promised
        // order, so the entries are compared as a set.
        let written = log.sink.entries.filter { $0.category == MediaGridEvents.category }.map(Written.init)
        #expect(written.count == 2)
        #expect(Set(written.map(\.message)) == ["section index=0", "section index=1"])
        #expect(written.allSatisfy { $0.level == .debug })
        #expect(!log.written.contains { $0.message.contains("December") || $0.message.contains("2026") })
    }

    @Test("VoiceOver reads each heading, then each item as its thumbnail's button, and opens it from there")
    func accessibility() throws {
        let log = ComponentLog()
        var opened: [GalleryItem.ID] = []
        let grid = DrawnAccessibility(
            MediaGrid(Self.sections) { opened.append($0) }
                .frame(width: 360)
                .log(log.log)
        )
        // Drawn with no loader, each thumbnail reads as still loading; none of the fixtures' pictures has a label.
        let picture = LoadedImageReading(.loading, of: ImageReference(id: "any"), hasLoader: false)
        let photo = MediaThumbnailLook.accessibility(kind: .photo, picture: picture)
        let video = MediaThumbnailLook.accessibility(kind: .video(length: .seconds(42)), picture: picture)
        #expect(grid.applied.count { $0 == photo } == 4)
        #expect(grid.applied.count { $0 == video } == 1)
        #expect(grid.applied.count { $0 == SectionHeaderLook.titleAccessibility } == 2, "each section a heading")
        #expect(!grid.applied.contains(Look.tileAccessibility(isSelecting: true, isSelected: false)))
        try grid.activate { $0 == video }
        #expect(opened == ["clip"])
    }

    @Test("While it selects, each item is one button, selected while ticked, and activating it ticks it")
    func selecting() throws {
        let selection = HeldValue<Set<GalleryItem.ID>>(["beach-0"])
        var opened: [GalleryItem.ID] = []
        let grid = DrawnAccessibility(
            MediaGrid(Self.sections, selection: selection.binding) { opened.append($0) }
                .frame(width: 360)
        )
        let ticked = Look.tileAccessibility(isSelecting: true, isSelected: true)
        let unticked = Look.tileAccessibility(isSelecting: true, isSelected: false)
        #expect(ticked.traits == [.isButton, .isSelected])
        #expect(grid.applied.count { $0 == ticked } == 1)
        #expect(grid.applied.count { $0 == unticked } == 4)
        try grid.activate { $0 == unticked }
        #expect(selection.value.count == 2, "one more ticked")
        #expect(opened.isEmpty, "a tile that's ticked never opens")
    }

    @Test(
        "It draws whole in every theme, from the leading edge in either direction, selecting or not",
        arguments: Theme.Family.allCases, ComponentDirection.directions
    )
    func directions(family: Theme.Family, direction: LayoutDirection) throws {
        let grids = VStack(spacing: 8) {
            MediaGrid(Self.sections, onOpen: Self.nothing)
            MediaGrid(Self.sections, selection: .constant(["clip"]), isLoadingMore: true, onOpen: Self.nothing)
        }
        try ComponentDirection.expectDraws(grids, width: 360, height: 760, family: family, direction: direction)
    }

    @Test("At the largest text size it stays inside a narrow screen", arguments: ScriptRenderingTests.textSizes)
    func largest(textSize: DynamicTypeSize) throws {
        try ComponentScripts.expectInside(
            MediaGrid(Self.sections, onOpen: Self.nothing),
            textSize: textSize,
            width: ComponentScripts.narrowWidth
        )
    }

    @Test(
        "A section's heading in each script shows whole on a narrow phone, at the default size and the largest",
        arguments: ScriptSample.all, ScriptRenderingTests.textSizes
    )
    func scripts(sample: ScriptSample, textSize: DynamicTypeSize) throws {
        try ComponentScripts.checkNarrowTitle(sample.title, textSize: textSize) { title in
            MediaGrid([MediaGrid.Section(id: "month", title: title, items: [Self.sections[1].items[1]])]) { _ in }
        }
    }
}
