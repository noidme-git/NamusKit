#if os(macOS)
import AppKit
import NamusKitUITesting
import SwiftUI
import Testing

/// A window's slide of its scroll view, which the window lays out step by step itself: what goes from view hears it
/// with no frames from the display, which gives none while it's asleep.
@MainActor
struct WindowedViewTests {
    @Test("A slide lays out every step, so a page it takes wholly out of view hears it go, and hears it come back")
    func aSlideIsHeardStepByStep() throws {
        let heard = HeldValue<[Bool]>([])
        let window = WindowedView(TwoPages(firstShows: heard), size: TwoPages.size)
        defer { window.close() }
        try #require(heard.value.last == true, "the first page shows")
        heard.value = []

        #expect(window.slideScroll(by: CGVector(dx: TwoPages.size.width, dy: 0)))

        #expect(heard.value == [false, true], "it went from view, then came back")
    }

    @Test("A window with no scroll view has nothing to slide")
    func nothingToSlide() {
        let window = WindowedView(Color.clear)
        defer { window.close() }

        #expect(!window.slideScroll(by: CGVector(dx: 100, dy: 0)))
    }

    /// A slide took its count of steps from its caller, and a count below one stopped the whole test run.
    @Test("A slide takes ten steps there and ten back, laying the view out after each")
    func aSlideTakesTenStepsEachWay() {
        let offsets = HeldValue<[CGFloat]>([])
        let window = WindowedView(TwoPages(firstShows: HeldValue([]), firstOffsets: offsets), size: TwoPages.size)
        defer { window.close() }
        offsets.value = []

        #expect(window.slideScroll(by: CGVector(dx: 100, dy: 0)))

        let there: [CGFloat] = [10, 20, 30, 40, 50, 60, 70, 80, 90, 100]
        let back: [CGFloat] = [90, 80, 70, 60, 50, 40, 30, 20, 10, 0]
        #expect(offsets.value.map { -$0.rounded() } == there + back, "how far the first page had slid, at each step")
    }

    @Test("A window's wait stops asking once what it waits for holds")
    func settleStopsOnceDone() {
        let window = WindowedView(Color.clear)
        defer { window.close() }
        var asked = 0

        window.settle(turns: 10) {
            asked += 1
            return true
        }

        #expect(asked == 1)
    }
}

/// Two pages side by side in a lazy stack, in a scroll view one page wide, the first telling whether any of it shows
/// in the scroll view each time that changes, and where it lies across it, measured as it's laid out: none shows once
/// the scroll view's edge alone meets it.
private struct TwoPages: View {
    /// How large the scroll view and each page are.
    static let size = CGSize(width: 300, height: 200)

    let firstShows: HeldValue<[Bool]>
    var firstOffsets = HeldValue<[CGFloat]>([])

    var body: some View {
        ScrollView(.horizontal) {
            LazyHStack(spacing: 0) {
                Color.clear
                    .frame(width: Self.size.width, height: Self.size.height)
                    .onGeometryChange(for: Bool.self) { proxy in
                        guard let shown = proxy.bounds(of: .scrollView) else { return true }
                        return CGRect(origin: .zero, size: proxy.size).intersection(shown).width > 0
                    } action: { shows in
                        firstShows.value.append(shows)
                    }
                    .onGeometryChange(for: CGFloat.self) { proxy in
                        proxy.frame(in: .scrollView).minX
                    } action: { offset in
                        firstOffsets.value.append(offset)
                    }
                Color.clear
                    .frame(width: Self.size.width, height: Self.size.height)
            }
        }
    }
}
#endif
