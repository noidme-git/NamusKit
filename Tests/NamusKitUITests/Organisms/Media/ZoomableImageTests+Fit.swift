import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

/// A photo on a pager's page, told whether its page is in view: one zoomed in whose page leaves view is back at fitting
/// when a person comes back to it; one still in view keeps its zoom.
extension ZoomableImageTests {
    /// A photo zoomed in, moved away from and come back to kept its zoom for as long as its pager kept the page, so
    /// whether a person found it whole hung on the pager's lazy stack.
    @Test(
        "A zoomed picture told its page left view is back at fitting, and still fits once the page is back in view",
        .timeLimit(.minutes(1))
    )
    func leavingViewFits() async throws {
        let log = ComponentLog()
        let drawn = DrawnAccessibility(Self.page(inView: true, log: log.log))
        try drawn.adjust(.increment)
        #expect(await Self.zoom(in: drawn, untilItReads: "200%") == "200%", "zoomed in, its page in view")
        drawn.show(Self.page(inView: false, log: log.log))
        #expect(await Self.zoom(in: drawn, untilItReads: "100%") == "100%", "its page left view: back at fitting")
        drawn.show(Self.page(inView: true, log: log.log))
        #expect(await Self.zoom(in: drawn, untilItReads: "100%") == "100%", "come back to, it shows whole")
        let own = log.sink.entries.filter { $0.category == ZoomableImageEvents.category }
        let fitted = LogCoverageTests.Written(.debug, "fitted reason=leftView")
        #expect(own.map(LogCoverageTests.Written.init).last == fitted, "written once it put the zoom back")
    }

    @Test(
        "A zoomed picture whose page stays in view keeps its zoom; one already fitting writes nothing as it leaves",
        .timeLimit(.minutes(1))
    )
    func stayingInViewKeepsZoom() async throws {
        let log = ComponentLog()
        let drawn = DrawnAccessibility(Self.page(inView: true, log: log.log))
        try drawn.adjust(.increment)
        #expect(await Self.zoom(in: drawn, untilItReads: "200%") == "200%")
        // The pager draws its pages again as it moves, telling the page in view so each time: as many drawings as any
        // change takes to show, so one that put the zoom back would.
        drawn.show(Self.page(inView: true, log: log.log))
        #expect(await Self.zoom(in: drawn, untilItReads: "100%") == "200%", "still in view: it keeps its zoom")
        try drawn.adjust(.decrement)
        #expect(await Self.zoom(in: drawn, untilItReads: "100%") == "100%")
        drawn.show(Self.page(inView: false, log: log.log))
        #expect(await Self.zoom(in: drawn, untilItReads: "100%") == "100%")
        let own = log.sink.entries.filter { $0.category == ZoomableImageEvents.category }
        #expect(!own.map(\.message).contains("fitted reason=leftView"), "nothing to put back: it already fits")
    }

    /// The photo on a page `inView` or not, as its pager tells it, writing to `log`.
    private static func page(inView: Bool, log: Log) -> some View {
        ZoomableImage(photo)
            .frame(width: 300, height: 400)
            .environment(\.isPageInView, inView)
            .log(log)
    }

    /// How far the drawn picture is zoomed, as VoiceOver reads its value, "100%" fitting, once it reads `expected` or
    /// the drawings any change takes to show have passed: a change of its own state shows once the drawing after it
    /// settles, as on a screen's next update.
    private static func zoom(in drawn: DrawnAccessibility, untilItReads expected: String) async -> String? {
        func zoom() -> String? {
            drawn.applied.first { $0.adjustment != nil }.flatMap { AccessibilityWords($0).value }
        }
        for _ in 0..<20 where zoom() != expected {
            await Task.yield()
            drawn.redraw()
        }
        return zoom()
    }
}
