/// What became of a link the app was asked to open.
public enum LinkOutcome: Sendable, Equatable {
    /// The route's handler opened it.
    case opened(Route)
    /// The app is still starting: the route opens once start-up ends, unless a later link replaces it.
    case deferred(Route)
    /// The link was refused, for the reason given; nothing opened.
    case rejected(AppError)
}
