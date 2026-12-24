import NamusKitCore
import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI

/// The bars a template's screen pins: they keep what they are while the content changes what it draws; where the
/// frame draws a template's top bar, by phase and text size; and placeholders cut at the room the bars leave.
extension TemplateFrameTests {
    @Test(
        "Where the arrangement pins the top bar, it's pinned in every phase, whatever the template's content does",
        arguments: [ContentPhase.loading, .loaded, .empty, .failed, .offline(lastUpdated: nil)],
        TemplateFrameLook.TopBarScrolling.allCases
    )
    func topBarPins(phase: ContentPhase, scrolling: TemplateFrameLook.TopBarScrolling) {
        let place = TemplateFrameLook.topBarPlace(
            in: phase,
            arrangement: Self.phone(stacksContent: false),
            scrolling: scrolling
        )
        #expect(place == .pinned)
    }

    @Test(
        "A top bar that never scrolls, as a search field, stays pinned in every phase, even at accessibility sizes",
        arguments: [ContentPhase.loading, .loaded, .empty, .failed, .offline(lastUpdated: nil)]
    )
    func topBarNeverScrolls(phase: ContentPhase) {
        let place = TemplateFrameLook.topBarPlace(
            in: phase,
            arrangement: Self.phone(stacksContent: true),
            scrolling: .never
        )
        #expect(place == .pinned)
    }

    @Test(
        "At accessibility text sizes, while none of the template's content shows, the top bar leads the frame's column",
        arguments: [ContentPhase.loading, .empty, .failed],
        [TemplateFrameLook.TopBarScrolling.withContent, .overContent]
    )
    func topBarLeadsTheColumn(phase: ContentPhase, scrolling: TemplateFrameLook.TopBarScrolling) {
        let place = TemplateFrameLook.topBarPlace(
            in: phase,
            arrangement: Self.phone(stacksContent: true),
            scrolling: scrolling
        )
        #expect(place == .column)
    }

    @Test(
        "At accessibility text sizes the content holds the top bar, but content that doesn't scroll has it pinned",
        arguments: [ContentPhase.loaded, .offline(lastUpdated: nil)]
    )
    func topBarWithTheContent(phase: ContentPhase) {
        let stacked = Self.phone(stacksContent: true)
        #expect(TemplateFrameLook.topBarPlace(in: phase, arrangement: stacked, scrolling: .withContent) == .content)
        #expect(TemplateFrameLook.topBarPlace(in: phase, arrangement: stacked, scrolling: .overContent) == .pinned)
    }

    @Test("Placeholders taller than the room the bars leave are cut at the screen's foot, under a short or tall bar")
    func placeholdersCutAtTheFoot() throws {
        for barHeight: CGFloat in [4, 140] {
            let frame = TemplateFrame(ListTemplateEvents.self, phase: .loading, refresh: nil) { _ in
                EmptyView()
            } placeholder: { _ in
                Color(ComponentDirection.red).frame(height: 2_000)
            } empty: {
                EmptyView()
            } failure: {
                EmptyView()
            } top: {
                Color(ComponentDirection.red).frame(height: barHeight)
            } bottom: {
                EmptyView()
            }
            try ComponentDirection.expectDraws(frame, width: 390, height: 640, family: .solid, direction: .leftToRight)
        }
        let grid = GridTemplate(phase: .loading) {
            Text(verbatim: "Card")
        } filters: {
            Color(ComponentDirection.red).frame(height: 4)
        }
        try ComponentDirection.expectDraws(grid, width: 390, height: 640, family: .solid, direction: .leftToRight)
    }

    /// A phone's arrangement with the standard layout, at a text size where the theme `stacksContent` or not.
    private static func phone(stacksContent: Bool) -> TemplateArrangement {
        TemplateArrangement(width: 390, sizeClass: .compact, layout: .standard, stacksContent: stacksContent)
    }

    @Test("A screen's bars stay while its content switches what it draws, as a frame's phases do: a banner shows once")
    func barsOutliveTheContent() {
        let sink = InMemoryLogSink()
        func screen(showsRows: Bool) -> some View {
            TemplateScreen(ListTemplateEvents.self) { _ in
                if showsRows {
                    Text(verbatim: Written.appText)
                } else {
                    Color.clear
                }
            } bars: {
                Banner(Text(verbatim: Written.appText))
            }
            .frame(width: 390, height: 640)
            .log(Log(category: "app", sink: sink, minimumLevel: .notice))
        }
        let stage = Stage(screen(showsRows: false))
        stage.show(screen(showsRows: true))
        stage.show(screen(showsRows: false))
        let banner = sink.entries.filter { $0.category == BannerEvents.category }.map(\.message)
        #expect(banner.count == 1, "the banner was drawn anew")
        #expect(banner.first?.hasPrefix("appeared") == true)
    }
}
