import SwiftUI

extension View {
    /// Presents `content` over the whole screen while `isPresented`, with the system's own transition, and runs
    /// `onDismiss` once it's gone, however it went: a full-screen cover on iOS; on macOS, which has none, a sheet the
    /// system sizes as a page, since a sheet otherwise takes its content's ideal size, and a photo that fills whatever
    /// room it's given has next to none.
    ///
    /// The one place the kit's views present something full screen, such as a gallery's photos to zoom into.
    package func presentsFullScreen<Content: View>(
        isPresented: Binding<Bool>,
        onDismiss: @escaping () -> Void,
        @ViewBuilder content: @escaping () -> Content
    ) -> some View {
        #if os(iOS)
        fullScreenCover(isPresented: isPresented, onDismiss: onDismiss, content: content)
        #else
        sheet(isPresented: isPresented, onDismiss: onDismiss) {
            content()
                .presentationSizing(.page)
        }
        #endif
    }

    /// Lays `content` over the whole screen while `isPresented`, on a clear background and with no transition of the
    /// system's own, so the content brings itself in, and runs `onDismiss` once it's gone, however it went: a
    /// full-screen cover on iOS; on macOS, which has none, a sheet the system sizes as a page; or, where the
    /// environment's ``OverScreenPlacement`` says so for a drawing off screen, in place over this view.
    ///
    /// The one place the kit's views lay something of their own over the screen, such as a held item's menu over the
    /// dimmed screen. Setting `isPresented` presents and takes it away at once, whatever transaction sets it.
    func presentsOverScreen<Content: View>(
        isPresented: Binding<Bool>,
        onDismiss: @escaping () -> Void,
        @ViewBuilder content: @escaping () -> Content
    ) -> some View {
        modifier(OverScreenPresentation(isPresented: isPresented, onDismiss: onDismiss, cover: content))
    }
}

/// Follows `isPresented` with a cover of its own, put up and taken down with the system's transition turned off, and
/// tells `isPresented` where the system took the cover away itself, as a Mac's sheet does for Escape; or lays it in
/// place, where the environment says so.
private struct OverScreenPresentation<Cover: View>: ViewModifier {
    let isPresented: Binding<Bool>
    let onDismiss: () -> Void
    let cover: () -> Cover

    @Environment(\.overScreenPlacement) private var placement
    /// Whether the cover is up.
    @State private var isCovering = false

    /// Whether the system's cover is up: while the cover is, where the system lays it. The system takes it down, as
    /// for Escape on a Mac's sheet, through this.
    private var isSystemCovering: Binding<Bool> {
        Binding {
            isCovering && placement == .system
        } set: { covering in
            isCovering = covering
        }
    }

    func body(content: Content) -> some View {
        content
            .onChange(of: isPresented.wrappedValue, initial: true) { _, presented in
                var transaction = Transaction()
                transaction.disablesAnimations = true
                withTransaction(transaction) {
                    isCovering = presented
                }
            }
            .onChange(of: isCovering) { _, covering in
                if !covering, isPresented.wrappedValue {
                    isPresented.wrappedValue = false
                }
                // In place, nothing of the system's takes the cover down: it has gone as it's taken down.
                if !covering, placement == .inPlace {
                    onDismiss()
                }
            }
            .overlay {
                if isCovering, placement == .inPlace {
                    cover()
                }
            }
            #if os(iOS)
            .fullScreenCover(isPresented: isSystemCovering, onDismiss: onDismiss) {
                cover()
                    .presentationBackground(.clear)
            }
            #else
            .sheet(isPresented: isSystemCovering, onDismiss: onDismiss) {
                cover()
                    .presentationSizing(.page)
            }
            #endif
    }
}

/// Where the kit lays what it puts over the screen with `presentsOverScreen(isPresented:onDismiss:content:)`: the
/// system's cover, or in place.
package enum OverScreenPlacement: Hashable, Sendable {
    /// The system's: a full-screen cover on iOS, a sheet on macOS.
    case system
    /// Over the view that puts it there, with no presentation of the system's: what a drawing off screen shows, such as
    /// a test's, where the system presents nothing and a presentation's views tell the view under them nothing.
    ///
    /// The cover takes that view's own frame as its screen: what it places, dims and keeps inside the screen, it keeps
    /// inside the view. So a drawing lays it in place on a view as large as the screen it stands for, not on a small
    /// item, where the cover would be squeezed into the item's frame.
    case inPlace
}

extension EnvironmentValues {
    /// Where the views below lay what they put over the screen: the system's cover, unless a drawing off screen lays it
    /// in place.
    @Entry package var overScreenPlacement = OverScreenPlacement.system
}
