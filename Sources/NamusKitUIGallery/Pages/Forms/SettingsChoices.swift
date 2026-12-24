import NamusKitUI
import SwiftUI

/// The states the app's settings are shown in: every section; a search that finds settings in two sections; a search
/// that finds none; a failed load; and loading.
enum SettingsState: PageState {
    case settings
    case searching
    case noResults
    case failed
    case loading

    static let gallery = SettingsState.settings
}

/// A value a setting offers from a menu, such as who sees something, with the words the menu and its row show.
protocol SettingsChoice: CaseIterable, Hashable, Sendable where AllCases == [Self] {
    /// The words for the value, in the menu and after the setting's name.
    var title: String { get }
}

/// Who may see something about the person, such as when they were last on.
enum SettingsAudience: SettingsChoice {
    case everyone
    case contacts
    case nobody

    var title: String {
        switch self {
        case .everyone: "Everyone"
        case .contacts: "My contacts"
        case .nobody: "Nobody"
        }
    }
}

/// When the photos and videos people are sent download without being tapped.
enum SettingsDownload: SettingsChoice {
    case always
    case wifiOnly
    case never

    var title: String {
        switch self {
        case .always: "Wi-Fi and mobile data"
        case .wifiOnly: "Wi-Fi only"
        case .never: "Never"
        }
    }
}

/// The note under a section: a line on what its settings do and, where a line can't say it all, the rest a tap away.
struct SettingsFootnote: Equatable {
    /// The line under the section.
    let text: String
    /// What "Learn more" opens; nil where the line says it all.
    let learnMore: String?
}

/// The sections of the settings, in the order they show.
enum SettingsSection: CaseIterable, Identifiable {
    case privacy
    case notifications
    case appearance
    case data
    case about

    var id: Self {
        self
    }

    /// The section's heading.
    var title: String {
        switch self {
        case .privacy: "Privacy"
        case .notifications: "Notifications"
        case .appearance: "Appearance"
        case .data: "Storage and data"
        case .about: "About"
        }
    }

    /// The note under the section; nil for a section whose rows explain themselves.
    var footnote: SettingsFootnote? {
        switch self {
        case .privacy:
            SettingsFootnote(
                text: "Turn off read receipts and you won't see other people's either.",
                learnMore: """
                Read receipts let people know you've seen their messages. They work both ways: while yours are off, \
                no one sees when you've read what they sent, and you don't see when they've read what you sent.
                """
            )
        case .notifications:
            SettingsFootnote(text: "Previews put the first words of a message in its alert.", learnMore: nil)
        case .data:
            SettingsFootnote(text: "Voice messages always download, so they're ready to play.", learnMore: nil)
        case .appearance, .about:
            nil
        }
    }
}

/// One setting, in the section it shows in.
enum SettingsRow: CaseIterable, Identifiable {
    case lastSeen
    case profilePhoto
    case readReceipts
    case messageAlerts
    case groupAlerts
    case previews
    case theme
    case mediaDownload
    case lessDataForCalls
    case version

    var id: Self {
        self
    }

    /// The section the setting shows in.
    var section: SettingsSection {
        switch self {
        case .lastSeen, .profilePhoto, .readReceipts: .privacy
        case .messageAlerts, .groupAlerts, .previews: .notifications
        case .theme: .appearance
        case .mediaDownload, .lessDataForCalls: .data
        case .version: .about
        }
    }

    /// The setting's name.
    var title: String {
        switch self {
        case .lastSeen: "Last seen"
        case .profilePhoto: "Profile photo"
        case .readReceipts: "Read receipts"
        case .messageAlerts: "Message alerts"
        case .groupAlerts: "Group alerts"
        case .previews: "Show previews"
        case .theme: "Theme"
        case .mediaDownload: "Download media"
        case .lessDataForCalls: "Use less data for calls"
        case .version: "Version"
        }
    }

    /// Words besides its name that a search finds the setting by: what it's about.
    var keywords: [String] {
        switch self {
        case .lastSeen: ["online", "status"]
        case .profilePhoto: ["picture"]
        case .readReceipts: ["blue ticks", "seen"]
        case .messageAlerts: ["sounds", "vibrate"]
        case .groupAlerts: ["sounds", "vibrate"]
        case .previews: ["lock screen", "banner"]
        case .theme: ["dark", "light", "colours", "colors"]
        case .mediaDownload: ["photos", "videos", "mobile data", "Wi-Fi"]
        case .lessDataForCalls: ["mobile data", "voice", "video"]
        case .version: ["app", "update"]
        }
    }

    /// The symbol on the tile before its name.
    var systemImage: String {
        switch self {
        case .lastSeen: "clock.fill"
        case .profilePhoto: "person.crop.circle.fill"
        case .readReceipts: "checkmark.circle.fill"
        case .messageAlerts: "bell.badge.fill"
        case .groupAlerts: "person.3.fill"
        case .previews: "text.bubble.fill"
        case .theme: "paintpalette.fill"
        case .mediaDownload: "arrow.down.circle.fill"
        case .lessDataForCalls: "phone.fill"
        case .version: "info.circle.fill"
        }
    }

    /// The tile's colour, as one of the theme's tones.
    var tone: Tone {
        switch section {
        case .privacy: .accent
        case .notifications: .danger
        case .appearance: .warning
        case .data: .success
        case .about: .accent
        }
    }
}

/// A section as the page shows it: the section, and those of its rows that show.
struct SettingsGroup: Equatable, Identifiable {
    /// The section.
    let section: SettingsSection
    /// Its rows that show, in order: while people search, the ones found.
    let rows: [SettingsRow]

    var id: SettingsSection {
        section
    }
}

/// The person's settings as the page keeps them: each setting's value, what's typed in the search field, and whether
/// they loaded. A value the page keeps, so its rules are checked without drawing it.
struct SettingsChoices: Equatable {
    /// Who sees when the person was last on.
    var lastSeen = SettingsAudience.contacts
    /// Who sees the person's photo.
    var profilePhoto = SettingsAudience.everyone
    /// Whether people see when the person has read their messages.
    var sendsReadReceipts = true
    /// Whether the app alerts for messages from one person.
    var alertsForMessages = true
    /// Whether the app alerts for messages in groups.
    var alertsForGroups = true
    /// Whether an alert shows the first words of its message.
    var showsPreviews = true
    /// The family of themes the app is drawn in.
    var family = Theme.Family.glass
    /// Whether the app is light, dark or follows the system.
    var appearance = ThemePicker.AppearanceMode.system
    /// When photos and videos download by themselves: on Wi-Fi only, to spare mobile data.
    var mediaDownload = SettingsDownload.wifiOnly
    /// Whether calls spare mobile data at some cost to their sound and picture.
    var usesLessDataForCalls = false
    /// What's typed in the search field.
    var query = ""
    /// What the page shows: the settings, or their load's phase.
    private(set) var phase = ContentPhase.loaded

    /// The settings in `state`.
    init(_ state: SettingsState) {
        switch state {
        case .settings:
            break
        case .searching:
            query = "photo"
        case .noResults:
            query = "zebra"
        case .failed:
            phase = .failed
        case .loading:
            phase = .loading
        }
    }

    /// Whether people are searching: they typed something other than spaces.
    var isSearching: Bool {
        !query.allSatisfy(\.isWhitespace)
    }

    /// Whether the notes show under the sections: not while people search, when only what was found shows.
    var showsFootnotes: Bool {
        !isSearching
    }

    /// The sections that show, each with the rows that show, in order: while people search, only the rows whose name
    /// or the words they're about hold every word typed, in any case, folded as `locale`'s language folds them.
    func sections(locale: Locale) -> [SettingsGroup] {
        let search = SearchQuery(query, locale: locale)
        return SettingsSection.allCases.compactMap { section in
            let rows = SettingsRow.allCases.filter { row in
                row.section == section && search.finds([row.title] + row.keywords)
            }
            return rows.isEmpty ? nil : SettingsGroup(section: section, rows: rows)
        }
    }

    /// Loads the settings again, after a failure.
    mutating func reload() {
        phase = .loaded
    }
}
