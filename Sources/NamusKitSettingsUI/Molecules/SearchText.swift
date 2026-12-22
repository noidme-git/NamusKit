import Foundation
import NamusKitCore

/// The words a section or a setting can be found by, folded for matching: titles and keywords in one line, without
/// case, accents or character widths.
struct SearchText: Sendable {
    /// The folded text searched.
    let text: String

    /// The words of a section's title and keywords.
    init(section: SettingsSection, locale: Locale) {
        text = Self.folded([section.title] + section.keywords, locale: locale)
    }

    /// The words of a setting's title, subtitle, keywords and options' titles, after those of its section.
    init(setting: Setting, locale: Locale, after section: SearchText) {
        var resources = [setting.title] + setting.keywords
        if let subtitle = setting.subtitle {
            resources.append(subtitle)
        }
        if case .choice(let options, _) = setting.kind {
            resources += options.map(\.title)
        }
        text = section.text + "\n" + Self.folded(resources, locale: locale)
    }

    /// Whether every word is part of the text.
    func holdsAll(_ words: [String]) -> Bool {
        words.allSatisfy { text.contains($0) }
    }

    /// The folded words of what a person typed, without the spaces between them.
    static func words(of query: String, locale: Locale) -> [String] {
        fold(query, locale: locale).split(whereSeparator: { $0.isWhitespace || $0.isNewline }).map(String.init)
    }

    /// The resources, each in `locale`'s language, folded and on lines of their own.
    private static func folded(_ resources: [LocalizedStringResource], locale: Locale) -> String {
        resources.map { resource in
            var resource = resource
            resource.locale = locale
            return fold(String(localized: resource), locale: locale)
        }
        .joined(separator: "\n")
    }

    /// The text without case, accents or character widths.
    private static func fold(_ text: String, locale: Locale) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: locale)
    }
}
