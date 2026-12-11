import SwiftUI

/// Values that change how expandable text looks: the role of its words and the tone of its "Read more" button.
/// ``ExpandableText`` draws with them.
///
/// Every value is optional: nil keeps the theme's own.
///
/// ```swift
/// ProductDescription()
///     .componentTokens(\.expandableText, ExpandableTextTokens(textRole: .secondary))
/// ```
///
/// The colour is a tone, never a colour, so the theme's checks cover it (``Theme/verify(overrides:)``). Whatever the
/// values, the button takes taps over at least ``HitArea/minimumSize`` and shows the theme's focus ring.
public struct ExpandableTextTokens: Sendable, Hashable {
    /// The role the words are drawn in. Nil: ``TextRole/body``.
    public var textRole: TextRole?
    /// The tone of the button that shows more or less. Nil: the accent.
    public var actionTone: Tone?

    /// Creates expandable text tokens; each value left out keeps the theme's.
    ///
    /// - Parameters:
    ///   - textRole: The role the words are drawn in.
    ///   - actionTone: The tone of the button that shows more or less.
    public init(textRole: TextRole? = nil, actionTone: Tone? = nil) {
        self.textRole = textRole
        self.actionTone = actionTone
    }

    /// These tokens with each value `overrides` sets in place of this one.
    func overridden(by overrides: ExpandableTextTokens) -> ExpandableTextTokens {
        ExpandableTextTokens(
            textRole: overrides.textRole ?? textRole,
            actionTone: overrides.actionTone ?? actionTone
        )
    }

    /// The role the words are drawn in.
    var resolvedTextRole: TextRole {
        textRole ?? .body
    }

    /// The tone of the button that shows more or less.
    var resolvedActionTone: Tone {
        actionTone ?? .accent
    }
}
