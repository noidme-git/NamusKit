#if os(macOS)
import AppKit
#endif
import NamusKitCore
import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI

/// When people count as at the newest, where the timeline scrolls under its bars: read from where the timeline's foot
/// sits above the bars at the bottom, such as the composer, so their room never counts as the tolerance, and from
/// where what shows starts under the bars at the top, such as a banner or the navigation bar, so a timeline at its foot
/// under them is at the newest. Read from geometries as iOS and the Mac give them, drawn on iOS and in a window on the
/// Mac.
extension ConversationTemplateTests {
    /// The composer's inset came in as a two-item timeline settled at its foot, and in the layout on the way the
    /// timeline's foot sat past what showed: the template wrote that people had left the newest, which they never had.
    /// And under a bar at the top, the scroll view's bounds end the bar's height above the foot of what shows: at its
    /// foot, a timeline that didn't fit the room over the composer alone read as away from the newest.
    @Test(
        "People are at the newest while the timeline's foot shows above the composer, near enough, or it all fits",
        arguments: NewestReading.readings
    )
    func atNewest(reading: NewestReading) {
        #expect(ConversationTemplateLook.isAtNewest(in: reading.geometry, tolerance: 16) == reading.isAtNewest)
    }

    /// The banner's height, in points: taller than the composer by more than the tolerance.
    private static let bannerHeight: CGFloat = 60
    /// The composer's height, in points.
    private static let composerHeight: CGFloat = 20
    /// The items' height, in points: 15 of them fit the room between the banner and the composer, though not the room
    /// over the composer alone, and 16 are taller than that room by less than the banner.
    private static let itemHeight: CGFloat = 50

    /// A conversation of `items` items under a banner, over a composer, writing to `log`, in a screen 390 by 844.
    private static func underABanner(items: Int, log: ComponentLog) -> some View {
        ConversationTemplate(items: Array(0..<items)) { item, _ in
            Text(verbatim: "Message \(item)")
                .frame(maxWidth: .infinity, minHeight: itemHeight, maxHeight: itemHeight)
        } banners: {
            Color(ComponentDirection.blue)
                .frame(height: bannerHeight)
        } composer: {
            Color(ComponentDirection.red)
                .frame(height: composerHeight)
        }
        .frame(width: 390, height: 844)
        .theme(.solid)
        .log(log.log)
    }

    /// Whether `log` holds an entry of people leaving the newest or coming back to it.
    private static func wroteKeptToNewest(_ log: ComponentLog) -> Bool {
        log.written.contains { $0.message.hasPrefix("keptToNewest") }
    }

    #if os(iOS)
    @Test("Drawn at its foot under a banner, a timeline that fits the room between the bars is at the newest")
    func drawnAtTheNewestUnderABanner() async {
        let log = ComponentLog()
        let stage = Stage(Self.underABanner(items: 15, log: log))
        await settle()
        stage.update()
        #expect(Self.wroteKeptToNewest(log) == false, "it opened at its foot, and people never left the newest")
    }
    #endif

    #if os(macOS)
    /// The composer's height, in points: a tall one, as with a reply quoted over the field and a line of tools.
    private static let tallComposer: CGFloat = 200

    @Test("Scrolled back from the newest by more than the tolerance, people have left it, however tall the composer")
    func leavesTheNewestAboveTheComposer() throws {
        let log = ComponentLog()
        let conversation = ConversationTemplate(items: Array(0..<60)) { item, _ in
            Text(verbatim: "Message \(item)")
                .frame(maxWidth: .infinity, minHeight: 60)
        } composer: {
            Color(ComponentDirection.red)
                .frame(height: Self.tallComposer)
        }
        .frame(width: 390, height: 844)
        .theme(.solid)
        .log(log.log)
        let host = NSHostingView(rootView: conversation)
        let window = WindowedView(host: host, size: CGSize(width: 390, height: 844))
        defer { window.close() }
        let scrollView = try #require(host.firstScrollView)
        let newest = scrollView.contentView.bounds.origin.y
        let left = Written(.debug, "keptToNewest isOn=false")
        let tolerance = ResolvedTheme(theme: Theme.Family.solid.theme, settings: .standard).spacing.large
        // Within the tolerance: still at the newest.
        Self.scroll(scrollView, to: newest - tolerance / 2)
        window.settle { log.written.contains(left) }
        #expect(!log.written.contains(left), "a little way back is still at the newest")
        // Past the tolerance, though not past the composer's height: the newest has gone under the composer.
        Self.scroll(scrollView, to: newest - Self.tallComposer / 2)
        window.settle { log.written.contains(left) }
        #expect(log.written.contains(left), "the newest is under the composer")
    }

    /// At its foot under a banner, in a window: a timeline that fits the room between the banner and the composer,
    /// though not the room over the composer alone, and one taller than that room by less than the banner. Read from
    /// the scroll view's bounds, which end the banner's height above the composer, it was away from the newest, and
    /// the scroll to its foot and the window holding it to its end took turns, each writing the other's way, for as
    /// long as the window ran.
    @Test(
        "In a window, at its foot under a banner, the timeline is at the newest, however it meets the room",
        arguments: [15, 16]
    )
    func atTheNewestUnderABanner(items: Int) {
        let log = ComponentLog()
        let host = NSHostingView(rootView: Self.underABanner(items: items, log: log))
        let window = WindowedView(host: host, size: CGSize(width: 390, height: 844))
        defer { window.close() }
        window.settle { Self.wroteKeptToNewest(log) }
        #expect(Self.wroteKeptToNewest(log) == false, "it opened at its foot, and people never left the newest")
    }

    /// 16 items scroll 36 points: scrolled back 30 from their foot, past the tolerance though less than the banner,
    /// the newest has gone under the composer.
    @Test("In a window, under a banner, scrolled back from the newest by more than the tolerance, people have left it")
    func leavesTheNewestUnderABanner() throws {
        let log = ComponentLog()
        let host = NSHostingView(rootView: Self.underABanner(items: 16, log: log))
        let window = WindowedView(host: host, size: CGSize(width: 390, height: 844))
        defer { window.close() }
        let scrollView = try #require(host.firstScrollView)
        let content = try #require(scrollView.documentView).frame.height
        // The furthest the window scrolls: the content's foot at the composer's top.
        let foot = content + scrollView.contentInsets.bottom - scrollView.contentView.bounds.height
        let left = Written(.debug, "keptToNewest isOn=false")
        Self.scroll(scrollView, to: foot - 30)
        window.settle { log.written.contains(left) }
        #expect(log.written.contains(left), "the newest is under the composer")
    }

    /// Scrolls `scrollView` so its content's top `offset` points is above the top of what shows, as a person does.
    private static func scroll(_ scrollView: NSScrollView, to offset: CGFloat) {
        scrollView.contentView.scroll(to: NSPoint(x: 0, y: offset))
        scrollView.reflectScrolledClipView(scrollView.contentView)
    }
    #endif
}

/// A timeline's scroll geometry as iOS or the Mac gives it, and whether people are at the newest there with a tolerance
/// of 16 points: the content `content` points tall, standing at `offset` at the scroll view's top, under bars `top` and
/// `bottom` points tall around a container of the room between them, `container` points tall. The top inset also holds
/// the room that lines a timeline shorter than the container up at its foot.
struct NewestReading: Sendable, CustomTestStringConvertible {
    let name: String
    let offset: CGFloat
    let content: CGFloat
    let top: CGFloat
    let bottom: CGFloat
    let container: CGFloat
    let isAtNewest: Bool

    var testDescription: String { name }

    /// The geometry as the scroll view gives it.
    var geometry: ScrollGeometry {
        ScrollGeometry(
            contentOffset: CGPoint(x: 0, y: offset),
            contentSize: CGSize(width: 390, height: content),
            contentInsets: EdgeInsets(top: top, leading: 0, bottom: bottom, trailing: 0),
            containerSize: CGSize(width: 390, height: container)
        )
    }

    /// Readings in a screen 844 points tall: over a tall composer, under a banner as the Mac reads it, under the
    /// status and navigation bars as iOS reads it, and a short timeline lined up at its foot, the composer's inset
    /// coming in.
    static let readings: [NewestReading] = [
        NewestReading(
            name: "a tall timeline at its foot, over a tall composer",
            offset: 2_956, content: 3_600, top: 0, bottom: 200, container: 644, isAtNewest: true
        ),
        NewestReading(
            name: "the same, back from its foot within the tolerance",
            offset: 2_948, content: 3_600, top: 0, bottom: 200, container: 644, isAtNewest: true
        ),
        NewestReading(
            name: "the same, back from its foot past the tolerance: the newest under the composer",
            offset: 2_856, content: 3_600, top: 0, bottom: 200, container: 644, isAtNewest: false
        ),
        NewestReading(
            name: "taller than the room by less than a banner, at its foot",
            offset: -14, content: 780, top: 60, bottom: 50, container: 734, isAtNewest: true
        ),
        NewestReading(
            name: "the same, held the composer's height past its foot, as a scroll to the foot holds it",
            offset: 36, content: 780, top: 60, bottom: 50, container: 734, isAtNewest: true
        ),
        NewestReading(
            name: "the same, back from its foot past the tolerance",
            offset: -114, content: 780, top: 60, bottom: 50, container: 734, isAtNewest: false
        ),
        NewestReading(
            name: "taller than the room by less than the bars at the top, at its foot",
            offset: -14, content: 780, top: 122, bottom: 50, container: 672, isAtNewest: true
        ),
        NewestReading(
            name: "the same, back from its foot past the tolerance, though less than the bars at the top",
            offset: -44, content: 780, top: 122, bottom: 50, container: 672, isAtNewest: false
        ),
        NewestReading(
            name: "fitting the room between the bars, though not the room over the composer alone",
            offset: -144, content: 650, top: 144, bottom: 50, container: 672, isAtNewest: true
        ),
        NewestReading(
            name: "a short timeline, lined up at its foot",
            offset: -523, content: 300, top: 523, bottom: 21, container: 802, isAtNewest: true
        ),
        NewestReading(
            name: "the same, pulled down past its top",
            offset: -700, content: 300, top: 523, bottom: 21, container: 802, isAtNewest: true
        ),
        NewestReading(
            name: "two items, before any inset comes in",
            offset: 0, content: 42, top: 0, bottom: 0, container: 802, isAtNewest: true
        ),
        NewestReading(
            name: "two items, lined up at the foot before the composer's inset comes in",
            offset: -760, content: 42, top: 760, bottom: 0, container: 802, isAtNewest: true
        ),
        NewestReading(
            name: "two items, settled at the foot",
            offset: -781, content: 42, top: 781, bottom: 21, container: 802, isAtNewest: true
        )
    ]
}
