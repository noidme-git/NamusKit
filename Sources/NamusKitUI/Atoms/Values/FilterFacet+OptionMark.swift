import SwiftUI

extension FilterFacet {
    /// What the app marks an option with, beside its title, such as what reviewers felt about a topic: a symbol in a
    /// tone, and the words VoiceOver reads for it, so the mark never shows by colour alone. A ``ChipGroup`` draws it.
    ///
    /// ```swift
    /// let liked = FilterFacet.OptionMark(
    ///     systemImage: "hand.thumbsup.fill",
    ///     tone: .success,
    ///     accessibilityLabel: Text("Mostly positive")
    /// )
    /// FilterFacet.Option(id: "battery", title: Text("Battery"), count: 128, mark: liked)
    /// ```
    public struct OptionMark: Sendable, Equatable {
        /// The SF Symbol before the option's title.
        public var systemImage: String
        /// The tone the option's chip is drawn in while it isn't chosen.
        public var tone: Tone
        /// What VoiceOver reads for the mark, after the option's title, such as "Mostly positive".
        public var accessibilityLabel: Text

        /// Creates a mark.
        ///
        /// - Parameters:
        ///   - systemImage: The SF Symbol before the option's title.
        ///   - tone: The tone the option's chip is drawn in while it isn't chosen.
        ///   - accessibilityLabel: What VoiceOver reads for the mark, after the option's title.
        public init(systemImage: String, tone: Tone, accessibilityLabel: Text) {
            self.systemImage = systemImage
            self.tone = tone
            self.accessibilityLabel = accessibilityLabel
        }
    }
}
