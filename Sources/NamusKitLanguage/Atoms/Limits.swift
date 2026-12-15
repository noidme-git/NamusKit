/// The bounds every project is held to, one table shared by the tools that check a project and the apps that run
/// one, so what passes on the Mac passes on the phone.
///
/// The ``standard`` values are this version of the language's ceilings, a starting point to be tuned with
/// measurements. An app, a tool or a test may lower any bound on a copy, as tests do to reach a bound with a small
/// case, but never raise one: setting a bound past its ceiling stops the program, as a programming error, so no build
/// can loosen the bounds a phone relies on. The kit's tests hold every bound at its value and one past it, and fail
/// when a bound is added without such a case. The grammar, like the published JSON Schema, states the standard values
/// of the bounds it can, and an app's lower ones are checked again after it.
///
/// A bound on the work a definition or a formula takes says what was measured: the most the example apps in
/// `docs/namus/examples` take of it, checked, and drawn on every screen with sample content, and what that leaves, as
/// the baseline table in NamusKitRendererTesting's tests records it. The sample content's lists are short, so a bound
/// their rows make grow also says what one row more adds.
public struct Limits: Hashable, Sendable {
    /// The limits a project is held to unless an app lowers some: the most each bound may be.
    public static let standard = Limits()

    /// The most bytes one file holds: 512 KB.
    public var fileBytes = 512 * 1024 {
        didSet { Self.hold(fileBytes, under: \.fileBytes) }
    }
    /// The most bytes all of a project's files hold together: 4 MB.
    public var projectBytes = 4 * 1024 * 1024 {
        didSet { Self.hold(projectBytes, under: \.projectBytes) }
    }
    /// The most files a project has.
    public var files = 500 {
        didSet { Self.hold(files, under: \.files) }
    }
    /// How deeply arrays and objects nest in one file. Wire's parser allows 128; definitions are held tighter.
    ///
    /// Measured: the example apps take at most 18, which leaves 30.
    public var jsonDepth = 48 {
        didSet { Self.hold(jsonDepth, under: \.jsonDepth) }
    }
    /// The most nodes in one screen, counted after fragments are inserted.
    ///
    /// Measured: the example apps take at most 20, which leaves 1,980.
    public var nodesPerScreen = 2_000 {
        didSet { Self.hold(nodesPerScreen, under: \.nodesPerScreen) }
    }
    /// The most nodes in the whole app.
    ///
    /// Measured: the example apps take at most 32, which leaves 49,968.
    public var nodesPerApp = 50_000 {
        didSet { Self.hold(nodesPerApp, under: \.nodesPerApp) }
    }
    /// The most children one container has; longer lists come from `ForEach`.
    ///
    /// Measured: the example apps take at most 8, which leaves 192.
    public var children = 200 {
        didSet { Self.hold(children, under: \.children) }
    }
    /// How deeply fragments insert fragments.
    ///
    /// Measured: the example apps take at most 0, which leaves 8.
    public var fragmentDepth = 8 {
        didSet { Self.hold(fragmentDepth, under: \.fragmentDepth) }
    }
    /// The most characters in one formula.
    public var formulaLength = 512 {
        didSet { Self.hold(formulaLength, under: \.formulaLength) }
    }
    /// The most syntax nodes in one formula.
    ///
    /// Measured: the example apps take at most 13, which leaves 115.
    public var formulaNodes = 128 {
        didSet { Self.hold(formulaNodes, under: \.formulaNodes) }
    }
    /// How deeply one formula nests.
    ///
    /// Measured: the example apps take at most 3, which leaves 13.
    public var formulaDepth = 16 {
        didSet { Self.hold(formulaDepth, under: \.formulaDepth) }
    }
    /// The most steps one evaluation takes. A step is a syntax node evaluated, every time a list function's
    /// predicate or term is, an element `contains` or `take` visits or copies, a list element or record field an
    /// equality compares, or 64 Unicode scalars of text a text function walks, so the budget bounds what a formula
    /// costs, nested lists included.
    ///
    /// Measured: the example apps take at most 12, which leaves 9,988, with lists of at most 2 rows from the sample
    /// content; one row more adds at most 5 steps to one evaluation.
    public var formulaSteps = 10_000 {
        didSet { Self.hold(formulaSteps, under: \.formulaSteps) }
    }
    /// The most characters in a literal string in a definition. The grammar holds every project to the standard
    /// value.
    public var literalLength = 4_096 {
        didSet { Self.hold(literalLength, under: \.literalLength) }
    }
    /// The most state keys in one screen.
    public var screenState = 64 {
        didSet { Self.hold(screenState, under: \.screenState) }
    }
    /// The most state keys in the app.
    public var appState = 128 {
        didSet { Self.hold(appState, under: \.appState) }
    }
    /// The most characters a string in state holds unless its declaration says otherwise. The validator holds the
    /// text a definition writes into state to it, and the app what it sets at run time.
    public var stateStringLength = 4_096 {
        didSet { Self.hold(stateStringLength, under: \.stateStringLength) }
    }
    /// The most characters a string in state may be declared to hold. The grammar holds every project to the
    /// standard value.
    public var declaredStringLength = 65_536 {
        didSet { Self.hold(declaredStringLength, under: \.declaredStringLength) }
    }
    /// The most actions in one list.
    ///
    /// Measured: the example apps take at most 2, which leaves 30.
    public var actionsPerList = 32 {
        didSet { Self.hold(actionsPerList, under: \.actionsPerList) }
    }
    /// How deeply actions nest through `then`, `catch` and `finally`.
    ///
    /// Measured: the example apps take at most 2, which leaves 2.
    public var actionDepth = 4 {
        didSet { Self.hold(actionDepth, under: \.actionDepth) }
    }
    /// The most screens.
    public var screens = 300 {
        didSet { Self.hold(screens, under: \.screens) }
    }
    /// The most backends.
    public var backends = 16 {
        didSet { Self.hold(backends, under: \.backends) }
    }
    /// The most endpoints, across every data file.
    public var endpoints = 256 {
        didSet { Self.hold(endpoints, under: \.endpoints) }
    }
    /// The most image hosts.
    public var imageHosts = 16 {
        didSet { Self.hold(imageHosts, under: \.imageHosts) }
    }
    /// The most links.
    public var links = 64 {
        didSet { Self.hold(links, under: \.links) }
    }
    /// The most deep links.
    public var deepLinks = 64 {
        didSet { Self.hold(deepLinks, under: \.deepLinks) }
    }
    /// The most bytes a response holds unless its endpoint declares more: 1 MB.
    public var responseBytes = 1024 * 1024 {
        didSet { Self.hold(responseBytes, under: \.responseBytes) }
    }
    /// The most bytes an endpoint may declare: 8 MB.
    public var declaredResponseBytes = 8 * 1024 * 1024 {
        didSet { Self.hold(declaredResponseBytes, under: \.declaredResponseBytes) }
    }
    /// The most items one page of a source holds.
    public var itemsPerPage = 10_000 {
        didSet { Self.hold(itemsPerPage, under: \.itemsPerPage) }
    }
    /// The most items a list gathered from pages holds, such as every page a paged source has loaded so far.
    public var itemsPerList = 10_000 {
        didSet { Self.hold(itemsPerList, under: \.itemsPerList) }
    }
    /// The most bytes a remote settings payload holds: 64 KB.
    public var remoteSettingsBytes = 64 * 1024 {
        didSet { Self.hold(remoteSettingsBytes, under: \.remoteSettingsBytes) }
    }
    /// The most keys a remote settings payload holds.
    public var remoteSettingsKeys = 256 {
        didSet { Self.hold(remoteSettingsKeys, under: \.remoteSettingsKeys) }
    }
    /// The longest a remote settings payload may stay valid, from the time it's checked to its expiry: 30 days. A
    /// payload signed to expire later is refused, so one that leaks is good for a bounded time by a true clock. A
    /// clock set back can make an expired payload valid again; only the last sequence the app keeps refuses that
    /// (see ``SettingsVerifier``).
    public var remoteSettingsLifetime: Duration = .seconds(30 * 24 * 60 * 60) {
        didSet { Self.hold(remoteSettingsLifetime, under: \.remoteSettingsLifetime) }
    }
    /// The most characters in a string of content.
    public var contentStringLength = 4_096 {
        didSet { Self.hold(contentStringLength, under: \.contentStringLength) }
    }
    /// The most bytes the project's String Catalog holds: 2 MB, for every language's words.
    public var stringCatalogBytes = 2 * 1024 * 1024 {
        didSet { Self.hold(stringCatalogBytes, under: \.stringCatalogBytes) }
    }
    /// The most characters in an identifier from content, such as a product's or a message's.
    public var contentIdentifierLength = 128 {
        didSet { Self.hold(contentIdentifierLength, under: \.contentIdentifierLength) }
    }

    /// The standard limits; lower single bounds on a copy.
    public init() {}

    /// Stops the program when `value`, just set on `bound`, is past the bound's ceiling, its standard value.
    private static func hold<Bound: Comparable>(_ value: Bound, under bound: KeyPath<Limits, Bound>) {
        let ceiling = standard[keyPath: bound]
        precondition(value <= ceiling, "\(bound) is at most \(ceiling): a limit can be lowered, never raised")
    }
}
