import SwiftUI

/// The kit's own words, from its String Catalog.
enum Words {
    /// The first-strong isolate that opens a name inside a sentence.
    static let isolateStart: Character = "\u{2068}"
    /// The pop directional isolate that closes it.
    static let isolateEnd: Character = "\u{2069}"

    /// `name` between Unicode isolates, so its letters, in whatever script, can't reorder the words around it.
    static func isolated(_ name: String) -> String {
        String(isolateStart) + name + String(isolateEnd)
    }

    /// The caption of a verified contact's badge.
    static var safetyNumberVerified: Text {
        Text(
            "Safety number verified",
            bundle: #bundle,
            comment: "Badge on a contact whose keys the person checked, by comparing safety numbers or in person."
        )
    }

    /// The warning on someone new whose name is like a contact's: "Not the Ada in your contacts".
    static func looksLikeContactTitle(_ name: String) -> Text {
        Text(
            "Not the \(name) in your contacts",
            bundle: #bundle,
            comment: "Warning on someone new with a name like a contact's. The parameter is the contact's name."
        )
    }

    /// Under that warning: what it may mean, and what to do.
    static func looksLikeContactMessage(_ name: String) -> Text {
        Text(
            "It has the name of your contact \(name) but not their keys. Check with them another way first.",
            bundle: #bundle,
            comment: "Under the warning on someone new with a contact's name. The parameter is the contact's name."
        )
    }

    /// The warning on a contact whose keys changed: "Ada's keys changed".
    static func keysChangedTitle(_ name: String) -> Text {
        Text(
            "\(name)'s keys changed",
            bundle: #bundle,
            comment: "Warning on a contact whose keys replaced the ones known. The parameter is the contact's name."
        )
    }

    /// Under that warning: what to do.
    static var keysChangedMessage: Text {
        Text(
            "Compare safety numbers again to check it's still them.",
            bundle: #bundle,
            comment: "Under the warning that a contact's keys changed."
        )
    }
}
