/// How tall a sheet stands: the heights a ``SheetTemplate`` offers, in the order the app gives them, the first the one
/// it opens at. People drag the sheet between them.
///
/// At accessibility text sizes a sheet offers the large height alone, so large words have the room.
public enum SheetDetent: Hashable, Sendable, CaseIterable {
    /// About half the screen, so what's under the sheet stays in sight.
    case medium
    /// Nearly the whole screen.
    case large
    /// As tall as the sheet's content and its title and bar, up to the large height: for content shorter than half
    /// the screen, such as a few choices.
    case fitted
}
