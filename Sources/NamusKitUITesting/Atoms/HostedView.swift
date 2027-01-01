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
///
/// It's laid out as the Mac lays a view out, whatever device the tests run on: with no safe area, which on a phone
/// takes in the status bar and the home indicator; in the regular size classes, where a phone's are compact whatever
/// the width, so the width a view is given chooses its layout; and on the pixels it's drawn in, so its edges fall on
/// them. No time passes in a test, and a window draws an animation where it stands: what a view plays as it appears
/// is drawn where it starts, as a screen shows it the moment it appears, and as the Mac draws a view before it
/// appears; a change after that, such as new content shown or a clock moved on, is drawn where it ends, as the Mac
/// draws a view's new state.
///
/// What it hosts goes when it does, even while UIKit still holds the hosting view: with its layout feedback loop
/// debugging on, which a simulator's settings can turn on for a test process, UIKit holds every view it has laid out
/// until the run loop turns, and a loop of drawings never turns it.
@MainActor
package final class HostedView<Content: View> {
    private let controller: UIHostingController<TopLeading>
    private let window = UIWindow(frame: .zero)
    private let scale: Int?

    /// Hosts `content`, laid out at its ideal size, on the pixels of a drawing at `scale` pixels to the point, or of
    /// the display where `scale` is nil.
    package init(_ content: Content, scale: Int? = nil) {
        self.scale = scale
        controller = UIHostingController(rootView: TopLeading(content: AnyView(content), animates: true))
        controller.sizingOptions = .intrinsicContentSize
        controller.safeAreaRegions = []
        controller.traitOverrides.horizontalSizeClass = .regular
        controller.traitOverrides.verticalSizeClass = .regular
        if let scale {
            controller.traitOverrides.displayScale = CGFloat(scale)
        }
        controller.view.backgroundColor = .clear
        window.rootViewController = controller
        window.isHidden = false
        // It appears with its animations, and lays out again for what it changes as it appears: what it plays then
        // starts, and stays where it starts. Every change after is drawn where it ends.
        layOut()
        layOut()
        controller.rootView = TopLeading(content: AnyView(content), animates: false)
    }

    /// Empties the hosting view while it's still in its window, and lays that out, which is when SwiftUI lets go of the
    /// view it held: a new root view alone isn't taken up, nor is one laid out once the window is gone.
    isolated deinit {
        controller.rootView = TopLeading(content: AnyView(EmptyView()), animates: false)
        layOut()
        window.isHidden = true
        window.rootViewController = nil
    }

    /// Hosts `content` in place of what was hosted, as one view whose state carries over, and lays it out.
    package func show(_ content: Content) {
        controller.rootView = TopLeading(content: AnyView(content), animates: false)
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
    /// and bottom ones within half a pixel of them. It's drawn at the scale it's laid out for, in sRGB with eight bits
    /// a channel.
    package func image() -> CGImage? {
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

/// `content` at the top-leading corner of the room it's given, where a drawing's edges are read, with its animations,
/// where it `animates`, or with them turned off.
///
/// The content's type is erased so a hosting view can be emptied. An optional or an `if` would empty it too, but a view
/// inside one appears in another order: its parts' `onAppear` ran before its own first `onChange`.
private struct TopLeading: View {
    let content: AnyView
    let animates: Bool

    var body: some View {
        content
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .transaction { transaction in
                guard !animates else { return }
                transaction.disablesAnimations = true
                transaction.animation = nil
            }
    }
}
#endif
