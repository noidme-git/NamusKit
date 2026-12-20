/// How a person asked for an action that a gesture offers: by the gesture itself, such as a swipe or a hold, or by the
/// action's name, which VoiceOver, Voice Control and Full Keyboard Access offer in its place.
///
/// The kit's gesture modifiers hand it to the action they run, so the app can write where an action came from, which
/// says which way people use the gesture without saying what they did:
///
/// ```swift
/// MessageBubble(message)
///     .edgeSwipeAction(edge: .leading, systemImage: "arrowshape.turn.up.backward", label: "Reply") { source in
///         log.info("replied source=\(public: source)")
///         reply(to: message)
///     }
/// ```
public enum ActionSource: Sendable, Hashable, CaseIterable, CustomStringConvertible {
    /// The gesture: a swipe past its threshold, or a hold for its whole time.
    case gesture
    /// The action's name, chosen through VoiceOver's actions, Voice Control or Full Keyboard Access.
    case accessibilityAction

    /// The source in a word, safe to write to a log, as the kit's entries write a value: `gesture` or
    /// `accessibilityAction`.
    public var description: String {
        switch self {
        case .gesture: "gesture"
        case .accessibilityAction: "accessibilityAction"
        }
    }
}
