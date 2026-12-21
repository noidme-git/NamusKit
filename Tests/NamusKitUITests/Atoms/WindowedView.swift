#if os(macOS)
import AppKit
import SwiftUI
@testable import NamusKitUI

/// A view in a window off screen, never shown or made key, where the system's focus works as it does on screen: a
/// field given focus through a `FocusState` becomes the window's first responder. What a test of focus draws in, since
/// a view drawn with no window has nothing to focus.
@MainActor
final class WindowedView {
    private let window: NSWindow
    private let host: NSView

    /// Puts `view`, in the solid theme, in a window `size` points large, and lets it settle.
    init(_ view: some View, size: CGSize = CGSize(width: 400, height: 120)) {
        host = NSHostingView(rootView: view.frame(width: size.width, height: size.height).theme(.solid))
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

    /// The most turns of the main run loop ``settle()`` takes: enough for a view to appear and a field to take the
    /// focus it's given, which takes a few.
    static let turns = 50

    /// Turns the main run loop, a millisecond at a time, until `isDone` or ``turns`` have passed, laying the view out
    /// between: it appears, runs what it queued and takes the focus it's given.
    func settle(until isDone: () -> Bool = { false }) {
        for _ in 0..<Self.turns where !isDone() {
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.001))
            host.layoutSubtreeIfNeeded()
        }
    }

    /// Whether a text field in the window has the keyboard: the window's first responder is the field's editor.
    var isEditingText: Bool {
        window.firstResponder is NSText
    }

    /// Takes the view out of its window, so it goes as a screen's view does.
    func close() {
        window.contentView = nil
    }
}
#endif
