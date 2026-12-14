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
    /// The most time one run takes on the app's clock, counted across every list it runs as ``actionsPerRun`` counts
    /// its actions, less the time it waits on the person, who is never hurried: a permission's prompt, the share sheet,
    /// a link's question and a capability that states no timeout. Each wait for work outside the app ends by then at
    /// the latest, whatever its own time limit, and the run ends, logged, at the step where its time is spent, so a run
    /// of many waits can't keep its node busy for hours.
    public var timePerRun: Duration = .seconds(600)
    /// How long a capability may run before the renderer gives up on it as failed, so a call that never returns can't
    /// keep its node's next tap waiting: the standard time, for every capability whose registration states no timeout
    /// of its own. A capability that runs one call at a time still holds its slot until the call really ends.
    /// `api.send` to an endpoint that declares its own `timeout` waits that long instead.
    public var capabilityTimeout: Duration = .seconds(60)
    /// How long a source's reload or load of more, and the fetch of the app's remote settings, may take before the
    /// renderer gives up on it as failed. A source or settings read from an endpoint that declares its own `timeout`
    /// waits that long instead.
    public var loadTimeout: Duration = .seconds(60)
    /// The shortest time between two fetches of the app's remote settings, whatever their `refresh` says. The validator
    /// refuses a `refresh` of no time; this holds a short one, such as a second or a minute, to a pace a backend can
    /// take from every device the app runs on.
    public var minimumSettingsRefresh: Duration = .seconds(15 * 60)
    /// How long a source waits after what its arguments read last changed before it asks again, so typing into a search
    /// field asks once the person pauses, not once a keystroke.
    public var sourceArgumentsDelay: Duration = .milliseconds(300)
    /// The most rows one `ForEach` draws. Rows past it are dropped and counted in the log, as duplicate keys are.
    public var rowsPerList = 10_000
    /// The most characters a person's words may hold once their arguments are placed. Longer words are refused, so
    /// content placed in a sentence can't grow it without end.
    public var wordsLength = 8_192
    /// The widest field and the most digits after the point a format in the app's words may ask for, such as the
    /// `12` of `%12d`. A format asking for more is refused before anything is placed, and so is one asking for more
    /// than ``wordsLength``, however high this is set.
    public var formatWidth = 64
    /// How long a write to app state declared `persist` waits before it's saved: the first write starts the wait, and
    /// every write within it is saved with it, so kept state is saved at most once per this time, however fast a person
    /// types. The renderer saves what's waiting at once when the app stops showing.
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

    /// How long a call to `capability` may run: the timeout its registration states, ``capabilityTimeout`` when it
    /// takes the standard one, and nil when it has none.
    func timeout(for capability: Capability) -> Duration? {
        switch capability.timeout {
        case .standard: capabilityTimeout
        case .after(let limit): limit
        case .never: nil
        }
    }

    /// How long a request to the endpoint `name` of `app` may take: the endpoint's own `timeout` when it declares one,
    /// or else `fallback`.
    func timeout(forEndpoint name: QualifiedName, in app: ValidatedApp, otherwise fallback: Duration) -> Duration {
        app.endpoint(named: name)?.timeout ?? fallback
    }
}
