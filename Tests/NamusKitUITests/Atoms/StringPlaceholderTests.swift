import Foundation
import Testing

/// The placeholders in every kit's words: each form of a word, in every language of every kit's String Catalog, reads
/// the arguments its key reads, each once and as the same type, numbered or in turn. The rule lives here alone, and
/// reads each kit's catalogue through ``KitCatalogs``.
///
/// It read only NamusKitUI's catalogue; the other kits counted "%@", or nothing, so a safety notice whose Hindi dropped
/// its "%@" would have passed, and no longer said whose keys changed.
struct StringPlaceholderTests {
    @Test(
        "Every kit's translations keep the key's placeholders, each argument once and as its type, in every form",
        arguments: KitCatalogs.kits
    )
    func translationsKeepPlaceholders(kit: String) throws {
        for finding in try Self.findings(in: KitCatalogs.catalog(of: kit)) {
            Issue.record(Comment(rawValue: "\(kit): \(finding)"))
        }
    }

    @Test("A form that drops a placeholder, and a language with no form, are found in any kit's catalogue")
    func findsWhatAFormLost() throws {
        let catalog = try JSONDecoder().decode(StringCatalog.self, from: Data(Self.notice.utf8))
        #expect(Self.findings(in: catalog) == [
            "%@'s keys changed in hi: की कुंजियाँ बदल गईं",
            "%@'s keys changed in te has no form"
        ])
    }

    /// Counting only the numbers, a translation that dropped, added or misnumbered a word placeholder, "%@", passed,
    /// and the app would fill in the wrong value, or none: a price without its unit, a name where a count goes.
    @Test(
        "The placeholder check refuses a form that drops, adds, retypes or misnumbers a placeholder",
        arguments: [
            ("%@ per %@", "%@ per"),
            ("%@ per %@", "%@ per %@ %@"),
            ("%lld of %@", "%@ of %@"),
            ("%lld new", "%d new"),
            ("%@ per %@", "%1$@ per %1$@"),
            ("%@ per %@", "%2$@ per %@")
        ]
    )
    func placeholderCheckRefuses(key: String, form: String) {
        #expect(!Self.keepsPlaceholders(form, of: key))
    }

    @Test(
        "The placeholder check takes a form that reads each argument once, as its type, in its own order",
        arguments: [
            ("%@ per %@", "every %2$@, %1$@"),
            ("%lld of %lld left", "%2$lld, %1$lld left"),
            ("Close", "Close"),
            ("%lld percent off", "%lld%% off")
        ]
    )
    func placeholderCheckTakes(key: String, form: String) {
        #expect(Self.keepsPlaceholders(form, of: key))
    }

    /// A safety notice whose Hindi dropped the contact's name, and whose Telugu has no form at all.
    static let notice = """
        {
          "sourceLanguage": "en",
          "strings": {
            "%@'s keys changed": {
              "comment": "Warning on a contact whose keys changed. The parameter is the contact's name.",
              "localizations": {
                "en": { "stringUnit": { "state": "translated", "value": "%@'s keys changed" } },
                "hi": { "stringUnit": { "state": "translated", "value": "की कुंजियाँ बदल गईं" } },
                "ta": { "stringUnit": { "state": "translated", "value": "%@-இன் விசைகள் மாறிவிட்டன" } },
                "te": { }
              }
            }
          }
        }
        """

    /// What breaks the rule in `catalog`, sorted: each form, in any language, that is empty or doesn't read its key's
    /// placeholders, and each language with no form at all, which would show the key's English.
    static func findings(in catalog: StringCatalog) -> [String] {
        catalog.strings.flatMap { key, entry in
            entry.localizations.flatMap { language, localization -> [String] in
                let forms = localization.forms
                guard !forms.isEmpty else { return ["\(key) in \(language) has no form"] }
                return forms.compactMap { form, unit in
                    // A translation may number its placeholders, "%2$@", to put them in its own order.
                    let keeps = !unit.value.isEmpty && keepsPlaceholders(unit.value, of: key)
                    return keeps ? nil : "\(key) in \(language)\(form.isEmpty ? "" : ", \(form)"): \(unit.value)"
                }
            }
        }
        .sorted()
    }

    /// A placeholder of a format string: the argument it reads, counted from 1, and its conversion, such as "lld" for a
    /// number or "@" for a string.
    struct Placeholder: Hashable, Comparable {
        var argument: Int
        var conversion: String

        static func < (lhs: Self, rhs: Self) -> Bool {
            (lhs.argument, lhs.conversion) < (rhs.argument, rhs.conversion)
        }
    }

    /// Whether `form` reads the arguments `key` reads, each once and as the same type, in any order: a translation may
    /// put the numbers and words it fills in where its language puts them.
    static func keepsPlaceholders(_ form: String, of key: String) -> Bool {
        guard let kept = placeholders(in: form), let expected = placeholders(in: key) else { return false }
        return kept.sorted() == expected.sorted()
    }

    /// The placeholders `value` holds: a numbered one, "%2$@", reads the argument it names, and the others read the
    /// arguments in turn, as `String(format:)` fills them in. Nil where it mixes the two, which no format string may;
    /// "%%" is a percent sign, not a placeholder.
    static func placeholders(in value: String) -> [Placeholder]? {
        // A position, flags, a width, a precision, a length such as "ll", then the conversion, all ASCII.
        let specifier =
            /%(?:%|(?:(?<position>[0-9]+)\$)?[-+ #0]*[0-9]*(?:\.[0-9]+)?(?<conversion>(?:hh?|ll?|[qLztj])?[@a-zA-Z]))/
        var numbered: [Placeholder] = []
        var inTurn: [Placeholder] = []
        for match in value.matches(of: specifier) {
            guard let conversion = match.output.conversion.map(String.init) else { continue }
            if let position = match.output.position, let argument = Int(position) {
                numbered.append(Placeholder(argument: argument, conversion: conversion))
            } else {
                inTurn.append(Placeholder(argument: inTurn.count + 1, conversion: conversion))
            }
        }
        if numbered.isEmpty { return inTurn }
        return inTurn.isEmpty ? numbered : nil
    }

    /// How many numbers `key` holds.
    static func numberCount(in key: String) -> Int {
        (placeholders(in: key) ?? []).count(where: { $0.conversion == "lld" })
    }
}
