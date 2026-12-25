#if os(macOS)
import AppKit
import NamusKitUI
import SwiftUI

/// A view in a window off screen, never shown or made key, where the system's focus works as it does on screen: a
/// field given focus through a `FocusState` becomes the window's first responder. What a test of focus draws in, since
/// a view drawn with no window has nothing to focus.
@MainActor
package final class WindowedView {
    private let window: NSWindow
    private let host: NSView

    /// Puts `view`, in the solid theme and allowing motion (`allowingMotion()`), in a window `size` points large, and
    /// lets it settle.
    package convenience init(_ view: some View, size: CGSize = CGSize(width: 400, height: 120)) {
        let framed = view.frame(width: size.width, height: size.height).theme(.solid).allowingMotion()
        self.init(host: NSHostingView(rootView: framed), size: size)
    }

    /// Puts `host`, a view the caller has made, such as to draw it once it has settled, in a window `size` points
    /// large, and lets it settle. The caller's root view states the settings it assumes, as `allowingMotion()` does.
    package init(host: NSView, size: CGSize) {
        self.host = host
        window = NSWindow(
            contentRect: CGRect(origin: CGPoint(x: -20_000, y: -20_000), size: size),
            styleMask: [.titled],
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        window.contentView = host
        settle()
    }

    /// The most turns of the main run loop ``settle()`` takes: enough for a view to appear, a field to take the focus
    /// it's given and a scroll view to scroll where it's asked, which take a few. A wait that something doesn't happen
    /// takes them all, so it's the settle window.
    package static let turns = 50

    /// The most turns a wait for something that must happen takes: far more than it needs, as the wait ends once it
    /// holds, so a loaded machine, such as a busy build queue or a hosted runner, takes longer without failing it.
    package static let turnsUntilDone = 1_000

    /// The steps ``slideScroll(by:)`` takes each way, as the frames of a short scroll do.
    private static let slideSteps = 10

    /// Turns the main run loop, a millisecond at a time, until `isDone` or `turns` have passed, ``turns`` by default,
    /// laying the view out between: it appears, runs what it queued and takes the focus it's given.
    package func settle(turns: Int = WindowedView.turns, until isDone: () -> Bool = { false }) {
        for _ in 0..<turns {
            guard !isDone() else { return }
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.001))
            host.layoutSubtreeIfNeeded()
        }
    }

    /// Slides what the window's largest scroll view shows by `distance`, then back to where it began, ten steps each
    /// way, laying the view out after each, as the frames of a scroll there and back draw it: a view that measures
    /// itself as it goes hears every step, and one the slide takes wholly out of view hears that while it's still laid
    /// out. Returns false when the window has no scroll view.
    ///
    /// The window lays each step out itself, with no frames from the display and no turn of the run loop, so a slide
    /// is the same with the display asleep, when the system skips a scroll's animation and jumps to its end, and a
    /// page a lazy stack lets go in that one drawing never sees itself leave. A scroll view that keeps its own
    /// position, such as one paging, may put itself back before the slide back does.
    package func slideScroll(by distance: CGVector) -> Bool {
        guard let scroll = Self.largestScrollView(in: host) else { return false }
        let clip = scroll.contentView
        let start = clip.bounds.origin
        func slide(to end: CGPoint) {
            let from = clip.bounds.origin
            for step in 1...Self.slideSteps {
                let share = CGFloat(step) / CGFloat(Self.slideSteps)
                clip.scroll(to: CGPoint(x: from.x + (end.x - from.x) * share, y: from.y + (end.y - from.y) * share))
                scroll.reflectScrolledClipView(clip)
                host.layoutSubtreeIfNeeded()
            }
        }
        slide(to: CGPoint(x: start.x + distance.dx, y: start.y + distance.dy))
        slide(to: start)
        return true
    }

    /// Whether a text field in the window has the keyboard: the window's first responder is the field's editor.
    package var isEditingText: Bool {
        window.firstResponder is NSText
    }

    /// Takes the view out of its window, so it goes as a screen's view does.
    package func close() {
        window.contentView = nil
    }

    /// The scroll view in `view`, or under it, with the most area: a screen's main content, such as pages, rather than
    /// a strip of small pictures beside them.
    private static func largestScrollView(in view: NSView) -> NSScrollView? {
        let found = ([view as? NSScrollView] + view.subviews.map { largestScrollView(in: $0) }).compactMap { $0 }
        return found.max { $0.bounds.width * $0.bounds.height < $1.bounds.width * $1.bounds.height }
    }
}
#endif
