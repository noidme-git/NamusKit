import NamusKitLanguage

/// The bounds the renderer holds a running app to, beyond the ones NamusKitLanguage's `Limits` checked when the app
/// was loaded.
///
/// The language's limits bound what a definition can say; these bound what a person's taps and a feed's data can make
/// the renderer do at run time: how deep navigation grows, how many rows one list draws, how many actions one tap runs,
/// how long the renderer waits for work outside the app, how often a part that keeps failing writes to the log. The
/// ``standard`` values are a starting point to be tuned with measurements; tests pass tighter ones.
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
    /// The most actions one run takes, counted across every list it runs: its `then`, `catch` and `finally`, and the
    /// named lists it runs. The language bounds one list's length and the run depth bounds how deeply lists nest, but
    /// lists that each run many others could still multiply; the run ends, logged, when it has taken this many.
    public var actionsPerRun = 1_000
    /// How long the renderer waits for a capability, or for a source to reload or load more, before it gives up on it
    /// as failed: so a call that never returns can't keep its node's next tap waiting, or hold a capability that runs
    /// one call at a time. A request to an endpoint that declares its own `timeout` waits that long instead.
    public var actionDeadline: Duration = .seconds(60)
    /// The deadlines of single capabilities, by name, in place of ``actionDeadline``: longer for one that waits on the
    /// person, such as a purchase whose system sheet they're reading, shorter for one that should be quick.
    public var capabilityDeadlines: [QualifiedName: Duration] = [:]
    /// How long a source waits after what its arguments read last changed before it asks again, so typing into a search
    /// field asks once the person pauses, not once a keystroke.
    public var sourceArgumentsDelay: Duration = .milliseconds(300)
    /// The most rows one `ForEach` draws. Rows past it are dropped and counted in the log, as duplicate keys are.
    public var rowsPerList = 10_000
    /// The most characters a person's words may hold once their arguments are placed. Longer words are refused, so
    /// content placed in a sentence can't grow it without end.
    public var wordsLength = 8_192
    /// The widest field and the most digits after the point a format in the app's words may ask for, such as the
    /// `12` of `%12d`. A format asking for more is refused before anything is placed.
    public var formatWidth = 64
    /// How long a write to app state declared `persist` waits before it's saved, so a run of writes, such as typing
    /// into a field, is saved once. The renderer saves what's waiting at once when the app stops showing.
    public var keptStateDelay: Duration = .seconds(1)
    /// The most bytes app state declared `persist` may take when saved. A save past it is refused and logged, and what
    /// was kept before stays.
    public var keptStateBytes = 256 * 1024
    /// How long the renderer waits before it writes the same line again for the same node of a screen, such as a
    /// fallback drawn or rows dropped, so a list of failing rows writes a line now and then, not one for every row it
    /// draws.
    public var repeatedLogInterval: Duration = .seconds(60)
    /// How often `env.now` moves on.
    public var clockTick: Duration = .seconds(60)

    /// The standard limits; change single bounds on a copy.
    public init() {}

    /// How long the renderer waits for the capability `name`: its own deadline if the limits give one, or else
    /// ``actionDeadline``.
    public func deadline(of name: QualifiedName) -> Duration {
        capabilityDeadlines[name] ?? actionDeadline
    }
}
