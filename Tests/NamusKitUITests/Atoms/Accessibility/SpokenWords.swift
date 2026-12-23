import Foundation
import SwiftUI
@testable import NamusKitUI

/// How the tests check the words VoiceOver reads.
///
/// The kit's words, characters and formatted values are ``ViewAccessibility/Words`` kept as what they're made of, so a
/// test reads them as a string in a locale with ``ViewAccessibility/Words/string(in:)``: public Foundation API, no
/// screen reader. English is what the tests compare: the kit's words resolve from its String Catalog where the build
/// compiled it, and as their English keys where it didn't.
///
/// Only words given as a `Text` that the kit builds around the app's own (a count and the app's noun, a unit price
/// and the app's unit) have no string to read. ``SwiftUI/Text/spokenWords`` resolves those through
/// `Text._resolveText(in:)`, underscored SwiftUI API with no documentation, which an SDK update may change or remove.
/// Then only those few assertions stop compiling (`CountTextTests` and `PriceTextTests`); the format of their numbers
/// is checked on its own through `FormatStyle` as well.
extension ViewAccessibility.Words {
    /// The words as VoiceOver hears them in `locale`, or nil for words given as a `Text`, which have no string.
    func string(in locale: Locale) -> String? {
        switch self {
        case .kit(var resource):
            resource.locale = locale
            return String(localized: resource)
        case .given:
            return nil
        case .characters(let characters):
            return characters
        case .formatted(let formatted):
            return formatted.string(in: locale)
        }
    }

    /// The words as VoiceOver hears them in English, in India.
    var english: String? {
        string(in: Locale(identifier: "en_IN"))
    }
}

extension ViewAccessibility {
    /// The label given in place of the view's own, as VoiceOver hears it in English; nil where the view keeps its own
    /// or the words are given as a `Text`.
    var englishLabel: String? {
        label.words?.english
    }

    /// The value as VoiceOver hears it in English; nil without one.
    var englishValue: String? {
        value?.english
    }

    /// The hint as VoiceOver hears it in English; nil without one.
    var englishHint: String? {
        hint?.english
    }

    /// The words given as a `Text` in place of the view's own, resolved in English; nil for any other label.
    /// Underscored SwiftUI API; see above.
    @MainActor
    var spokenGivenLabel: String? {
        guard case .words(.given(let text)) = label else { return nil }
        return text.spokenWords
    }
}

extension Text {
    /// The kit's own words for `key`, from its String Catalog, built as the kit's views build the words they show, to
    /// compare with `==`.
    static func kit(_ key: LocalizedStringKey) -> Text {
        Text(key, bundle: .module)
    }

    /// The words VoiceOver says for this text where the language is English: numbers formatted as English writes
    /// them. Underscored SwiftUI API; see above.
    @MainActor
    var spokenWords: String {
        words(in: Locale(identifier: "en_IN"))
    }

    /// The words this text shows and VoiceOver says in `locale`: the kit's words in its language where the build
    /// compiled them, and numbers written as it writes them, in its digits. Underscored SwiftUI API; see above.
    @MainActor
    func words(in locale: Locale) -> String {
        var environment = EnvironmentValues()
        environment.locale = locale
        environment.calendar = Calendar(identifier: .gregorian)
        environment.timeZone = TimeZone(identifier: "UTC") ?? .gmt
        return _resolveText(in: environment)
    }
}
