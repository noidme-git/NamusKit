import SwiftUI

/// Draws a view off screen, then draws it again each time its content changes, as one view: each drawing runs the
/// view's `onAppear`, `onChange` and `onDisappear`, as a screen's updates would.
///
/// On iOS the view is hosted in a window off screen (``HostedView``): SwiftUI's `ImageRenderer` stops the test process
/// there as it lets go of a part the system draws for SwiftUI, such as a navigation stack. The Mac draws it through
/// `ImageRenderer`.
@MainActor
package final class Stage<Content: View>: Redrawable {
    #if os(iOS)
    private let host: HostedView<Content>
    #else
    private let renderer: ImageRenderer<Content>
    #endif

    /// Draws `content`.
    package init(_ content: Content) {
        #if os(iOS)
        host = HostedView(content, scale: 1)
        #else
        renderer = ImageRenderer(content: content)
        update()
        #endif
    }

    /// Draws `content` in place of what was drawn.
    package func show(_ content: Content) {
        #if os(iOS)
        host.show(content)
        #else
        renderer.content = content
        update()
        #endif
    }

    /// Draws the content again, as its state now stands: after its tasks have changed it, such as an image's load
    /// that finished.
    package func redraw() {
        update()
    }

    /// Draws the view again as its state now stands, as a screen's next update does.
    package func update() {
        #if os(iOS)
        host.layOut()
        #else
        _ = renderer.cgImage
        #endif
    }

    /// Draws the view again as its state now stands, and gives back what it drew, at a pixel to the point.
    @discardableResult
    package func draw() -> CGImage? {
        #if os(iOS)
        host.image()
        #else
        renderer.cgImage
        #endif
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
