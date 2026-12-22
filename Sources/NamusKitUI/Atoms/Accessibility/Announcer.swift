import Accessibility
import SwiftUI

/// Where the kit's views send what VoiceOver announces, such as a toast that appeared or a code that was copied: the
/// system's announcements, or a test's.
///
/// The one place the kit posts an announcement, so a test hears what a view announced without a screen reader, as it
/// reads what the view wrote to the log, and the one place the kit's own words for one are resolved, in the view's
/// locale. A view reads it from the environment where something happens, never in its `body`:
///
/// ```swift
/// @Environment(\.announcer) private var announcer
/// @Environment(\.locale) private var locale
///
/// .onChange(of: isCopied) { _, isCopied in
///     if isCopied { announcer.announce(CopyableTextLook.copiedWords, in: locale) }
/// }
/// ```
struct Announcer: Sendable {
    /// Announces words to VoiceOver, which speaks them and stays where it was.
    let announce: @MainActor @Sendable (String) -> Void

    /// Announces `words`, the kit's own, as they read in `locale`, the view's, rather than the device's language.
    @MainActor
    func announce(_ words: LocalizedStringResource, in locale: Locale) {
        announce(SpokenTitle.resource(words).resolved(in: locale))
    }

    /// The system's announcements, through `AccessibilityNotification.Announcement`.
    static let system = Announcer { words in
        AccessibilityNotification.Announcement(words).post()
    }
}

extension EnvironmentValues {
    /// Where the views below announce to VoiceOver: the system, unless a test puts its own.
    @Entry var announcer = Announcer.system
}
