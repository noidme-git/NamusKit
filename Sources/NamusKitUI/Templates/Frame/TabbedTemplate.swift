import NamusKitCore
import SwiftUI

/// A screen of panes people switch between with a row of tabs pinned under a header: a store's items, categories and
/// reviews, a profile's posts and photos, a sale's deals by kind.
///
/// The app passes its tabs, their titles and a pane for each; the template pins a ``TabStrip`` of the tabs under the
/// app's header, at the margins on the theme's bar surface, and draws the chosen tab's pane under them in a scroll
/// view, so a pane is the app's rows, cards or grid as they are, never a scroll view of its own. Each pane opens where
/// people left it: switch to reviews and back, and the items are where they were. Each other part is a slot the app
/// fills or leaves out:
///
/// - `header`: what the panes belong to, such as a store's own card, over the tabs. Mark it with
///   ``SwiftUI/View/foldsOnScroll()`` to let it fold away while people scroll down a pane, leaving the tabs pinned. At
///   accessibility text sizes, where a large header would take the screen, it scrolls with the pane instead.
/// - `bar`: a pinned bar at the bottom, which draws its own surface, as an ``ActionBar`` does.
///
/// ```swift
/// TabbedTemplate(selection: $section, tabs: StoreSection.allCases) { section in
///     Text(section.title)
/// } pane: { section in
///     switch section {
///     case .items: LazyVGrid(columns: columns) { ForEach(store.items) { ProductCard($0) } }
///     case .categories: LazyVStack { ForEach(store.categories) { CategoryRow($0) } }
///     case .reviews: LazyVStack { ForEach(store.reviews) { ReviewRow($0) } }
///     }
/// } header: {
///     StoreCard(store)
///         .foldsOnScroll()
/// }
/// ```
///
/// VoiceOver reads the template as a container: the header, the tabs as the tab strip reads them, each a button
/// named by its title, then the chosen pane as a group named by its tab's title, and the bar. As the chosen tab
/// changes, VoiceOver moves to the new pane, which reads its title before its first item.
///
/// The template writes to the log under "ui.tabbed-template": at notice when it appears and goes, and at debug its
/// header folding and coming back. The tabs write each choice a person makes under "ui.tab-strip", with the tab's
/// place. Never a tab's title or what a pane shows.
///
/// Don't use it for an app's main sections, which are the system's tab bar, or for a filter over one list of
/// results, which is a ``TabStrip`` or ``ChipGroup`` in a ``GridTemplate``'s or ``ListTemplate``'s filters.
///
/// - Made of: the template screen, a ``TabStrip`` pinned under the header on the theme's bar surface, and the chosen
///   pane in a scroll view that keeps each pane's place.
/// - Used by: an app's store, profile and sale screens.
public struct TabbedTemplate<Item: Hashable, Pane: View, Header: View, Bar: View>: View {
    private let selection: Binding<Item>
    private let tabs: [Item]
    private let style: TabStrip<Item>.Style
    private let counts: [Item: Int]
    private let title: (Item) -> Text
    private let pane: (Item) -> Pane
    private let header: Header
    private let bar: Bar

    /// Creates a tabbed screen.
    ///
    /// - Parameters:
    ///   - selection: The chosen tab, one of `tabs`, whose pane shows.
    ///   - tabs: The tabs, in order, each once.
    ///   - style: How the tabs are drawn: the theme's chips by default.
    ///   - counts: The tabs' counts, each shown after its tab's title, such as how many reviews; none by default.
    ///   - title: A tab's title, which also names its pane to VoiceOver.
    ///   - pane: A tab's pane: its rows, cards or grid, which the template scrolls.
    ///   - header: What the panes belong to, over the tabs. None by default.
    ///   - bar: A pinned bar at the bottom, which draws its own surface, as an ``ActionBar`` does. None by default.
    public init(
        selection: Binding<Item>,
        tabs: [Item],
        style: TabStrip<Item>.Style = .chips,
        counts: [Item: Int] = [:],
        title: @escaping (Item) -> Text,
        @ViewBuilder pane: @escaping (Item) -> Pane,
        @ViewBuilder header: () -> Header = { EmptyView() },
        @ViewBuilder bar: () -> Bar = { EmptyView() }
    ) {
        self.selection = selection
        self.tabs = tabs
        self.style = style
        self.counts = counts
        self.title = title
        self.pane = pane
        self.header = header()
        self.bar = bar()
    }

    /// The tabbed screen.
    public var body: some View {
        TemplateScreen(TabbedTemplateEvents.self) { arrangement in
            TemplatePanes(
                arrangement: arrangement,
                chosen: selection.wrappedValue,
                title: title,
                lead: arrangement.pinsTopBar ? nil : header,
                pane: pane
            )
        } top: { arrangement in
            if arrangement.pinsTopBar {
                header
            }
            TabStrip(selection: selection, tabs: tabs, style: style, counts: counts, title: title)
        } bottom: {
            bar
        }
    }
}

/// A tabbed screen's rules: how its chosen pane reads. How it lays out and where it scrolls are the screen's and the
/// panes'.
enum TabbedTemplateLook {
    /// The chosen pane: a group, its parts read as they are, named by its tab's `title`.
    static func pane(titled title: Text) -> ViewAccessibility {
        ViewAccessibility(element: .container, label: .words(.given(title)))
    }
}

/// What a tabbed template writes to the log, under "ui.tabbed-template": the entries every template writes, and its
/// header folding and coming back where the app marks it to.
struct TabbedTemplateEvents: TemplateEvents {
    /// The category its entries carry.
    static let category = "ui.tabbed-template"

    let log: Log

    /// Events written to `log`, under the tabbed template's category.
    init(log: Log) {
        self.log = log.component(Self.category)
    }
}
