import SwiftUI

/// The ``ViewAccessibility`` values applied in a part of the view tree: each value a view there gave
/// `viewAccessibility(_:)`, inner views first.
///
/// Nothing in an app reads it, and SwiftUI gathers a preference only for a view above that reads it, so it costs an
/// app nothing. The tests draw a component as an app does and read this off it, so a component that stopped applying
/// its label, traits or tap area fails there.
struct AppliedAccessibility: PreferenceKey {
    static let defaultValue: [ViewAccessibility] = []

    static func reduce(value: inout [ViewAccessibility], nextValue: () -> [ViewAccessibility]) {
        value += nextValue()
    }
}

/// What runs the actions of the ``ViewAccessibility`` values applied in a part of the view tree: each value with the
/// view's own `perform`, inner views first. It's what VoiceOver's activation, named actions and swipes up and down run.
///
/// Like ``AppliedAccessibility``, nothing in an app reads it, so it costs an app nothing. The tests draw a component
/// and run its actions through it, as VoiceOver would, so a component whose action stopped reaching its rules, or
/// stopped writing to its log, fails there, not only one whose rules changed.
struct AppliedAccessibilityActions: PreferenceKey {
    /// One applied value and what runs its actions.
    struct Performer {
        /// The value the view applied.
        let accessibility: ViewAccessibility
        /// Runs one of the value's actions, as the view does when VoiceOver asks for it.
        let perform: (ViewAccessibility.ActionValue) -> Void
    }

    static var defaultValue: [Performer] {
        []
    }

    static func reduce(value: inout [Performer], nextValue: () -> [Performer]) {
        value += nextValue()
    }
}
