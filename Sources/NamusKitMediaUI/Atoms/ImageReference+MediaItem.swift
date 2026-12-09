import NamusKitMedia
import NamusKitUI
import SwiftUI

extension ImageReference {
    /// An item's picture, for the app's image loader, which loads it by the item's identifier: a photo, or a video's
    /// poster frame.
    ///
    /// It's nil for a concealed item, so a view never asks the loader for what the person may not see, and for a kind
    /// without a picture, such as a voice note.
    ///
    /// ```swift
    /// if let picture = ImageReference(item) {
    ///     PhotoCell(picture)  // the app's own view, which loads the picture through its ImageLoader
    /// } else {
    ///     ImagePlaceholder(ImagePlaceholder.Reason(item, transferState: viewer.transferState(of: item.id)))
    /// }
    /// ```
    ///
    /// - Parameters:
    ///   - item: The item.
    ///   - accessibilityLabel: What VoiceOver reads for the picture; nil for the kit's own, such as "Photo, 3 June
    ///     2026".
    public init?(_ item: MediaItem, accessibilityLabel: Text? = nil) {
        guard !item.isConcealed, let ownLabel = Words.accessibilityLabel(for: item) else { return nil }
        self.init(id: item.id, accessibilityLabel: accessibilityLabel ?? ownLabel)
    }
}
