/// Where a ``LiveProgressTemplate`` is drawn: the lock screen, or one of the Dynamic Island's forms.
public enum LiveProgressLayout: Sendable, Hashable, CaseIterable {
    /// The lock screen and its banner: the brand and the title, the steps, and the arrival.
    case lockScreen
    /// The expanded island, as its bottom region: the brand and the title, the steps, and the arrival.
    case expanded
    /// The compact island's leading side: the step it's at.
    case compactLeading
    /// The compact island's trailing side: the arrival.
    case compactTrailing
    /// The minimal island, beside another activity: the step it's at.
    case minimal
}
