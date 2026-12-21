import SwiftUI

extension View {
    /// Asks "Decline this request?" while `isPresented` is true, with Decline, which runs `confirm`, and Cancel, which
    /// runs `cancel`: the one question a request's bar and its row ask before declining, in the same words.
    func confirmsDecline(
        isPresented: Binding<Bool>,
        confirm: @escaping () -> Void,
        cancel: @escaping () -> Void
    ) -> some View {
        confirmationDialog(Text(RequestAction.declineQuestion), isPresented: isPresented, titleVisibility: .visible) {
            Button(role: .destructive, action: confirm) {
                Text(RequestAction.decline.title)
            }
            Button(role: .cancel, action: cancel) {
                Text(KitWords.cancel)
            }
        }
    }
}
