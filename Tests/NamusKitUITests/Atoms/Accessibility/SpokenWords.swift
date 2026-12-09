import Foundation
import SwiftUI
@testable import NamusKitUI

extension Text {
    /// The words VoiceOver says for this text where the language is English: the kit's own words, the app's, and
    /// numbers, dates and amounts formatted as English writes them.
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

    /// The words of its hint, in English; nil without one.
    @MainActor
    var spokenHint: String? {
        hint?.spokenWords
    }
}
