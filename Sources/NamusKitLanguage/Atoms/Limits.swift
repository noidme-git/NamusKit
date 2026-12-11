/// The bounds every project is held to, one table shared by the tools that check a project and the apps that run
/// one, so what passes on the Mac passes on the phone.
///
/// The ``standard`` values are a starting point to be tuned with measurements. The kit's tests hold every bound at its
/// value and one past it, and fail when a bound is added without such a case. Tighter limits suit tests; looser ones
/// are an app's choice, and its risk. The grammar, like the published JSON Schema, states the standard values of the
/// bounds it can: an app's tighter limits are checked again after it, looser ones don't loosen it.
public struct Limits: Hashable, Sendable {
    /// The limits a project is held to unless an app chooses others.
    public static let standard = Limits()

    /// The most bytes one file holds: 512 KB.
    public var fileBytes = 512 * 1024
    /// The most bytes all of a project's files hold together: 4 MB.
    public var projectBytes = 4 * 1024 * 1024
    /// The most files a project has.
    public var files = 500
    /// How deeply arrays and objects nest in one file. Wire's parser allows 128; definitions are held tighter.
    public var jsonDepth = 48
    /// The most nodes in one screen, counted after fragments are inserted.
    public var nodesPerScreen = 2_000
    /// The most nodes in the whole app.
    public var nodesPerApp = 50_000
    /// The most children one container has; longer lists come from `ForEach`.
    public var children = 200
    /// How deeply fragments insert fragments.
    public var fragmentDepth = 8
    /// The most characters in one formula.
    public var formulaLength = 512
    /// The most syntax nodes in one formula.
    public var formulaNodes = 128
    /// How deeply one formula nests.
    public var formulaDepth = 16
    /// The most steps one evaluation takes. A step is a syntax node evaluated, every time a list function's
    /// predicate or term is, an element `contains` or `take` visits or copies, a list element or record field an
    /// equality compares, or 64 Unicode scalars of text a text function walks, so the budget bounds what a formula
    /// costs, nested lists included.
    public var formulaSteps = 10_000
    /// The most characters in a literal string in a definition. The grammar holds every project to the standard
    /// value.
    public var literalLength = 4_096
    /// The most state keys in one screen.
    public var screenState = 64
    /// The most state keys in the app.
    public var appState = 128
    /// The most characters a string in state holds unless its declaration says otherwise. The validator holds the
    /// text a definition writes into state to it, and the app what it sets at run time.
    public var stateStringLength = 4_096
    /// The most characters a string in state may be declared to hold. The grammar holds every project to the
    /// standard value.
    public var declaredStringLength = 65_536
    /// The most actions in one list.
    public var actionsPerList = 32
    /// How deeply actions nest through `then`, `catch` and `finally`.
    public var actionDepth = 4
    /// The most screens.
    public var screens = 300
    /// The most backends.
    public var backends = 16
    /// The most endpoints, across every data file.
    public var endpoints = 256
    /// The most image hosts.
    public var imageHosts = 16
    /// The most links.
    public var links = 64
    /// The most deep links.
    public var deepLinks = 64
    /// The most bytes a response holds unless its endpoint declares more: 1 MB.
    public var responseBytes = 1024 * 1024
    /// The most bytes an endpoint may declare: 8 MB.
    public var declaredResponseBytes = 8 * 1024 * 1024
    /// The most items one page of a source holds.
    public var itemsPerPage = 10_000
    /// The most bytes a remote settings payload holds: 64 KB.
    public var remoteSettingsBytes = 64 * 1024
    /// The most keys a remote settings payload holds.
    public var remoteSettingsKeys = 256
    /// The longest a remote settings payload may stay valid, from the time it's checked to its expiry: 30 days. A
    /// payload signed to expire later is refused, so one that leaks is good for a bounded time by a true clock. A
    /// clock set back can make an expired payload valid again; only the last sequence the app keeps refuses that
    /// (see ``SettingsVerifier``).
    public var remoteSettingsLifetime: Duration = .seconds(30 * 24 * 60 * 60)
    /// The most characters in a string of content.
    public var contentStringLength = 4_096
    /// The most bytes the project's String Catalog holds: 2 MB, for every language's words.
    public var stringCatalogBytes = 2 * 1024 * 1024
    /// The most characters in an identifier from content, such as a product's or a message's.
    public var contentIdentifierLength = 128

    /// The standard limits; change single bounds on a copy.
    public init() {}
}
