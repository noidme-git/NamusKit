import SwiftUI

/// What VoiceOver hears when a control starts waiting on the app, such as a button whose action is saving: "In
/// progress", announced once as it starts, the same words the control gives as its value while it waits.
///
/// The one place the kit's controls announce that they started waiting, so each says it the same way, and the one
/// owner of the words: a progress ring that can't say how far its task has gone reads them too.
enum InProgressAnnouncement {
    /// The words a waiting control gives VoiceOver as its value: "In progress".
    static var value: ViewAccessibility.Words {
        .kit(words)
    }

    /// Announces "In progress" in `locale` through `announcer`: the environment's, which is the system's unless a
    /// test puts its own.
    @MainActor
    static func announce(in locale: Locale, through announcer: Announcer) {
        announcer.announce(words, in: locale)
    }

    /// "In progress": VoiceOver's value for a task that can't say how far it's gone, and what a control announces as
    /// it starts waiting on one.
    static var words: LocalizedStringResource {
        LocalizedStringResource(
            "In progress",
            bundle: #bundle,
            comment: """
                VoiceOver's value for a control waiting on the app, such as a button whose action is running, \
                announced once as the wait starts, and for a progress ring whose task can't say how far it has gone \
                yet.
                """
        )
    }
}
