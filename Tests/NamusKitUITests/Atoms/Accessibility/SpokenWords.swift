import Foundation
import SwiftUI
@testable import NamusKitUI

/// How the tests check the words VoiceOver reads.
///
/// Words that are a plain string or one of the kit's own strings are compared as `Text` values, with `==`, which is
/// public API: `Text(verbatim:)` for the app's words, and ``SwiftUI/Text/kit(_:)`` for the kit's, whose English the
/// String Catalog tests check. Only `Text` formatted from a value (a count, a price, a duration, a date, a percentage,
/// or a kit string with one in it) has no value to compare with, so ``SwiftUI/Text/spokenWords`` resolves it.
///
/// That resolving goes through `Text._resolveText(in:)`, underscored SwiftUI API with no documentation, which an SDK
/// update may change or remove. Then only the assertions on `spokenWords`, `spokenLabel` and `spokenValue` stop
/// compiling, all in the tests of formatted words. Each of those components also has a test of its
/// format's output in words, through `FormatStyle` (`CountdownTextTests.spokenWords`, `TimestampTextTests.spoken`,
/// `PriceTextTests`), which keeps checking the words; the plan is then to compare those components' `Text` with one
/// built from the same format, as the plain and kit strings are.
extension Text {
    /// The kit's own words for `key`, from its String Catalog, built as the kit's views build them, to compare with
    /// `==`.
    static func kit(_ key: LocalizedStringKey) -> Text {
        Text(key, bundle: .module)
    }

    /// The words VoiceOver says for this text where the language is English: numbers, dates, durations and amounts
    /// formatted as English writes them. Underscored SwiftUI API; see above.
    @MainActor
    var spokenWords: String {
        var environment = EnvironmentValues()
        environment.locale = Locale(identifier: "en_US")
        environment.calendar = Calendar(identifier: .gregorian)
        environment.timeZone = TimeZone(identifier: "UTC") ?? .gmt
        return _resolveText(in: environment)
    }
}

extension ViewAccessibility {
    /// The words of the label it gives in place of the view's own, in English; nil where the view keeps its own.
    @MainActor
    var spokenLabel: String? {
        label.text?.spokenWords
    }

    /// The words of its value, in English; nil without one.
    @MainActor
    var spokenValue: String? {
        value?.spokenWords
    }
}
