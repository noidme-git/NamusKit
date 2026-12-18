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
}
