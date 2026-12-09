import Foundation
import NamusKitMedia
import SwiftUI

/// The kit's own words, from its String Catalog.
enum Words {
    // MARK: Gallery headings

    static var today: Text {
        Text("Today", bundle: #bundle, comment: "A media gallery's heading over the photos and videos from today.")
    }

    static var yesterday: Text {
        Text(
            "Yesterday",
            bundle: #bundle,
            comment: "A media gallery's heading over the photos and videos from yesterday."
        )
    }

    // MARK: Pictures

    /// What VoiceOver reads for an item's picture, such as "Photo, 3 June 2026"; nil for a kind without a picture.
    static func accessibilityLabel(for item: MediaItem) -> Text? {
        let date = Text(item.date, format: .dateTime.day().month(.wide).year())
        switch item.kind {
        case .photo:
            return Text(
                "Photo, \(date)",
                bundle: #bundle,
                comment: "What VoiceOver reads for a photo in a gallery or viewer. The argument is its date, as 3 June 2026."
            )
        case .video:
            return Text(
                "Video, \(date)",
                bundle: #bundle,
                comment: "What VoiceOver reads for a video in a gallery or viewer. The argument is its date, as 3 June 2026."
            )
        default:
            return nil
        }
    }
}
