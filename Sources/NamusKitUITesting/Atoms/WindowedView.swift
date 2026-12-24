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

    /// Puts `view`, in the solid theme, in a window `size` points large, and lets it settle.
    package convenience init(_ view: some View, size: CGSize = CGSize(width: 400, height: 120)) {
        let framed = view.frame(width: size.width, height: size.height).theme(.solid)
        self.init(host: NSHostingView(rootView: framed), size: size)
    }

    /// Puts `host`, a view the caller has made, such as to draw it once it has settled, in a window `size` points
    /// large, and lets it settle.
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

    /// Turns the main run loop, a millisecond at a time, until `isDone` or `turns` have passed, ``turns`` by default,
    /// laying the view out between: it appears, runs what it queued and takes the focus it's given.
    package func settle(turns: Int = WindowedView.turns, until isDone: () -> Bool = { false }) {
        for _ in 0..<turns where !isDone() {
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.001))
            host.layoutSubtreeIfNeeded()
        }
    }

    /// Whether a text field in the window has the keyboard: the window's first responder is the field's editor.
    package var isEditingText: Bool {
        window.firstResponder is NSText
    }

    /// Takes the view out of its window, so it goes as a screen's view does.
    package func close() {
        window.contentView = nil
    }
}
#endif
