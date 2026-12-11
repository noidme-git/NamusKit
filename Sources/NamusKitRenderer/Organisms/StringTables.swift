import Foundation
import NamusKitLanguage

/// The app's words as its build compiled them: the String Catalog the manifest names, in a bundle's localizations.
///
/// It looks a key up in the localization that matches the locale best, by language and region, then in the bundle's
/// development language. A key the table doesn't hold gives nil, never the key itself, so a missing word draws the
/// node's fallback rather than a key a person can't read.
public struct BundleStringTable: StringTable {
    /// The bundle the catalog was compiled into.
    public let bundle: Bundle

    /// A table read from `bundle`, usually `.main`.
    public init(bundle: Bundle) {
        self.bundle = bundle
    }

    /// The format of `key` in `table`, in the localization that matches `locale` best; nil when there's none.
    public func format(for key: StringKey, inTable table: String, locale: Locale) -> String? {
        let available = bundle.localizations
        let preferred = Bundle.preferredLocalizations(from: available, forPreferences: [locale.identifier])
        let candidates = preferred + [bundle.developmentLocalization].compactMap { $0 }
        for localization in candidates {
            guard let path = bundle.path(forResource: localization, ofType: "lproj"),
                  let localized = Bundle(path: path) else { continue }
            let missing = "\u{0}"
            let format = localized.localizedString(forKey: key.rawValue, value: missing, table: table)
            if format != missing { return format }
        }
        return nil
    }
}

/// Words held in memory, by locale and key: for tests and previews.
///
/// ```swift
/// let words = InMemoryStringTable(["en": ["home.title": "Home", "cart.count": "%lld in cart"]])
/// ```
public struct InMemoryStringTable: StringTable {
    /// The formats by locale identifier, then by key.
    public let formats: [String: [String: String]]

    /// A table of `formats`, by locale identifier and then key, for every table name.
    public init(_ formats: [String: [String: String]]) {
        self.formats = formats
    }

    /// The format of `key` for `locale`: by its full identifier, then its language, then English.
    public func format(for key: StringKey, inTable table: String, locale: Locale) -> String? {
        let language = locale.language.languageCode?.identifier
        for identifier in [locale.identifier, language, "en"].compactMap({ $0 }) {
            if let format = formats[identifier]?[key.rawValue] { return format }
        }
        return nil
    }
}
