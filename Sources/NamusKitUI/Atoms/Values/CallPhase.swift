/// Where a call is, from its first ring to its end: what a ``CallTemplate`` shows and writes.
///
/// The app's call engine works it out. A call the app counts as calling or ringing is ``outgoing``, and one still
/// setting up its media after an answer is ``connecting``, however long that takes.
public enum CallPhase: Sendable, Hashable, CaseIterable {
    /// Someone is calling: people answer or decline.
    case incoming
    /// People are calling someone, whose phone may be ringing.
    case outgoing
    /// The call was answered and its media is being set up.
    case connecting
    /// The call is up: people hear, and may see, each other.
    case connected
    /// The call dropped for a moment and is coming back.
    case reconnecting
    /// The call is held, by either side.
    case onHold
    /// The call is over.
    case ended
}
