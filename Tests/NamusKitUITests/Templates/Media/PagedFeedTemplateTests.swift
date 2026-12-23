import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

/// The paged feed: full-screen pages people page through upwards, each one element with the app's label and actions;
/// its fixed pause and mute; starting muted; the page it's on and its pinned sheet; what it writes; and its layout in
/// both directions and at the largest text size.
@MainActor
struct PagedFeedTemplateTests {
    /// An item of a feed, as an app would pass it: a clip and its colour.
    private struct Clip: Identifiable {
        let id: Int
        let colour: SRGBColor
    }

    private static let clips = [
        Clip(id: 10, colour: ComponentDirection.red),
        Clip(id: 11, colour: ComponentDirection.blue),
        Clip(id: 12, colour: ComponentDirection.red)
    ]

    @Test("The page it's on is the item at the position, or the first before people page")
    func pageIndex() {
        let ids = [10, 11, 12]
        #expect(PagedFeedTemplateLook.index(of: nil, in: ids) == 0)
        #expect(PagedFeedTemplateLook.index(of: 12, in: ids) == 2)
        #expect(PagedFeedTemplateLook.index(of: 99, in: ids) == nil, "an item the feed no longer holds")
        #expect(PagedFeedTemplateLook.index(of: nil, in: [Int]()) == nil, "an empty feed is on no page")
    }

    @Test("The fixed button pauses a page that plays, and plays one that doesn't")
    func playback() {
        #expect(PagedFeedTemplateLook.playback(mayPlay: true) == .playing)
        #expect(PagedFeedTemplateLook.playback(mayPlay: false) == .paused)
    }

    @Test("A page is one element: the app's label, and the app's actions offered by their names")
    func pageReading() {
        let actions = [
            MenuAction(id: "like", Text(verbatim: "Like")) {},
            MenuAction(id: "shop", Text(verbatim: "Shop")) {}
        ]
        let reading = PagedFeedTemplateLook.page(label: Text(verbatim: "A potter at her wheel"), actions: actions)
        #expect(reading.element == .ignoringParts)
        #expect(reading.label == .words(.given(Text(verbatim: "A potter at her wheel"))))
        #expect(reading.actions == [
            ViewAccessibility.NamedAction(.given(Text(verbatim: "Like")), runs: "like"),
            ViewAccessibility.NamedAction(.given(Text(verbatim: "Shop")), runs: "shop")
        ])
    }

    /// A named action ran the app's action and wrote nothing, where every other kit menu writes the item chosen.
    @Test("A named action runs the app's action by its identifier, written at info by its place; one gone, nothing")
    func runsActions() {
        let ran = RanActions()
        let log = ComponentLog()
        let events = PagedFeedTemplateEvents(log: log.log)
        let actions = [
            MenuAction(id: "like", Text(verbatim: "Like")) { ran.ids.append("like") },
            MenuAction(id: "share", Text(verbatim: "Share")) { ran.ids.append("share") }
        ]
        PagedFeedTemplateLook.run("share", in: actions, events: events)
        PagedFeedTemplateLook.run("gone", in: actions, events: events)
        #expect(ran.ids == ["share"])
        #expect(log.written == [LogCoverageTests.Written(.info, "menuItemChosen index=1")])
    }

    @Test("It writes the page at debug, and the pinned sheet opened and the sound turned off or on at info")
    func events() {
        let log = ComponentLog()
        let events = PagedFeedTemplateEvents(log: log.log)
        events.page(2)
        events.pinnedOpened(1)
        events.muted(false)
        events.muted(true)
        #expect(log.written == [
            LogCoverageTests.Written(.debug, "page index=2"),
            LogCoverageTests.Written(.info, "pinnedOpened index=1"),
            LogCoverageTests.Written(.info, "muted isOn=false"),
            LogCoverageTests.Written(.info, "muted isOn=true")
        ])
        #expect(PagedFeedTemplateEvents.category == "ui.paged-feed-template")
    }

    @Test("Every page starts muted, and none plays before the autoplay gate lets it")
    func startsMuted() {
        let recorder = PageRecorder()
        let feed = PagedFeedTemplate(Self.clips, position: .constant(nil), pinnedSheet: .constant(nil)) { _ in
            Text(verbatim: "A clip")
        } page: { clip, mayPlay, isMuted in
            recorder.record(clip.id, mayPlay: mayPlay, isMuted: isMuted)
        } overlay: { _ in
            EmptyView()
        } sheet: { _ in
            Text(verbatim: "Pinned")
        }
        _ = ImageRenderer(content: feed.frame(width: 390, height: 844).theme(Theme.Family.solid.theme)).cgImage
        #expect(!recorder.pages.isEmpty)
        #expect(recorder.pages.allSatisfy { $0.isMuted })
        #expect(recorder.pages.allSatisfy { !$0.mayPlay })
    }

    @Test("The first page fills the screen, the next waits below it")
    func firstPageFills() throws {
        let pixels = try ComponentDirection.draw(
            Self.feed(position: nil).frame(width: 390, height: 844),
            in: .solid,
            direction: .leftToRight
        )
        #expect(pixels.rows(showing: ComponentDirection.red).count > 844, "most of the screen's rows, at two a point")
        #expect(pixels.rows(showing: ComponentDirection.blue).isEmpty)
    }

    @Test("Drawn, it reads as the screen, with the fixed pause and mute as buttons")
    func readings() {
        let applied = AppliedAccessibilityReading.values(in: Self.feed(position: nil).frame(width: 390, height: 844))
        #expect(applied.contains(TemplateFrameLook.frame))
        #expect(applied.filter { $0 == ButtonChromeLook.labelAccessibility }.count >= 2, "pause and mute")
    }

    @Test("A page drawn applies its one element, and VoiceOver's named action runs the app's action")
    func drawnPage() throws {
        let ran = RanActions()
        let actions = [MenuAction(id: "like", Text(verbatim: "Like")) { ran.ids.append("like") }]
        let page = PagedFeedPage(
            mayPlay: .constant(false),
            label: Text(verbatim: "Clip 10"),
            actions: actions,
            margin: 16,
            safeArea: EdgeInsets()
        ) {
            Color.gray
        } overlay: {
            Text(verbatim: "A potter at her wheel")
        }
        let drawn = DrawnAccessibility(page.frame(width: 390, height: 844))
        #expect(drawn.applied.contains(PagedFeedTemplateLook.page(label: Text(verbatim: "Clip 10"), actions: actions)))
        try drawn.performAction(named: "Like")
        #expect(ran.ids == ["like"])
    }

    @Test("Drawn under a log, it writes that it appeared and the first page, never an item's words")
    func drawnLog() {
        let log = ComponentLog()
        _ = ImageRenderer(content: Self.feed(position: nil).frame(width: 390, height: 844).log(log.log)).cgImage
        let written = log.sink.entries.filter { $0.category == PagedFeedTemplateEvents.category }
        #expect(written.map(LogCoverageTests.Written.init) == [
            LogCoverageTests.Written(.notice, "appeared phase=loaded"),
            LogCoverageTests.Written(.debug, "page index=0")
        ])
        #expect(!log.sink.entries.contains { $0.message.contains("Clip") })
    }

    @Test(
        "The app's overlay leads from the leading edge: on the left, or on the right right to left",
        arguments: ComponentDirection.directions
    )
    func overlayLeads(direction: LayoutDirection) throws {
        let feed = PagedFeedTemplate(Self.clips, position: .constant(nil), pinnedSheet: .constant(nil)) { _ in
            Text(verbatim: "A clip")
        } page: { _, _, _ in
            Color.white
        } overlay: { _ in
            ComponentDirection.probe(ComponentDirection.red)
        } sheet: { _ in
            EmptyView()
        }
        .frame(width: 390, height: 844)
        try ComponentDirection.expect(
            ComponentDirection.red,
            isLeading: true,
            in: feed,
            family: .solid,
            direction: direction
        )
    }

    @Test("At the largest text size the page, its overlay and the fixed buttons draw inside the screen")
    func largestText() throws {
        let feed = PagedFeedTemplate(Self.clips, position: .constant(nil)) { _ in
            Text(verbatim: "A clip")
        } page: { _, _, _ in
            Color.gray
        } overlay: { _ in
            Text(verbatim: "A potter at her wheel in Khurja, shaping a bowl from one lump of clay")
        }
        .environment(\.dynamicTypeSize, .accessibility5)
        try ComponentDirection.expectDraws(feed, width: 390, height: 844, family: .solid, direction: .leftToRight)
    }

    #if os(macOS)
    @Test("Settled at a position, it shows that item's page")
    func showsThePosition() throws {
        let pixels = try ComponentDirection.drawSettled(
            Self.feed(position: 11).frame(width: 390, height: 844),
            in: .solid,
            direction: .leftToRight
        )
        #expect(pixels.rows(showing: ComponentDirection.blue).count > 844)
        #expect(pixels.rows(showing: ComponentDirection.red).isEmpty)
    }
    #endif

    /// A feed of ``clips`` at `position`, each page its clip's colour, labelled "Clip" and its identifier.
    private static func feed(position: Int?) -> some View {
        PagedFeedTemplate(clips, position: .constant(position), pinnedSheet: .constant(nil)) { clip in
            Text(verbatim: "Clip \(clip.id)")
        } page: { clip, _, _ in
            Color(clip.colour)
        } overlay: { _ in
            EmptyView()
        } sheet: { _ in
            Text(verbatim: "Pinned")
        }
    }
}

/// What a feed hands each page it draws: whether it may play and whether it's muted.
@MainActor
private final class PageRecorder {
    struct Page {
        let id: Int
        let mayPlay: Bool
        let isMuted: Bool
    }

    private(set) var pages: [Page] = []

    func record(_ id: Int, mayPlay: Bool, isMuted: Bool) -> some View {
        pages.append(Page(id: id, mayPlay: mayPlay, isMuted: isMuted))
        return Color.gray
    }
}

/// The app's actions a test's page ran, by their identifiers.
@MainActor
private final class RanActions {
    var ids: [String] = []
}
