extension ViewAccessibility {
    /// What swiping up and down with VoiceOver does to a view that's adjusted rather than tapped, such as a slider or a
    /// stepper: which of the view's actions each runs. VoiceOver reads the view as adjustable, and Voice Control
    /// answers to "increment" and "decrement" with its name.
    struct Adjustment: Equatable, Sendable {
        /// The action a swipe up runs: the next value.
        let increment: ActionValue
        /// The action a swipe down runs: the value before.
        let decrement: ActionValue

        /// The adjustment that runs `increment` on a swipe up and `decrement` on a swipe down.
        init(increment: some Hashable & Sendable, decrement: some Hashable & Sendable) {
            self.increment = ActionValue(increment)
            self.decrement = ActionValue(decrement)
        }
    }
}
