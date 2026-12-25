import SwiftUI

/// Draws a view off screen, then draws it again each time its content changes, as one view: each drawing runs the
/// view's `onAppear`, `onChange` and `onDisappear`, as a screen's updates would.
@MainActor
package final class Stage<Content: View>: Redrawable {
    private let renderer: ImageRenderer<Content>

    /// Draws `content`.
    package init(_ content: Content) {
        renderer = ImageRenderer(content: content)
        draw()
    }

    /// Draws `content` in place of what was drawn.
    package func show(_ content: Content) {
        renderer.content = content
        draw()
    }

    /// Draws the content again, as its state now stands: after its tasks have changed it, such as an image's load
    /// that finished.
    package func redraw() {
        draw()
    }

    private func draw() {
        _ = renderer.cgImage
    }
}

/// `content` while `isShown`, else nothing: what an app does to hide a view.
package struct Shown<Content: View>: View {
    let isShown: Bool
    @ViewBuilder let content: Content

    /// `content`, drawn while `isShown`.
    package init(isShown: Bool, @ViewBuilder content: () -> Content) {
        self.isShown = isShown
        self.content = content()
    }

    package var body: some View {
        if isShown {
            content
        }
    }
}
