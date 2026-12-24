import SwiftUI

/// A short highlight on a card, or a status after a person's name, with an optional symbol, in a tone: "Bestseller" on
/// a product, "Liked you" or "Profile created by her father" on a profile, "Top rated" after a name.
///
/// The app decides the highlights and their words; the kit only shows them, in the order given. A highlight says
/// what's true of the item: the kit adds none of its own, so a card never claims more than the app passed in.
///
/// ```swift
/// Highlight(Text("Bestseller"))
/// Highlight(Text("Liked you"), systemImage: "heart.fill", tone: .success)
/// ```
public struct Highlight: Sendable, Equatable {
    /// The highlight's words.
    public var title: Text
    /// An SF Symbol shown before the words; nil for none.
    public var systemImage: String?
    /// What the highlight's colour means.
    public var tone: Tone

    /// Creates a highlight.
    ///
    /// - Parameters:
    ///   - title: The highlight's words.
    ///   - systemImage: An SF Symbol shown before them; none by default.
    ///   - tone: What its colour means; the accent by default.
    public init(_ title: Text, systemImage: String? = nil, tone: Tone = .accent) {
        self.title = title
        self.systemImage = systemImage
        self.tone = tone
    }
}
