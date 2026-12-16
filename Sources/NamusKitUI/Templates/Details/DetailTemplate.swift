import NamusKitCore
import SwiftUI

/// A screen about one thing: a product, a profile, an order.
///
/// The app passes its sections, as SwiftUI `Section`s with their headers; the template lays them out in one scrolling
/// column at the readable width, with the app's media above them on a narrow screen and in a column beside them on a
/// wide one, and draws the phase the app gives: placeholders while loading, the app's empty and failure content, and
/// while offline what it last had under a bar that says so. Each other part is a slot the app fills or leaves out:
///
/// - `media`: photos or a gallery, edge to edge above the rest on a narrow screen or at accessibility text sizes, and
///   in a leading column on a wide one.
/// - `header`: the title and what matters most, such as a price and a rating, or a name and what's verified.
/// - `bar`: a pinned bar at the bottom, which draws its own surface, as an ``ActionBar`` does: add to cart, or send a
///   request.
/// - `menu`: a menu in the toolbar, such as share, report and block.
/// - `empty` and `failure`: the app's content for nothing to show and for a failure, usually an ``EmptyState``.
///
/// ```swift
/// DetailTemplate(phase: product.phase) {
///     Section("Details") { ForEach(product.facts) { fact in FactRow(fact) } }
///     Section("Delivery") { AddressCard(address) }
/// } media: {
///     ProductGallery(product.images)
/// } header: {
///     PriceLabel(product.price)
/// } bar: {
///     ActionBar(primary: BarAction("Add to cart") { cart.add(product) })
/// }
/// ```
///
/// Given `refresh`, people pull to refresh; give it, or nil, for the screen's life. VoiceOver reads the template as a
/// container: on a wide screen the media's column, then the rest; each section's header as a heading, so the rotor
/// moves from section to section, where the header is one part, such as a `Text`. Give a header with an action as a
/// ``SectionHeader``, whose title alone is read as the heading. The template writes to the log under
/// "ui.detail-template": at notice when it appears and goes, as its phase changes, and the first time any of each
/// section comes into view, by its position; at warning when it shows the failure content; and at info for a pull to
/// refresh. It never writes the sections' words.
///
/// - Made of: the template frame, a scroll view of the app's media, header and sections, ``SkeletonBlock``s while
///   loading, a ``Banner`` in the bar style while offline, and the theme's background and bar surfaces.
/// - Used by: an app's product, profile and order screens.
public struct DetailTemplate<
    Sections: View, Media: View, Header: View, Bar: View, MenuContent: View, Empty: View, Failure: View
>: View {
    private let phase: ContentPhase
    private let refresh: (@MainActor () async -> Void)?
    private let sections: Sections
    private let media: Media
    private let header: Header
    private let bar: Bar
    private let menu: MenuContent
    private let empty: Empty
    private let failure: Failure

    @State private var seenSections: Set<Int> = []

    /// Creates a detail screen.
    ///
    /// - Parameters:
    ///   - phase: What the content is doing: loaded by default.
    ///   - refresh: What a pull to refresh runs; nil for no pull to refresh. Give it, or nil, for the screen's life:
    ///     to pause it, wait inside it.
    ///   - sections: The sections, as `Section`s with their headers.
    ///   - media: Photos or a gallery: above the rest, or beside it on a wide screen. None by default.
    ///   - header: The title and what matters most, above the sections. None by default.
    ///   - bar: A pinned bar at the bottom, which draws its own surface, as an ``ActionBar`` does. None by default.
    ///   - menu: A menu in the toolbar. None by default.
    ///   - empty: What shows when there's nothing to show. Nothing by default.
    ///   - failure: What shows when the content failed to load. Nothing by default.
    public init(
        phase: ContentPhase = .loaded,
        refresh: (@MainActor () async -> Void)? = nil,
        @ViewBuilder sections: () -> Sections,
        @ViewBuilder media: () -> Media = { EmptyView() },
        @ViewBuilder header: () -> Header = { EmptyView() },
        @ViewBuilder bar: () -> Bar = { EmptyView() },
        @ViewBuilder menu: () -> MenuContent = { EmptyView() },
        @ViewBuilder empty: () -> Empty = { EmptyView() },
        @ViewBuilder failure: () -> Failure = { EmptyView() }
    ) {
        self.phase = phase
        self.refresh = refresh
        self.sections = sections()
        self.media = media()
        self.header = header()
        self.bar = bar()
        self.menu = menu()
        self.empty = empty()
        self.failure = failure()
    }

    @Environment(\.resolvedTheme) private var theme

    /// The detail screen.
    public var body: some View {
        TemplateFrame(DetailTemplateEvents.self, phase: phase, refresh: refresh) { arrangement in
            TemplateColumns(arrangement, sideEdge: .leading) { column in
                ScrollView {
                    VStack(alignment: .leading, spacing: theme.spacing.large) {
                        if !column.isBesideSideColumn {
                            media
                        }
                        header
                            .padding(column.insets)
                        DetailTemplateSections(sections: sections, insets: column.insets, seen: $seenSections)
                    }
                    .padding(.bottom, theme.spacing.large)
                }
            } side: {
                media
            }
        } placeholder: { arrangement in
            DetailTemplatePlaceholder(arrangement: arrangement, media: media)
        } empty: {
            empty
        } failure: {
            failure
        } top: { _ in
            EmptyView()
        } bottom: {
            bar
        }
        .toolbar {
            if MenuContent.self != EmptyView.self {
                ToolbarItem(placement: .primaryAction) {
                    menu
                }
            }
        }
    }
}

/// The app's sections, one under another at the readable width, each header of one part a heading; each written once
/// as it first comes into view.
private struct DetailTemplateSections<Sections: View>: View {
    let sections: Sections
    let insets: EdgeInsets
    @Binding var seen: Set<Int>

    @Environment(\.resolvedTheme) private var theme
    @EnvironmentLog private var log

    var body: some View {
        Group(sections: sections) { configurations in
            ForEach(Array(configurations.enumerated()), id: \.element.id) { index, section in
                VStack(alignment: .leading, spacing: theme.spacing.small) {
                    TemplateSectionHeading(header: section.header)
                    section.content
                    section.footer
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(insets)
                .onScrollVisibilityChange(threshold: TemplateSectionsLook.visibleShare) { isVisible in
                    DetailTemplateLook.section(
                        index,
                        isVisible: isVisible,
                        seen: &seen,
                        events: DetailTemplateEvents(log: log)
                    )
                }
            }
        }
    }
}

/// What stands for a detail screen while it loads: where the app gives media, a block for it, above the rest or
/// beside it; then lines of blocks for the header and the first section.
private struct DetailTemplatePlaceholder<Media: View>: View {
    let arrangement: TemplateArrangement
    let media: Media

    @Environment(\.resolvedTheme) private var theme

    var body: some View {
        TemplateColumns(arrangement, sideEdge: .leading) { column in
            VStack(alignment: .leading, spacing: theme.spacing.large) {
                if !column.isBesideSideColumn {
                    TemplateSlot(media) { _ in
                        SkeletonBlock(.rectangle, height: DetailTemplateLook.mediaHeight(arrangement.width))
                    }
                }
                VStack(alignment: .leading, spacing: theme.spacing.small) {
                    ForEach(0..<DetailTemplateLook.placeholderLines, id: \.self) { _ in
                        SkeletonBlock()
                    }
                    HStack(spacing: 0) {
                        SkeletonBlock()
                        Spacer(minLength: 0)
                            .frame(maxWidth: .infinity)
                    }
                }
                .padding(column.insets)
            }
        } side: {
            TemplateSlot(media) { _ in
                SkeletonBlock(height: DetailTemplateLook.mediaHeight(arrangement.sideColumnWidth))
            }
        }
    }
}

/// A detail screen's rules: what a section coming into view writes, and the placeholders' shape. Which headers read as
/// headings, and how much of a section counts as in view, are the shared sections' (`TemplateSectionsLook`).
enum DetailTemplateLook {
    /// How many full lines of blocks stand for the header and the first section while they load.
    static let placeholderLines = 3

    /// The height of the media's placeholder `width` points wide: three quarters of its width, as a photo taken in
    /// landscape.
    static func mediaHeight(_ width: CGFloat) -> CGFloat {
        max(width, 0) * 3 / 4
    }

    /// What the section at `index` coming into or out of view does: the first time it comes into view, it's added to
    /// `seen` and written to `events`; after that, and going out of view, nothing.
    static func section(_ index: Int, isVisible: Bool, seen: inout Set<Int>, events: DetailTemplateEvents) {
        guard isVisible, seen.insert(index).inserted else { return }
        events.sectionVisible(index: index)
    }
}

/// What a detail template writes to the log, under "ui.detail-template": the entries every template writes, and each
/// section the first time it comes into view, by its position from 0.
struct DetailTemplateEvents: TemplateEvents {
    /// The category its entries carry.
    static let category = "ui.detail-template"

    let log: Log

    /// Events written to `log`, under the detail template's category.
    init(log: Log) {
        self.log = log.component(Self.category)
    }

    /// The section at `index`, from 0, came into view for the first time.
    func sectionVisible(index: Int) {
        log.notice("sectionVisible index=\(index)")
    }
}

#Preview("Detail template") {
    ThemesPreview {
        ForEach([390, 1_180], id: \.self) { width in
            DetailTemplate {
                Section {
                    Text(verbatim: "Ships in 2 days")
                } header: {
                    Text(verbatim: "Delivery")
                }
                Section {
                    Text(verbatim: "Linen, washed")
                } header: {
                    SectionHeader(Text(verbatim: "Details"), actionTitle: Text(verbatim: "See all")) {}
                }
            } media: {
                Color.clear
                    .frame(height: 240)
                    .surface(.card)
            } header: {
                Text(verbatim: "Linen shirt")
            }
            .frame(width: CGFloat(width), height: 640)
        }
    }
}
