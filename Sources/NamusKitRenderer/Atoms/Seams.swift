import Foundation
import NamusKitLanguage

// The seams the renderer draws through. An app passes implementations in `RendererConfiguration`. NamusKitRenderer
// ships `BundleStringTable` and `InMemoryStringTable` for words and `InMemoryDataSources` for data; the app supplies
// the loader that reaches its network or its kits' records, and its in-app link opener, such as NamusKitApp's
// `AppModel`.

/// Where the values of screens' data sources come from: the network, a kit's on-device records or bundled content.
///
/// The renderer asks for each source a screen names while the app shows, stops listening while it doesn't, and stops
/// for good when the screen goes. A loader rebuilds every value from the source's declared type before handing it over
/// (NamusKitLanguage's `ContentDecoder` does that for content from the network), so a value never carries a field
/// nothing declared.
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
