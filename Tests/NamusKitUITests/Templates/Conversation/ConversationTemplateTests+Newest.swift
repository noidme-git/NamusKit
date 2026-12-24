#if os(macOS)
import AppKit
import NamusKitCore
import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI

/// The conversation in a window, where its timeline scrolls under the composer: whether people are at the newest is
/// read from where the timeline's foot sits above the composer, so the composer's room never counts as the tolerance.
extension ConversationTemplateTests {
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

    /// Scrolls `scrollView` so its content's top `offset` points is above the top of what shows, as a person does.
    private static func scroll(_ scrollView: NSScrollView, to offset: CGFloat) {
        scrollView.contentView.scroll(to: NSPoint(x: 0, y: offset))
        scrollView.reflectScrolledClipView(scrollView.contentView)
    }
}
#endif
