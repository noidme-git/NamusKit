import Accessibility
import SwiftUI

/// Where the kit's views send what VoiceOver announces, such as a toast that appeared or a code that was copied: the
/// system's announcements, or a test's.
///
/// The one place the kit posts an announcement, so a test hears what a view announced without a screen reader, as it
/// reads what the view wrote to the log. A view reads it from the environment where something happens, never in its
/// `body`:
///
/// ```swift
/// @Environment(\.announcer) private var announcer
///
/// .onChange(of: isCopied) { _, isCopied in
///     if isCopied { announcer.announce(String(localized: CopyableTextLook.copiedWords)) }
/// }
/// ```
struct Announcer: Sendable {
    /// Announces words to VoiceOver, which speaks them and stays where it was.
    let announce: @MainActor @Sendable (String) -> Void

    /// The system's announcements, through `AccessibilityNotification.Announcement`.
    static let system = Announcer { words in
        AccessibilityNotification.Announcement(words).post()
    }
}

extension EnvironmentValues {
    /// Where the views below announce to VoiceOver: the system, unless a test puts its own.
    @Entry var announcer = Announcer.system
}
