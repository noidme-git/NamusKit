import NamusKitLanguage

/// The bounds the renderer holds a running app to, beyond the ones NamusKitLanguage's `Limits` checked when the app
/// was loaded.
///
/// The language's limits bound what a definition can say; these bound what a person's taps and a feed's data can make
/// the renderer do at run time: how deep navigation grows, how many rows one list draws, how many actions one tap runs,
/// how long the renderer waits for work outside the app, how often a part that keeps failing writes to the log.
///
/// The ``standard`` values are a starting point to be tuned with measurements, and the loosest this version of the
/// renderer allows. An app, a host or a test may tighten any bound on a copy, as tests do to reach a bound with a small
/// case, but never loosen one: a count, a size or a time limit may go down and never up, and a pace, the least time
/// between two of something, may go up and never down. Loosening a bound stops the program, as a programming error, so
/// no app can loosen the bounds a phone relies on. The kit's tests hold every bound at its value and one step past it,
/// and fail when a bound is added without such a case.
///
/// A bound on the work a run or a list takes says what was measured: the most the example apps in
/// `docs/namus/examples` take of it, drawn on every screen with sample content and their action lists walked as a run
/// takes them, and what that leaves, as the baseline table in NamusKitRendererTesting's tests records it. The sample
/// content's lists are short, so a bound their rows make grow also says what one row more adds.
public struct RendererLimits: Hashable, Sendable {
    /// The loosest limits this version of the renderer allows, which it runs with unless an app tightens some.
    public static let standard = RendererLimits()

    /// The most screens one navigation stack holds. A push past it is refused and logged, so a loop of taps can't
    /// grow the stack without end.
    public var stackDepth = 32 {
        didSet { Self.hold(stackDepth, atMost: \.stackDepth) }
    }
    /// The most screens presented over one another. A presentation past it is refused and logged.
    public var presentationDepth = 4 {
        didSet { Self.hold(presentationDepth, atMost: \.presentationDepth) }
    }
    /// How deeply named action lists run each other at run time. The validator already refuses a cycle with no
    /// person's action in it; this bounds a chain a person keeps feeding, such as a retry that shows its alert again.
    ///
    /// Measured: the example apps take at most 1, which leaves 7.
    public var runDepth = 8 {
        didSet { Self.hold(runDepth, atMost: \.runDepth) }
    }
    /// The most actions one run takes, counted across every list it runs: its `then`, `catch` and `finally`, and the
    /// named lists it runs. The language bounds one list's length and the run depth bounds how deeply lists nest, but
    /// lists that each run many others could still multiply; the run ends, logged, when it has taken this many.
    ///
    /// Measured: the example apps take at most 6, which leaves 994.
    public var actionsPerRun = 1_000 {
        didSet { Self.hold(actionsPerRun, atMost: \.actionsPerRun) }
    }
    /// The most time one run takes on the app's clock, counted across every list it runs as ``actionsPerRun`` counts
    /// its actions, less the time it waits on the person, who is never hurried: a permission's prompt, the share sheet,
    /// a link's question and a capability that states no timeout. Each wait for work outside the app ends by then at
    /// the latest, whatever its own time limit, and the run ends, logged, at the step where its time is spent, so a run
    /// of many waits can't keep its node busy for hours. A time limit longer than this is one no wait in a run reaches,
    /// so the renderer notes each at warning as it starts the app.
    public var timePerRun: Duration = .seconds(600) {
        didSet { Self.hold(timePerRun, atMost: \.timePerRun) }
    }
    /// How long a capability may run before the renderer gives up on it as failed, so a call that never returns can't
    /// keep its node's next tap waiting: the standard time, for every capability whose registration states no timeout
    /// of its own. A capability that runs one call at a time still holds its slot until the call really ends.
    /// `api.send` to an endpoint that declares its own `timeout` waits that long instead.
    public var capabilityTimeout: Duration = .seconds(60) {
        didSet { Self.hold(capabilityTimeout, atMost: \.capabilityTimeout) }
    }
    /// How long a source's reload or load of more, and the fetch of the app's remote settings, may take before the
    /// renderer gives up on it as failed. A source or settings read from an endpoint that declares its own `timeout`
    /// waits that long instead.
    public var loadTimeout: Duration = .seconds(60) {
        didSet { Self.hold(loadTimeout, atMost: \.loadTimeout) }
    }
    /// The shortest time between two fetches of the app's remote settings, whatever their `refresh` says. The validator
    /// refuses a `refresh` of no time; this holds a short one, such as a second or a minute, to a pace a backend can
    /// take from every device the app runs on.
    public var minimumSettingsRefresh: Duration = .seconds(15 * 60) {
        didSet { Self.hold(minimumSettingsRefresh, atLeast: \.minimumSettingsRefresh) }
    }
    /// How long a source waits after what its arguments read last changed before it asks again, so typing into a search
    /// field asks once the person pauses, not once a keystroke.
    public var sourceArgumentsDelay: Duration = .milliseconds(300) {
        didSet { Self.hold(sourceArgumentsDelay, atLeast: \.sourceArgumentsDelay) }
    }
    /// The most rows one `ForEach` draws. Rows past it are dropped and counted in the log, as duplicate keys are.
    ///
    /// Measured: the example apps take at most 2, which leaves 9,998, with lists of at most 2 rows from the sample
    /// content; one row more adds at most 7 nodes and 29 formula steps to drawing its screen.
    public var rowsPerList = 10_000 {
        didSet { Self.hold(rowsPerList, atMost: \.rowsPerList) }
    }
    /// The most characters a person's words may hold once their arguments are placed. Longer words are refused, so
    /// content placed in a sentence can't grow it without end.
    public var wordsLength = 8_192 {
        didSet { Self.hold(wordsLength, atMost: \.wordsLength) }
    }
    /// The widest field and the most digits after the point a format in the app's words may ask for, such as the
    /// `12` of `%12d`. A format asking for more is refused before anything is placed, and so is one asking for more
    /// than ``wordsLength``, however high this is set.
    public var formatWidth = 64 {
        didSet { Self.hold(formatWidth, atMost: \.formatWidth) }
    }
    /// How long a write to app state declared `persist` waits before it's saved: the first write starts the wait, and
    /// every write within it is saved with it, so kept state is saved at most once per this time, however fast a person
    /// types. The renderer saves what's waiting at once when the app stops showing.
    public var keptStateDelay: Duration = .seconds(1) {
        didSet { Self.hold(keptStateDelay, atLeast: \.keptStateDelay) }
    }
    /// The most bytes app state declared `persist` may take when saved. A save past it is refused and logged, and what
    /// was kept before stays.
    public var keptStateBytes = 256 * 1024 {
        didSet { Self.hold(keptStateBytes, atMost: \.keptStateBytes) }
    }
    /// How long the renderer waits before it writes the same line again for the same node of a screen, such as a
    /// fallback drawn or rows dropped, so a list of failing rows writes a line now and then, not one for every row it
    /// draws.
    public var repeatedLogInterval: Duration = .seconds(60) {
        didSet { Self.hold(repeatedLogInterval, atLeast: \.repeatedLogInterval) }
    }
    /// How often `env.now` moves on.
    public var clockTick: Duration = .seconds(60) {
        didSet { Self.hold(clockTick, atLeast: \.clockTick) }
    }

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

    /// The time limits longer than ``timePerRun``, which no wait in a run reaches, since the run's end cuts the wait
    /// first, each by what it bounds and how long it is: ``capabilityTimeout`` and ``loadTimeout``, then the `timeout`
    /// of each of `app`'s endpoints, then that of each capability `app` declares that states one of its own, each in
    /// name order. A wait on the person has no time limit, and is never one of them.
    func timeLimitsLongerThanARun(in app: ValidatedApp) -> [(what: String, limit: Duration)] {
        var limits = [(what: "capabilityTimeout", limit: capabilityTimeout), (what: "loadTimeout", limit: loadTimeout)]
        for (namespace, file) in app.dataFiles.sorted(by: { $0.key < $1.key }) {
            for (member, endpoint) in file.endpoints.sorted(by: { $0.key < $1.key }) {
                guard let timeout = endpoint.timeout else { continue }
                limits.append((what: "The endpoint \(namespace).\(member)'s timeout", limit: timeout))
            }
        }
        for name in app.manifest.capabilities.sorted() {
            guard case .after(let timeout) = app.vocabulary.capabilities[name]?.timeout else { continue }
            limits.append((what: "The capability \(name)'s timeout", limit: timeout))
        }
        return limits.filter { $0.limit > timePerRun }
    }

    /// Stops the program when `value`, a count, a size or a time limit, is more than its standard `bound`.
    private static func hold<Bound: Comparable>(_ value: Bound, atMost bound: KeyPath<RendererLimits, Bound>) {
        let ceiling = standard[keyPath: bound]
        precondition(value <= ceiling, "\(bound) is at most \(ceiling): a bound can be tightened, never loosened")
    }

    /// Stops the program when `value`, a pace, is less than its standard `bound`.
    private static func hold<Bound: Comparable>(_ value: Bound, atLeast bound: KeyPath<RendererLimits, Bound>) {
        let floor = standard[keyPath: bound]
        precondition(value >= floor, "\(bound) is at least \(floor): a bound can be tightened, never loosened")
    }
}
