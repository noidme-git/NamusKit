import Foundation

/// The kit's names for the actions several of its views offer: "Copy", "Delete" and "Dismiss". Each is declared here
/// once, so the views that share a word share its one comment to translators, and extracting the strings never merges
/// two comments into one or rewrites the catalogue's.
///
/// A view names its button, its menu item or its accessibility action with one of these, or with its own word where
/// no other view offers that action.
enum ActionWords {
    /// "Copy": the action that copies what a view shows, such as what a QR code holds, or a coupon code or an ID.
    static var copy: LocalizedStringResource {
        LocalizedStringResource(
            "Copy",
            bundle: #bundle,
            comment: """
                The name of an accessibility action on a QR code, offered by VoiceOver and Voice Control: it copies \
                what the code holds, such as a link, so it can be pasted instead of scanned. Also the name of the \
                button beside a coupon code or an ID that copies it.
                """
        )
    }

    /// "Delete": the action that deletes something people saved, such as a recent search or a saved address.
    static var delete: LocalizedStringResource {
        LocalizedStringResource(
            "Delete",
            bundle: #bundle,
            comment: """
                The name of the action that deletes a recent search from the list under a search field; and the menu \
                item and action on a saved address that removes it.
                """
        )
    }

    /// "Dismiss": the action that takes something away, such as a banner's close button or a toast.
    static var dismiss: LocalizedStringResource {
        LocalizedStringResource(
            "Dismiss",
            bundle: #bundle,
            comment: """
                Another name Voice Control answers to for the X button that closes a banner. Also the action that \
                takes a short note at the edge of the screen away, offered in place of swiping it.
                """
        )
    }
}
