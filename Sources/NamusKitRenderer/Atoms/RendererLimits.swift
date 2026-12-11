/// The bounds the renderer holds a running app to, beyond the ones NamusKitLanguage's `Limits` checked when the app
/// was loaded.
///
/// The language's limits bound what a definition can say; these bound what a person's taps and a feed's data can make
/// the renderer do at run time: how deep navigation grows, how many rows one list draws, how often a part that keeps
/// failing writes to the log. The ``standard`` values are a starting point to be tuned with measurements; tests pass
/// tighter ones.
public struct RendererLimits: Hashable, Sendable {
    /// The limits a renderer runs with unless an app chooses others.
    public static let standard = RendererLimits()

    /// The most screens one navigation stack holds. A push past it is refused and logged, so a loop of taps can't
    /// grow the stack without end.
    public var stackDepth = 32
    /// The most screens presented over one another. A presentation past it is refused and logged.
    public var presentationDepth = 4
    /// How deeply named action lists run each other at run time. The validator already refuses a cycle with no
    /// person's action in it; this bounds a chain a person keeps feeding, such as a retry that shows its alert again.
    public var runDepth = 8
    /// The most rows one `ForEach` draws. Rows past it are dropped and counted in the log, as duplicate keys are.
    public var rowsPerList = 10_000
    /// The most characters a person's words may hold once their arguments are placed. Longer words are refused, so
    /// content placed in a sentence can't grow it without end.
    public var wordsLength = 8_192
    /// How long the renderer waits before it writes the same line again for the same node of a screen, such as a
    /// fallback drawn or rows dropped, so a list of failing rows writes a line now and then, not one for every row it
    /// draws.
    public var repeatedLogInterval: Duration = .seconds(60)
    /// How often `env.now` moves on.
    public var clockTick: Duration = .seconds(60)

    /// The standard limits; change single bounds on a copy.
    public init() {}
}
