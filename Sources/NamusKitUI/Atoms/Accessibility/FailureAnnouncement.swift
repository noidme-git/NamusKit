import SwiftUI

/// What VoiceOver hears when the app couldn't do what a person chose, such as accepting a request or saving their
/// preferences: "Couldn't do that. Try again.", announced once, the same words the view shows where it failed; when
/// what a view shows couldn't load, such as a screen's next rows: "Couldn't load"; and when a person's own Try Again
/// fails, as on an empty state or a shelf of cards: "Still couldn't load".
///
/// The one place the kit's views announce such a failure, so each says it the same way.
enum FailureAnnouncement {
    /// Announces "Couldn't do that. Try again." in `locale` through `announcer`: the environment's, which is the
    /// system's unless a test puts its own.
    @MainActor
    static func announce(in locale: Locale, through announcer: Announcer) {
        announcer.announce(KitWords.couldNotDoThat, in: locale)
    }

    /// Announces "Couldn't load" in `locale` through `announcer`, the environment's: once, as what a view shows fails
    /// to load while people are on the screen, where the view shows the app's line or Try Again rather than the words.
    @MainActor
    static func announceLoadFailed(in locale: Locale, through announcer: Announcer) {
        announcer.announce(KitWords.couldNotLoad, in: locale)
    }

    /// Announces "Still couldn't load" in `locale` through `announcer`, the environment's: once, as loading again
    /// fails after a person chose Try Again, so they hear how what they asked for went.
    @MainActor
    static func announceRetryFailed(in locale: Locale, through announcer: Announcer) {
        announcer.announce(stillFailedWords, in: locale)
    }

    /// "Still couldn't load": what VoiceOver announces when trying again fails.
    static var stillFailedWords: LocalizedStringResource {
        LocalizedStringResource(
            "Still couldn't load",
            bundle: #bundle,
            comment: "Announced by VoiceOver when trying again to load something fails again."
        )
    }
}
