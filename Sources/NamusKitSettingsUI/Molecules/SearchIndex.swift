import Foundation
import NamusKitCore

/// The words of every section and setting, folded once in one language, so a search only compares text.
///
/// Folding resolves each title, subtitle, keyword and option in the language and folds away case, accents and widths;
/// an index does that once, when it's made, rather than on every keystroke.
struct SearchIndex: Sendable {
    /// A section with its words and each of its settings' words, in the order shown.
    private struct Entry: Sendable {
        let section: SettingsSection
        let text: SearchText
        let settingTexts: [SearchText]
    }

    private let entries: [Entry]

    /// Folds the words of `sections` in `locale`'s language.
    init(sections: [SettingsSection], locale: Locale) {
        entries = sections.map { section in
            let text = SearchText(section: section, locale: locale)
            return Entry(
                section: section,
                text: text,
                settingTexts: section.settings.map { SearchText(setting: $0, locale: locale, after: text) }
            )
        }
    }

    /// The sections, each with only the settings whose words hold every one of `words`, leaving out those with none.
    ///
    /// A setting's words are its title, subtitle, keywords and options' titles, and its section's title and keywords;
    /// a section whose own words hold every word keeps all its settings. No words match everything. Fold the words
    /// with ``SearchText/words(of:locale:)`` in the index's language.
    func sections(matching words: [String]) -> [SettingsSection] {
        guard !words.isEmpty else { return entries.map(\.section) }
        return entries.compactMap { entry in
            if entry.text.holdsAll(words) { return entry.section }
            var found = entry.section
            found.settings = zip(entry.section.settings, entry.settingTexts)
                .filter { $0.1.holdsAll(words) }
                .map(\.0)
            return found.settings.isEmpty ? nil : found
        }
    }
}
