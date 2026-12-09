import SwiftUI

extension Theme {
    /// How strongly a theme answers events with haptics. The system's own setting always wins: with System Haptics
    /// off, nothing plays.
    public enum Haptics: Sendable, Hashable, CaseIterable {
        /// No haptics.
        case off
        /// Light taps only, even for successes and warnings.
        case subtle
        /// The system's haptics for each event.
        case standard

        /// Something a person did or saw that haptics can mark.
        public enum Event: Sendable, Hashable, CaseIterable {
            /// A selection changed: a chip, a swatch, a page, a step.
            case selection
            /// Something crossed a threshold, such as a swipe that will act when released.
            case impact
            /// Something went well: an item added, an order placed, a match.
            case success
            /// Something was refused or reached a limit.
            case warning
        }

        /// The feedback for `event` in this style, or `nil` for none.
        public func feedback(for event: Event) -> SensoryFeedback? {
            switch (self, event) {
            case (.off, _): nil
            case (.subtle, .selection), (.standard, .selection): .selection
            case (.subtle, _): .impact(weight: .light, intensity: 0.6)
            case (.standard, .impact): .impact(weight: .medium)
            case (.standard, .success): .success
            case (.standard, .warning): .warning
            }
        }
    }
}
