import NamusKitCore
import SwiftUI

/// A screen of an app's categories: the top ones in a rail at the leading edge, the chosen one's pane beside it, and
/// the app's search pinned above both.
///
/// ```swift
/// @SceneStorage("browse.category") private var categoryID = "fruit"
///
/// CategoryBrowserTemplate(
///     items: categories,
///     selection: $categoryID,
///     phase: aisle.phase,
///     failure: Text("This aisle didn't load."),
///     onRetry: { aisle.reload() }
/// ) { category in
///     Label(category.name, systemImage: category.symbol)
/// } pane: { category in
///     CategoryPane(category)
/// } search: {
///     SearchField("Search for products", text: $query) { showResults(for: query) }
/// }
/// ```
///
/// The screen is a full-screen ``RailSplit``: the app passes its categories in the order they show, the chosen one,
/// an entry for each and the chosen one's pane, such as banners, ``CategoryTile``s and ``Shelf``s, which scrolls on its
/// own. The pane's phase is the chosen category's: placeholders stand in the pane while it loads, one category at a
/// time; the app's `empty` or `failure` line stands there where it's empty or failed, with Try Again where the app
/// gives `onRetry`; the rail stays through all of them. Which category is chosen is the app's `selection`, so the
/// screen comes back to it as people return, and across launches where the app keeps it in scene storage. Offline,
/// the frame's offline bar sits over the screen, and the pane keeps what the app last had. The app's `search`, such as
/// a ``SearchField``, is pinned at the top on the theme's bar surface. At
/// accessibility text sizes the rail gives way to a row of chips over the pane, as the rail split's does. The screen
/// is drawn on the theme's background surface, at the theme's margins.
///
/// - States: a category chosen; its pane loading, loaded, empty or failed; offline.
/// - Interactions: search; choose a category; scroll the rail or the pane; Try Again.
///
/// VoiceOver reads the search first, then the rail, each category with its place, "3 of 12", the chosen one
/// selected, then the pane; once a choice shows a pane that's loading, empty or failed, VoiceOver moves to it, as the
/// ``RailSplit`` says. The rail sits at the leading edge, so on the right in right-to-left languages. The template
/// writes to the log under "ui.category-browser-template": at notice as it appears and goes, loaded or offline. Its
/// rail split writes each choice, by its place, a failed pane and Try Again, under "ui.rail-split"; never a category's
/// words or identifier.
///
/// Don't use it for a few categories that filter one list, which is a ``ChipGroup`` above a ``GridTemplate``, or for
/// a category's own page of products, which is a ``GridTemplate``.
///
/// - Made of: the template screen, the app's search on its bar, a ``RailSplit`` of the categories and the chosen
///   one's pane, the frame's offline bar, and the theme's background surface.
/// - Used by: an app's category and department browsers.
public struct CategoryBrowserTemplate<Item: Identifiable, Entry: View, Pane: View, Search: View>: View {
    private let items: [Item]
    private let selection: Binding<Item.ID>
    private let phase: ContentPhase
    private let empty: Text?
    private let failure: Text?
    private let onRetry: (@MainActor () -> Void)?
    private let entry: (Item) -> Entry
    private let pane: (Item) -> Pane
    private let search: Search

    /// Creates a category browser.
    ///
    /// - Parameters:
    ///   - items: The categories, in the order they show in the rail.
    ///   - selection: The chosen category's identifier, which a choice in the rail changes.
    ///   - phase: Where the chosen category's pane stands, offline included: loaded by default.
    ///   - empty: The line shown in the pane when it's empty; nil, the default, shows nothing there.
    ///   - failure: The line shown in the pane when it failed to load; nil, the default, shows nothing there.
    ///   - onRetry: Loads the pane again; with it and `failure`, the failure line has Try Again.
    ///   - entry: A category's words in the rail, such as a `Label` with a symbol.
    ///   - pane: What the chosen category holds, such as banners, tiles and shelves.
    ///   - search: The app's search, pinned above the rail and the pane; none by default.
    public init(
        items: [Item],
        selection: Binding<Item.ID>,
        phase: ContentPhase = .loaded,
        empty: Text? = nil,
        failure: Text? = nil,
        onRetry: (@MainActor () -> Void)? = nil,
        @ViewBuilder entry: @escaping (Item) -> Entry,
        @ViewBuilder pane: @escaping (Item) -> Pane,
        @ViewBuilder search: () -> Search = { EmptyView() }
    ) {
        self.items = items
        self.selection = selection
        self.phase = phase
        self.empty = empty
        self.failure = failure
        self.onRetry = onRetry
        self.entry = entry
        self.pane = pane
        self.search = search()
    }

    @Environment(\.resolvedTheme) private var theme

    /// The category browser.
    public var body: some View {
        TemplateScreen(
            CategoryBrowserTemplateEvents.self,
            loggedPhase: CategoryBrowserTemplateLook.screenPhase(phase)
        ) { arrangement in
            RailSplit(
                items: items,
                selection: selection,
                phase: phase,
                empty: empty,
                failure: failure,
                onRetry: onRetry,
                entry: entry,
                pane: pane
            )
            .padding(.horizontal, arrangement.margin)
            .padding(.top, theme.spacing.small)
        } top: { _ in
            search
        } bars: {
            if case .offline(let lastUpdated) = phase {
                TemplateOfflineBar(lastUpdated: lastUpdated)
            }
        }
    }
}

/// A category browser's rules. Pure value code: it writes nothing to the log.
enum CategoryBrowserTemplateLook {
    /// The phase the screen writes for the chosen pane's `phase`: offline as it is, and loaded otherwise, since the
    /// rail stays whatever the pane does, and the rail split writes a pane that failed.
    static func screenPhase(_ phase: ContentPhase) -> ContentPhase {
        if case .offline = phase {
            return phase
        }
        return .loaded
    }
}

/// What a category browser writes to the log, under "ui.category-browser-template": the entries every template
/// writes, as it appears and goes, loaded or offline. Its rail split writes the choices and a failed pane.
struct CategoryBrowserTemplateEvents: TemplateEvents {
    /// The category its entries carry.
    static let category = "ui.category-browser-template"

    let log: Log

    /// Events written to `log`, under the category browser's category.
    init(log: Log) {
        self.log = log.component(Self.category)
    }
}

#Preview("Category browser") {
    struct Aisle: Identifiable {
        let id: String
        let symbol: String
    }
    let aisles = [
        Aisle(id: "Fruit", symbol: "carrot"),
        Aisle(id: "Dairy", symbol: "drop"),
        Aisle(id: "Bakery", symbol: "birthday.cake")
    ]
    return ThemesPreview {
        CategoryBrowserTemplate(items: aisles, selection: .constant("Fruit")) { aisle in
            Label(aisle.id, systemImage: aisle.symbol)
        } pane: { aisle in
            VStack(alignment: .leading) {
                SectionHeader(Text(verbatim: aisle.id))
                Text(verbatim: "Apples")
                Text(verbatim: "Bananas")
            }
        } search: {
            SearchField(String("Search"), text: .constant(""))
        }
        .frame(width: 390, height: 600)
    }
}
