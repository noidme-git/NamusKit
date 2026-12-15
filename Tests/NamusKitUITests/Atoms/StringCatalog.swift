import Foundation

/// The parts of a String Catalog's JSON the tests read.
struct StringCatalog: Decodable {
    struct Entry: Decodable {
        var comment: String?
        var localizations: [String: Localization]
    }

    /// One language's words: one string, a form for each plural category, or one string with one of its numbers
    /// varied by that number's plural, through a substitution.
    struct Localization: Decodable {
        var stringUnit: StringUnit?
        var variations: Variations?
        var substitutions: [String: Substitution]?

        /// The forms for each plural category, such as "one" and "other"; nil for one string.
        var plural: [String: Variation]? {
            variations?.plural
        }

        /// Every form, by its plural category, or "" for one string. A string with a number varied by its plural has a
        /// form for each of that number's categories, with the number's form written in.
        var forms: [String: StringUnit] {
            if let plural {
                return plural.mapValues(\.stringUnit)
            }
            guard let stringUnit else { return [:] }
            guard let substitutions, !substitutions.isEmpty else { return ["": stringUnit] }
            let categories = Set(substitutions.values.flatMap { ($0.variations.plural ?? [:]).keys })
            return Dictionary(uniqueKeysWithValues: categories.map { category in
                (category, Self.written(stringUnit, substitutions: substitutions, category: category))
            })
        }

        /// The form whose English is the key: the one string, or the form for other counts, its numbers written in
        /// order, as the key writes them.
        var sourceForm: StringUnit? {
            guard substitutions == nil else {
                return forms["other"].map { other in
                    StringUnit(state: other.state, value: other.value.replacing(/%[0-9]+\$/, with: "%"))
                }
            }
            return stringUnit ?? plural?["other"]?.stringUnit
        }

        /// `unit` with each substitution it names written in, in its form for `category`, "%arg" as the number's own
        /// numbered placeholder, as the compiler writes it: reviewed only where the string and each form are.
        static func written(_ unit: StringUnit, substitutions: [String: Substitution], category: String) -> StringUnit {
            var state = unit.state
            let value = unit.value.replacing(/%(?:[0-9]+\$)?#@(?<name>[A-Za-z0-9_]+)@/) { match in
                guard let substitution = substitutions[String(match.output.name)],
                      let form = substitution.variations.plural?[category]?.stringUnit else {
                    return String(match.output.0)
                }
                if form.state != "translated" {
                    state = form.state
                }
                return form.value.replacing("%arg", with: "%\(substitution.argNum)$\(substitution.formatSpecifier)")
            }
            return StringUnit(state: state, value: value)
        }
    }

    struct Variations: Decodable {
        var plural: [String: Variation]?
    }

    /// One number of a string, varied by its plural: which of the string's numbers, its format, and its forms.
    struct Substitution: Decodable {
        var argNum: Int
        var formatSpecifier: String
        var variations: Variations
    }

    struct Variation: Decodable {
        var stringUnit: StringUnit
    }

    struct StringUnit: Decodable, Equatable {
        var state: String
        var value: String
    }

    var sourceLanguage: String
    var strings: [String: Entry]
}
