import Foundation
import NamusKitAPI
import NamusKitLanguage
import NamusKitUI

// The seams the renderer draws through. An app passes implementations in `RendererConfiguration`. NamusKitRenderer
// ships `BundleStringTable` and `InMemoryStringTable` for words and `InMemoryDataSources` for data; the app supplies
// the loader that reaches its network or its kits' records, its in-app link opener, such as NamusKitApp's
// `AppModel`, and the clients of its backends, its permissions and its share sheet.

/// Where the values of screens' data sources come from: the network, a kit's on-device records or bundled content.
///
/// The renderer asks for each source a screen names while the app shows, stops listening while it doesn't, and stops
/// for good when the screen goes; a source whose arguments read state is asked again, on a new stream, once they
/// change. A loader reads content from the network with NamusKitLanguage's `ContentDecoder`, as the request's
/// ``DataSourceRequest/valueType`` declares it, and the renderer checks every value it's handed again at its door,
/// network content or a kit's records alike: `ContentDecoder` rebuilds it from the declared type by every rule content
/// is held to, so it never carries a field nothing declared, and its text, numbers, moments, lengths of time, lists
/// and nesting stay within what content may hold. An item of a list that doesn't fit is dropped and the rest show, so
/// one bad item, such as a message holding a hidden control, can't empty a timeline; a value that doesn't fit as a
/// whole, or a list longer than it may be, fails the source, which keeps what it showed.
///
/// A live source reports as often as its data changes, and the renderer only ever needs the newest state: make its
/// stream with `bufferingPolicy: .bufferingNewest(1)`, so a burst never queues up behind a busy screen. When the
/// renderer stops listening it cancels its iteration, which ends the stream: free what it holds in the stream's
/// `onTermination`.
///
/// ```swift
/// let data = InMemoryDataSources(states: ["shop.products": .loaded(.list(products))])
/// ```
public protocol DataSourceLoader: Sendable {
    /// The states of `request`'s source, from its first on.
    ///
    /// Keep the stream open while the renderer listens, until it cancels: ``reload(_:)`` and ``loadMore(_:)`` report
    /// their new states through it, and a stream that has ended can't show them.
    func states(of request: DataSourceRequest) -> AsyncStream<DataSourceState>
    /// Loads the source again, as `data.reload` and a pull to refresh ask. Returns once the new state is reported
    /// through the open ``states(of:)`` stream.
    ///
    /// - Throws: What the reload failed with, which runs the action's `catch`.
    func reload(_ request: DataSourceRequest) async throws
    /// Loads the source's next page, as `data.loadMore` asks. Returns once the new state is reported through the open
    /// ``states(of:)`` stream.
    ///
    /// - Throws: What loading failed with, which runs the action's `catch`.
    func loadMore(_ request: DataSourceRequest) async throws
}

/// Where the app's words come from: the String Catalog its manifest names, as the app's build compiled it.
///
/// A definition names words only by key. The renderer asks the table for the key's format in a locale, places the
/// arguments itself, holding every format specifier to the type of the value it places, and shows the result as it
/// is, never as Markdown and never as a key.
public protocol StringTable: Sendable {
    /// The format of the words `key` names in the table `table` (the manifest's `strings.table`) in `locale`, such as
    /// `"Rated %1$@ from %2$lld ratings"`; nil when the table has no such key.
    func format(for key: StringKey, inTable table: String, locale: Locale) -> String?
}

/// Opens a link that leads to a place inside the app, as the manifest's links with an `inApp` destination do.
///
/// ``RouteLinkOpener`` is one, over NamusKitApp's `AppModel`: its route table checks the link and opens the route's
/// screen. A link whose destination is the browser doesn't go through here: the renderer asks the person first, then
/// hands it to the system.
public protocol InAppLinkOpener: Sendable {
    /// Opens `url` inside the app. Returns whether a route took it.
    @MainActor
    func open(_ url: URL) async -> Bool
}

/// Sends the requests a running app makes to its backends: `api.send`, and the fetch of its signed remote settings.
///
/// The renderer composes each request from an endpoint the app declared: its path and query through NamusKitLanguage,
/// each argument one segment or one value, and its body as canonical JSON of the declared keys, so nothing a
/// definition says can reach a URL or a header of its own. The client sends it under the backend's base URL the way
/// the app's Swift set the backend up: with the credential the manifest names attached, on its network route, and
/// paced by its write budget when the request writes. ``APIBackendClient`` is one, over NamusKitAPI's `APIClient`.
/// What comes back is untrusted: the renderer refuses a body longer than the request's `maximumResponseBytes`, and
/// reads the rest through NamusKitLanguage's `ContentDecoder`, or verifies it as signed settings, before anything uses
/// it. A client whose transport can stop reading at that size should, as ``APIBackendClient`` does, so a body that
/// large never fills memory; the renderer's refusal still holds a client that reads a whole body first.
///
/// Until an app gives one, `api.send` is refused as unavailable and settings keep their bundled defaults.
public protocol BackendClient: Sendable {
    /// Sends `request`, and returns the body of a successful response.
    ///
    /// Stop reading the body once it's longer than the request's `maximumResponseBytes`, and fail, where the
    /// transport can: the renderer refuses a longer body either way.
    ///
    /// - Throws: What the request failed with, which runs the action's `catch`.
    func send(_ request: BackendRequest) async throws -> Data
}

/// One request to one of the app's backends, composed from an endpoint it declared, to send under the backend's base
/// URL.
///
/// Its path and query hold the arguments as plain text, and NamusKitAPI's `RequestPath` keeps each path argument in
/// its own segment, so a client percent-encodes them once, as it sends the request: an argument such as `a/b` or
/// `%2F` arrives as the text it is, and can't add a segment or a parameter.
public struct BackendRequest: Hashable, Sendable {
    /// The endpoint, as `<data file>.<endpoint>`.
    public let endpoint: QualifiedName
    /// The backend, as the manifest names it: which client, credential, network route and write budget it goes with.
    public let backend: Identifier
    /// The method.
    public let method: HTTPMethod
    /// The path under the backend's base URL: the endpoint's fixed parts as its structure, each argument one segment.
    public let path: RequestPath
    /// The query, in the endpoint's order, names and values as plain text.
    public let query: [URLQueryItem]
    /// The body, canonical JSON of the endpoint's declared keys; nil when it declares none.
    public let body: Data?
    /// Whether the request writes, and so is paced by the backend's write budget.
    public let isWrite: Bool
    /// Whether sending it twice does no more than once, so a client may retry it.
    public let isIdempotent: Bool
    /// The most bytes the response's body may hold: the endpoint's own limit, or else the app's. The renderer refuses
    /// a longer body.
    public let maximumResponseBytes: Int
    /// How long one attempt may take, as the endpoint declares it; nil when it declares none, which leaves it to the
    /// client. The renderer stops waiting for the whole request at the same time, or at its own timeout when there's
    /// none.
    public let timeout: Duration?

    /// A request.
    public init(
        endpoint: QualifiedName,
        backend: Identifier,
        method: HTTPMethod,
        path: RequestPath,
        query: [URLQueryItem],
        body: Data?,
        isWrite: Bool,
        isIdempotent: Bool,
        maximumResponseBytes: Int,
        timeout: Duration? = nil
    ) {
        self.endpoint = endpoint
        self.backend = backend
        self.method = method
        self.path = path
        self.query = query
        self.body = body
        self.isWrite = isWrite
        self.isIdempotent = isIdempotent
        self.maximumResponseBytes = maximumResponseBytes
        self.timeout = timeout
    }
}

/// Reads and asks for the system permissions a running app needs, through the kits that own them: for
/// `permission.request`, and before a capability that declares a permission runs.
///
/// It speaks NamusKitUI's `PermissionStatus`, as every kit that asks for a permission does, and the renderer treats
/// `authorized` and `limited` as granted. The renderer asks only from a person's own action on a screen they can see;
/// from any other event it reads the status, and refuses the capability when it isn't granted. An app that already
/// has a source for each permission, such as NamusKitOnboardingUI's `PermissionSource`s, passes them through one
/// requester that picks the source by permission:
///
/// ```swift
/// struct Permissions: PermissionRequester {
///     let sources: [SystemPermission: any PermissionSource]
///
///     func status(of permission: SystemPermission) async -> PermissionStatus {
///         await sources[permission]?.status ?? .restricted
///     }
///
///     func request(_ permission: SystemPermission) async throws -> PermissionStatus {
///         try await sources[permission]?.request() ?? .restricted
///     }
/// }
/// ```
public protocol PermissionRequester: Sendable {
    /// The status of `permission` now, without asking the person.
    func status(of permission: SystemPermission) async -> PermissionStatus
    /// Shows the system's prompt for `permission` when the system can still ask, and returns the status once the
    /// person answers, or at once when they answered before.
    ///
    /// - Throws: An error of the framework behind the permission when the system couldn't ask, which fails the action.
    func request(_ permission: SystemPermission) async throws -> PermissionStatus
}

/// Offers words or a link to the system share sheet, as `share.show` asks.
public protocol SharePresenter: Sendable {
    /// Shows the share sheet for `item`, and returns whether the person shared it.
    @MainActor
    func share(_ item: ShareItem) async -> Bool
}

/// What `share.show` offers the share sheet, resolved: the words or the link, ready for the person to share.
public enum ShareItem: Hashable, Sendable {
    /// Words, formatted in the app's locale.
    case text(String)
    /// A link the manifest declares, with its arguments placed.
    case link(URL)
}
