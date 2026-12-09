import SwiftUI

/// When a ``Banner`` announces itself to VoiceOver. A banner never announces itself as it comes back into view, as a
/// list scrolls or a screen shows again: only when it's newly shown.
public enum BannerAnnouncement: Sendable, Hashable, CaseIterable {
    /// It never announces itself: something else on the screen already says what it does.
    case never
    /// It announces itself when its `isPresented` turns `true` while its screen shows. A banner with no `isPresented`,
    /// or one shown from the start of its screen, stays quiet. The default.
    case whenPresented
    /// It also announces itself the first time it appears: for a banner an app shows by adding it, with no
    /// `isPresented`. Inside a lazy list that forgets rows scrolled far away, it may announce itself again when it
    /// comes back; give such a banner `isPresented`.
    case whenFirstShown
}

extension EnvironmentValues {
    /// When the banners below announce themselves to VoiceOver: when presented, unless `.bannerAnnounces(_:)` says
    /// otherwise.
    @Entry var bannerAnnouncement = BannerAnnouncement.whenPresented
}

extension View {
    /// Sets when the banners in this view announce themselves to VoiceOver; by default, when their `isPresented` turns
    /// `true`.
    ///
    /// ```swift
    /// if isSaved {
    ///     Banner("Saved", systemImage: "checkmark.circle", tone: .success)
    ///         .bannerAnnounces(.whenFirstShown) // shown by adding it, with no isPresented
    /// }
    ///
    /// ChatScreen()
    ///     .bannerAnnounces(.never) // the screen's own status line already says it
    /// ```
    ///
    /// Turn it off only where something else already says what the banner does, such as a status line VoiceOver
    /// reads.
    ///
    /// - Made of: an environment value the banners below read.
    /// - Used by: an app's screens that show a banner by adding it, or whose banner says what something else on them
    ///   already says.
    ///
    /// - Parameter announcement: When banners announce themselves.
    public func bannerAnnounces(_ announcement: BannerAnnouncement) -> some View {
        environment(\.bannerAnnouncement, announcement)
    }
}

/// A banner's title as VoiceOver can speak it: a string as it is, or a resource resolved in the banner's locale.
enum BannerSpokenTitle {
    /// A string shown as it is.
    case plain(String)
    /// A localized string resource.
    case resource(LocalizedStringResource)

    /// The words, in `locale`.
    func resolved(in locale: Locale) -> String {
        switch self {
        case .plain(let words):
            return words
        case .resource(var resource):
            resource.locale = locale
            return String(localized: resource)
        }
    }
}

/// What a banner remembers between appearing and going, to tell a banner newly shown from one that comes back into
/// view: whether its `isPresented` turned `false` since it last showed, and whether it has shown at all.
struct BannerPresentation: Equatable {
    /// How a banner announces itself.
    enum Cue: Equatable {
        /// VoiceOver speaks these words and stays where it was.
        case speak(String)
        /// VoiceOver moves to the banner's words and reads them.
        case moveFocus
    }

    /// Whether the banner's next appearance is a presentation: its `isPresented` was `false` when it was made or
    /// when it last went.
    private(set) var awaitsPresentation: Bool
    /// Whether the banner has appeared before.
    private(set) var hasAppeared = false

    /// The memory of a banner made with its `isPresented` `false` (`startsHidden`) or showing.
    init(startsHidden: Bool) {
        awaitsPresentation = startsHidden
    }

    /// The banner went, with its `isPresented` now `isPresented`: `false` means it was hidden, so showing it again is
    /// a presentation; `true` means it only left the screen, as a list scrolled or another screen showed.
    mutating func disappeared(isPresented: Bool) {
        if !isPresented {
            awaitsPresentation = true
        }
    }

    /// The banner appeared: whether it announces itself, `announcing` as the app asks.
    mutating func appeared(announcing: BannerAnnouncement) -> Bool {
        defer {
            awaitsPresentation = false
            hasAppeared = true
        }
        switch announcing {
        case .never: return false
        case .whenPresented: return awaitsPresentation
        case .whenFirstShown: return awaitsPresentation || !hasAppeared
        }
    }

    /// How a banner announces itself: by speaking `spokenTitle` where the kit could read the title, or else by
    /// moving VoiceOver to its words, which it can read only where they're drawn.
    static func cue(spokenTitle: String?) -> Cue {
        spokenTitle.map(Cue.speak) ?? .moveFocus
    }
}
