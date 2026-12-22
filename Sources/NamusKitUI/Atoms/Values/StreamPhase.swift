/// Where a stream stands, which a ``LiveStreamTemplate`` draws and writes to the log as it shows and as it changes.
public enum StreamPhase: Sendable, Hashable, CaseIterable {
    /// It hasn't started: people see what's coming and can ask to be reminded.
    case upcoming
    /// It's on now, with its chat and its pinned product.
    case live
    /// It's over, and plays back, with its chat as it was.
    case ended
}
