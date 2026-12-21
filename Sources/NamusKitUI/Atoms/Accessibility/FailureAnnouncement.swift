import SwiftUI

/// What VoiceOver hears when the app couldn't do what a person chose, such as accepting a request or saving their
/// preferences: "Couldn't do that. Try again.", announced once, the same words the view shows where it failed.
///
/// The one place the kit's views announce such a failure, so each says it the same way.
enum FailureAnnouncement {
    /// Announces "Couldn't do that. Try again." in `locale` through `announcer`: the environment's, which is the
    /// system's unless a test puts its own.
    @MainActor
    static func announce(in locale: Locale, through announcer: Announcer) {
        var words = KitWords.couldNotDoThat
        words.locale = locale
        announcer.announce(String(localized: words))
    }
}
