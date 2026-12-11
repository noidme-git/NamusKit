import Foundation
import NamusKitWire

/// What a project's String Catalog (`<table>.xcstrings`, Apple's format) holds, as far as checking a project needs:
/// each key, the locales it's translated into, and how many arguments its format places.
///
/// The catalog is read strictly as JSON, but its shape is Apple's, so keys this reader doesn't use are passed over
/// rather than refused. Only the parts it reads are held to a shape.
struct StringCatalog: Sendable {
    /// One key of the catalog.
    struct Entry: Hashable, Sendable {
        /// The locales with a translation: a string unit or variations.
        var locales: Set<String>
        /// How many arguments the format places: the highest position a `%n$` names, or the number of specifiers,
        /// whichever is larger, across every locale and variation.
        var argumentCount: Int
    }

    /// The language the keys are written for.
    let sourceLanguage: String
    /// The keys.
    let entries: [String: Entry]

    /// How deeply variations nest (plural inside device, and the like) before the catalog is refused.
    static let maximumVariationDepth = 4

    /// The catalog in `data`, or the diagnostics that say why it can't be read.
    static func read(_ data: Data, file: String, limits: Limits) -> Result<StringCatalog, LanguageError> {
        func refuse(
            _ code: Diagnostic.Code,
            at pointer: JSONPointer = .root,
            _ message: String
        ) -> Result<StringCatalog, LanguageError> {
            .failure(.invalid([Diagnostic(code, file: file, at: pointer, message)]))
        }
        guard data.count <= limits.stringCatalogBytes else {
            return refuse(
                .fileTooLarge,
                "The String Catalog has \(data.count) bytes; it has at most \(limits.stringCatalogBytes)."
            )
        }
        let document: JSONValue
        do {
            document = try JSONValue(parsing: data)
        } catch {
            return .failure(.invalid([DefinitionReader.diagnostic(for: error, file: file)]))
        }
        guard case .object(let root) = document else {
            return refuse(.wrongKind, "A String Catalog is a JSON object with \"sourceLanguage\" and \"strings\".")
        }
        guard case .string(let sourceLanguage)? = root["sourceLanguage"] else {
            return refuse(.missingKey, "The String Catalog needs \"sourceLanguage\".")
        }
        guard case .object(let strings)? = root["strings"] else {
            return refuse(.missingKey, "The String Catalog needs \"strings\", an object of keys.")
        }
        var entries: [String: Entry] = [:]
        for (key, value) in strings {
            let pointer = JSONPointer.root.appending("strings").appending(key)
            guard case .object(let members) = value else {
                return refuse(.wrongKind, at: pointer, "Each key of a String Catalog holds an object.")
            }
            var entry = Entry(locales: [], argumentCount: 0)
            if case .object(let localizations)? = members["localizations"] {
                for (locale, localization) in localizations {
                    var formats: [String] = []
                    guard collectFormats(in: localization, depth: 0, into: &formats) else {
                        return refuse(
                            .tooDeep,
                            at: pointer.appending("localizations").appending(locale),
                            "Variations nest at most \(maximumVariationDepth) deep."
                        )
                    }
                    guard !formats.isEmpty else { continue }
                    entry.locales.insert(locale)
                    for format in formats {
                        entry.argumentCount = max(entry.argumentCount, FormatSpecifiers.argumentCount(in: format))
                    }
                }
            }
            entries[key] = entry
        }
        return .success(StringCatalog(sourceLanguage: sourceLanguage, entries: entries))
    }

    /// Adds the format of every string unit under `localization`, through variations; false when they nest too
    /// deeply.
    private static func collectFormats(in localization: JSONValue, depth: Int, into formats: inout [String]) -> Bool {
        guard depth <= maximumVariationDepth, case .object(let members) = localization else {
            return depth <= maximumVariationDepth
        }
        if case .object(let unit)? = members["stringUnit"], case .string(let value)? = unit["value"] {
            formats.append(value)
        }
        if case .object(let variations)? = members["variations"] {
            for (_, kind) in variations {
                guard case .object(let cases) = kind else { continue }
                for (_, variant) in cases where !collectFormats(in: variant, depth: depth + 1, into: &formats) {
                    return false
                }
            }
        }
        return true
    }
}

/// Counts the arguments a printf-style format places, as Foundation's `String(format:)` reads it.
enum FormatSpecifiers {
    /// The conversions that end a specifier.
    private static let conversions = Set("@dDiuUxXoOfFeEgGcCsSpaA".unicodeScalars)
    /// The length modifiers a specifier may carry.
    private static let lengths = Set("hlqLztj".unicodeScalars)
    /// The flags a specifier may carry.
    private static let flags = Set("-+ #0'".unicodeScalars)

    /// The arguments `format` places: the highest position a `%n$` names, or the number of specifiers without a
    /// position, whichever is larger. `%%` places none, and a substitution (`%#@name@`) places one.
    static func argumentCount(in format: String) -> Int {
        let scalars = Array(format.unicodeScalars)
        var unpositioned = 0
        var highestPosition = 0
        var index = 0
        while index < scalars.count {
            guard scalars[index] == "%" else {
                index += 1
                continue
            }
            index += 1
            guard index < scalars.count else { break }
            if scalars[index] == "%" {
                index += 1
                continue
            }
            // A position: digits followed by `$`.
            var position: Int?
            var lookahead = index
            var number = 0
            while lookahead < scalars.count, lookahead - index < 3, scalars[lookahead].isASCII,
                  let digit = Int(String(scalars[lookahead])) {
                number = number * 10 + digit
                lookahead += 1
            }
            if lookahead > index, lookahead < scalars.count, scalars[lookahead] == "$" {
                position = number
                index = lookahead + 1
            }
            if index < scalars.count, scalars[index] == "#", index + 1 < scalars.count, scalars[index + 1] == "@" {
                // A substitution: `%#@name@`.
                index += 2
                while index < scalars.count, scalars[index] != "@" { index += 1 }
                index += 1
            } else {
                while index < scalars.count, flags.contains(scalars[index]) { index += 1 }
                while index < scalars.count, isDigit(scalars[index]) { index += 1 }
                if index < scalars.count, scalars[index] == "." {
                    index += 1
                    while index < scalars.count, isDigit(scalars[index]) { index += 1 }
                }
                while index < scalars.count, lengths.contains(scalars[index]) { index += 1 }
                guard index < scalars.count, conversions.contains(scalars[index]) else { continue }
                index += 1
            }
            if let position {
                highestPosition = max(highestPosition, position)
            } else {
                unpositioned += 1
            }
        }
        return max(highestPosition, unpositioned)
    }

    private static func isDigit(_ scalar: Unicode.Scalar) -> Bool {
        scalar.isASCII && ASCII.isDigit(UInt8(scalar.value))
    }
}
