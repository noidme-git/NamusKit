import SwiftUI

/// An image for the app's ``ImageLoader`` to load, and what VoiceOver says about it.
///
/// The kit never fetches or caches images itself: its views hand the reference to the loader the app put in the
/// environment with `imageLoader(_:)`, and show a placeholder until the image arrives. The identifier means whatever
/// the app's loader makes of it: a URL, an asset name, a file name, a database key.
///
/// ```swift
/// ImageReference(id: product.photoURL.absoluteString, accessibilityLabel: Text("Blue cotton shirt, front"))
/// ```
///
/// Two references are equal when both their identifiers and their labels are. A reference hashes by its identifier
/// alone, since `Text` can't be hashed; views that load an image key the load by ``id``, so a new label never loads
/// it again.
public struct ImageReference: Sendable, Hashable, Identifiable {
    /// What the app's loader loads the image by. The kit's logs never write it, not even redacted, since it can name a
    /// person.
    public var id: String
    /// What VoiceOver reads for the image; nil for a decorative one, which VoiceOver skips.
    public var accessibilityLabel: Text?

    /// Creates a reference to an image.
    ///
    /// - Parameters:
    ///   - id: What the app's loader loads the image by.
    ///   - accessibilityLabel: What VoiceOver reads for it; nil for a decorative image.
    public init(id: String, accessibilityLabel: Text? = nil) {
        self.id = id
        self.accessibilityLabel = accessibilityLabel
    }

    /// Whether two references name the same image with the same label.
    public static func == (lhs: ImageReference, rhs: ImageReference) -> Bool {
        lhs.id == rhs.id && lhs.accessibilityLabel == rhs.accessibilityLabel
    }

    /// Hashes the identifier: equal references have equal identifiers, so they hash alike.
    public func hash(into hasher: inout Hasher) {
        hasher.combine(id)
    }
}
