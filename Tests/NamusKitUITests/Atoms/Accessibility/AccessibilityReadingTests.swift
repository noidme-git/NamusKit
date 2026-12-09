import Foundation
import SwiftUI
import Testing
@testable import NamusKitUI

extension AccessibilityReading.Words {
    /// The words as VoiceOver hears them in `locale`, or nil for words the app gave, which the kit never reads.
    ///
    /// The kit's words resolve from its String Catalog where the build compiled it, and as their English keys where
    /// it didn't, so English is what the tests compare.
    func string(in locale: Locale) -> String? {
        switch self {
        case .kit(var resource):
            resource.locale = locale
            return String(localized: resource)
        case .given:
            return nil
        case .characters(let characters):
            return characters
        case .duration(let duration, let style):
            return style.locale(locale).format(duration)
        case .date(let date, let style):
            return style.locale(locale).format(date)
        case .relativeDate(let date, let style):
            return style.locale(locale).format(date)
        }
    }
}

extension AccessibilityReading {
    /// The label as VoiceOver hears it in English, in India.
    var englishLabel: String? {
        label?.string(in: Locale(identifier: "en_IN"))
    }

    /// The value as VoiceOver hears it in English, in India.
    var englishValue: String? {
        value?.string(in: Locale(identifier: "en_IN"))
    }
}

/// The seam between the kit's views and VoiceOver.
struct AccessibilityReadingTests {
    @Test("A hidden reading has no words and no traits")
    func hidden() {
        let hidden = AccessibilityReading.hidden
        #expect(hidden.isHidden)
        #expect(hidden.label == nil && hidden.value == nil && hidden.traits == [])
        #expect(!hidden.showsLargeContentViewer)
    }

    @Test("Characters read as they are, a length and a date in the reader's locale")
    func words() {
        let india = Locale(identifier: "en_IN")
        #expect(AccessibilityReading.Words.characters("12345").string(in: india) == "12345")
        let style = Duration.UnitsFormatStyle(allowedUnits: [.minutes, .seconds], width: .wide)
        #expect(AccessibilityReading.Words.duration(.seconds(272), style).string(in: india) == "4 minutes, 32 seconds")
        #expect(AccessibilityReading.Words.given(Text(verbatim: "Ada")).string(in: india) == nil)
    }

    @Test("Two readings are equal only with the same words, traits and visibility")
    func equality() {
        let sent = AccessibilityReading(label: .characters("1"))
        #expect(sent == AccessibilityReading(label: .characters("1")))
        #expect(sent != AccessibilityReading(label: .characters("2")))
        #expect(sent != AccessibilityReading(label: .characters("1"), traits: .updatesFrequently))
        #expect(sent != AccessibilityReading(label: .characters("1"), showsLargeContentViewer: true))
    }
}
