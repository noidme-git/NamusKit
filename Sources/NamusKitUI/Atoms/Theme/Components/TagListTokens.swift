import SwiftUI

/// Values that change how tag lists mark the tags they highlight, such as the interests two people share: the tone
/// and the symbol. ``TagList`` draws with them; its chips take ``ChipTokens``.
///
/// Every value is optional: nil keeps the theme's own.
///
/// ```swift
/// ProfileInterests()
///     .componentTokens(\.tagList, TagListTokens(highlightTone: .success, highlightSymbol: "person.2.fill"))
/// ```
///
/// The colour is a tone, never a colour, so the theme's checks cover it (``Theme/verify(overrides:)``). Whatever the
/// values, a highlighted tag leads with a symbol and VoiceOver says it's in common, so it never shows by colour alone.
public struct TagListTokens: Sendable, Hashable {
    /// The tone a highlighted tag is drawn in. Nil: the accent.
    public var highlightTone: Tone?
    /// The SF Symbol a highlighted tag leads with, one that says "in common". Nil: two people, "person.2".
    public var highlightSymbol: String?

    /// Creates tag list tokens; each value left out keeps the theme's.
    ///
    /// - Parameters:
    ///   - highlightTone: The tone a highlighted tag is drawn in.
    ///   - highlightSymbol: The SF Symbol a highlighted tag leads with.
    public init(highlightTone: Tone? = nil, highlightSymbol: String? = nil) {
        self.highlightTone = highlightTone
        self.highlightSymbol = highlightSymbol
    }

    /// These tokens with each value `overrides` sets in place of this one.
    func overridden(by overrides: TagListTokens) -> TagListTokens {
        TagListTokens(
            highlightTone: overrides.highlightTone ?? highlightTone,
            highlightSymbol: overrides.highlightSymbol ?? highlightSymbol
        )
    }

    /// The tone a highlighted tag is drawn in.
    var resolvedHighlightTone: Tone {
        highlightTone ?? .accent
    }

    /// The symbol a highlighted tag leads with.
    var resolvedHighlightSymbol: String {
        highlightSymbol ?? "person.2"
    }
}
