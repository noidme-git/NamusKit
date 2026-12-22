import SwiftUI

extension View {
    /// Presents `content` over the whole screen while `isPresented`, with the system's own transition, and runs
    /// `onDismiss` once it's gone, however it went: a full-screen cover on iOS; on macOS, which has none, a sheet the
    /// system sizes as a page, since a sheet otherwise takes its content's ideal size, and a photo that fills whatever
    /// room it's given has next to none.
    ///
    /// The one place the kit's views present something full screen, such as a gallery's photos to zoom into.
    func presentsFullScreen<Content: View>(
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
    /// full-screen cover on iOS; on macOS, which has none, a sheet the system sizes as a page.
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
/// tells `isPresented` where the system took the cover away itself, as a Mac's sheet does for Escape.
private struct OverScreenPresentation<Cover: View>: ViewModifier {
    let isPresented: Binding<Bool>
    let onDismiss: () -> Void
    let cover: () -> Cover

    /// Whether the cover is up.
    @State private var isCovering = false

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
            }
            #if os(iOS)
            .fullScreenCover(isPresented: $isCovering, onDismiss: onDismiss) {
                cover()
                    .presentationBackground(.clear)
            }
            #else
            .sheet(isPresented: $isCovering, onDismiss: onDismiss) {
                cover()
                    .presentationSizing(.page)
            }
            #endif
    }
}
