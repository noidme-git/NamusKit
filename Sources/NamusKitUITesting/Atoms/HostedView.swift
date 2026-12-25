#if os(iOS)
import SwiftUI
import UIKit

/// A view hosted off screen as a screen hosts it: in a hosting controller in a window, laid out at its ideal size from
/// the top-leading corner, updated as a screen updates it, and drawn as the window draws it.
///
/// The tests hold views this way on iOS, not through SwiftUI's `ImageRenderer`. That drops what sits under
/// `glassEffect(_:in:)`, which every surface applies, and stops the test process as it lets go of a part the system
/// draws for SwiftUI, such as a navigation stack or a switch ("no current update to enqueue action to"). A hosting
/// controller with no window draws only its background, and its views never appear; in a window its layer draws what
/// glass holds and the system's parts with what they hold, and each layout runs the view's `onAppear`, `onChange` and
/// `onDisappear`, as a screen's updates do. A test process has no app, so no scene: the window is made without one,
/// which iOS 26 deprecates.
@MainActor
package final class HostedView<Content: View> {
    private let controller: UIHostingController<TopLeading<Content>>
    private let window = UIWindow(frame: .zero)

    /// Hosts `content`, laid out at its ideal size.
    package init(_ content: Content) {
        controller = UIHostingController(rootView: TopLeading(content: content))
        controller.sizingOptions = .intrinsicContentSize
        // Laid out with no safe area, as on the Mac: a window's takes in the phone's status bar and home indicator.
        controller.safeAreaRegions = []
        controller.view.backgroundColor = .clear
        window.rootViewController = controller
        window.isHidden = false
        layOut()
    }

    isolated deinit {
        window.isHidden = true
        window.rootViewController = nil
    }

    /// Hosts `content` in place of what was hosted, as one view whose state carries over, and lays it out.
    package func show(_ content: Content) {
        controller.rootView = TopLeading(content: content)
        layOut()
    }

    /// Lays the view out as its state now stands, in its ideal size rounded up to whole points, so it never has less
    /// room than it asks for, and gives back that ideal size.
    @discardableResult
    package func layOut() -> CGSize {
        IdealLayout.laidOut(rounded: true) {
            controller.view.intrinsicContentSize
        } layOut: { room in
            window.frame = CGRect(origin: .zero, size: room)
            controller.view.frame = window.bounds
            controller.view.setNeedsLayout()
            controller.view.layoutIfNeeded()
        }
    }

    /// The view as it draws once laid out as its state now stands, or nil when it has no size: from its top-leading
    /// corner, its ideal size to the nearest pixel, so its top and leading edges fall on the drawing's and its trailing
    /// and bottom ones within half a pixel of them. It's drawn at `scale` pixels to the point, or at the display's own
    /// scale where `scale` is nil, in sRGB with eight bits a channel.
    package func image(scale: Int? = nil) -> CGImage? {
        let size = layOut()
        guard !controller.view.bounds.isEmpty else { return nil }
        let format = UIGraphicsImageRendererFormat.preferred()
        format.preferredRange = .standard
        format.opaque = false
        if let scale {
            format.scale = CGFloat(scale)
        }
        func pixels(_ length: CGFloat) -> CGFloat {
            max((length * format.scale).rounded(), 1) / format.scale
        }
        let drawn = CGRect(x: 0, y: 0, width: pixels(size.width), height: pixels(size.height))
        return UIGraphicsImageRenderer(bounds: drawn, format: format).image { context in
            controller.view.layer.render(in: context.cgContext)
        }.cgImage
    }
}

/// `content` at the top-leading corner of the room it's given: where a drawing's edges are read.
private struct TopLeading<Content: View>: View {
    let content: Content

    var body: some View {
        content.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}
#endif
