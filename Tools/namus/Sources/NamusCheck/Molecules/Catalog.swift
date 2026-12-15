import Foundation

/// The translations of the project's catalog, `<stringTable>.xcstrings` (spec 8.7.3), as the check of words reads
/// them: for each key and locale, the value of its string unit and the values of its variations, at any depth.
/// The catalog's own shape is a rule of 0.1 §11, which a catalog that doesn't read as JSON breaks elsewhere.
struct Catalog: Sendable {
    /// What a catalog gives one key in one locale.
    struct Translation: Sendable {
        /// The value of its string unit, if it has one.
        var unit: String?
        /// The values of its variations, such as plural forms, in the order of their names.
        var variations: [String] = []

        /// Every value: the string unit's, then the variations'.
        var formats: [String] { (unit.map { [$0] } ?? []) + variations }
    }

    /// The translations, by key and then locale.
    private let translations: [String: [String: Translation]]

    /// What the catalog gives `key` in `locale`, if anything.
    func translation(of key: String, in locale: String) -> Translation? {
        translations[key]?[locale]
    }

    /// The catalog `bytes` hold; nil when they don't hold a JSON object.
    static func read(_ bytes: [UInt8]) -> Catalog? {
        guard let root = try? JSONSerialization.jsonObject(with: Data(bytes)) as? [String: Any] else { return nil }
        let strings = root["strings"] as? [String: Any] ?? [:]
        var translations: [String: [String: Translation]] = [:]
        for (key, entry) in strings {
            let localizations = (entry as? [String: Any])?["localizations"] as? [String: Any] ?? [:]
            for (locale, localization) in localizations {
                guard let localization = localization as? [String: Any] else { continue }
                var translation = Translation(unit: unitValue(in: localization))
                collectVariations(in: localization["variations"], into: &translation.variations)
                translations[key, default: [:]][locale] = translation
            }
        }
        return Catalog(translations: translations)
    }

    /// The value of the string unit of `object`, if it has one.
    private static func unitValue(in object: [String: Any]) -> String? {
        (object["stringUnit"] as? [String: Any])?["value"] as? String
    }

    /// The values of the string units under `variations`, each variation's name in code point order, at any depth.
    private static func collectVariations(in variations: Any?, into values: inout [String]) {
        guard let kinds = variations as? [String: Any] else { return }
        for kind in kinds.keys.sorted() {
            guard let forms = kinds[kind] as? [String: Any] else { continue }
            for form in forms.keys.sorted() {
                guard let variation = forms[form] as? [String: Any] else { continue }
                if let value = unitValue(in: variation) { values.append(value) }
                collectVariations(in: variation["variations"], into: &values)
            }
        }
    }
}
