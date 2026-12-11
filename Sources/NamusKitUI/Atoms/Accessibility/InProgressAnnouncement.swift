import Accessibility
import SwiftUI

/// What VoiceOver hears when a control starts waiting on the app, such as a button whose action is saving: "In
/// progress", announced once as it starts, the same words the control gives as its value while it waits.
///
/// The one place the kit's controls announce that they started waiting, so each says it the same way.
enum InProgressAnnouncement {
    /// The words a waiting control gives VoiceOver as its value: "In progress".
    static var value: ViewAccessibility.Words {
        .kit(RingProgressLook.inProgress)
    }

    /// Announces "In progress" in `locale` through `announce`, which posts an accessibility announcement unless a
    /// test gives its own.
    static func announce(
        in locale: Locale,
        announce: (String) -> Void = { AccessibilityNotification.Announcement($0).post() }
    ) {
        var words = RingProgressLook.inProgress
        words.locale = locale
        announce(String(localized: words))
    }
}
