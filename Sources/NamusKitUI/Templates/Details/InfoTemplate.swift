import NamusKitCore
import SwiftUI

/// A page about one person, group or place: who or what it is, what people can do with it, then the rest in grouped
/// sections, such as a contact's or a group's info.
///
/// The app passes the title and its sections, as SwiftUI `Section`s with their headers and footers; the template draws
/// the header at the top, centred, then the actions, then each section's rows together on the theme's card surface
/// with a line between them, and the destructive actions last, in a card of their own. It draws the phase the app
/// gives: placeholders while loading, the app's empty and failure content, and while offline what it last had under a
/// bar that says so. Each other part is a slot the app fills or leaves out:
///
/// - `photo`: a large picture above the title, such as an ``Avatar`` at its extra large size.
/// - `identifier`: a line people can copy under the subtitle, such as a ``CopyableText`` of a user name or a number.
/// - `actions`: a row of tiles for what people do most, such as message, call and video. They share one row, and
///   wrap to two at accessibility text sizes.
/// - `destructive`: buttons with the destructive role, such as block and report, after everything else.
/// - `empty` and `failure`: the app's content for nothing to show and for a failure, usually an ``EmptyState``.
///
/// ```swift
/// InfoTemplate(contact.name, subtitle: Text(contact.status)) {
///     Section("Media, links and docs") { MediaStrip(contact.media) }
///     Section {
///         Toggle("Mute", isOn: $contact.isMuted)
///         NavigationLink("Disappearing messages") { TimerPicker(contact) }
///     }
/// } photo: {
///     Avatar(contact.name, image: contact.photo, size: .extraLarge)
/// } identifier: {
///     CopyableText(contact.handle)
/// } actions: {
///     ActionTile("Message", systemImage: "message") { open(contact) }
///     ActionTile("Call", systemImage: "phone") { call(contact) }
/// } destructive: {
///     Button("Block", role: .destructive) { block(contact) }
///     Button("Report", role: .destructive) { report(contact) }
/// }
/// ```
///
/// A button or link in a section is drawn as its row: its label at the row's full width, taking taps all over, in the
/// accent, or the danger tone for a destructive one, with the theme's focus ring. The navigation bar's title is the
/// template's title, shown only once the header's title has scrolled away, so the title shows once. Given `refresh`,
/// people pull to refresh.
///
/// VoiceOver reads the template as a container: the title first, as a heading, then the subtitle, the identifier, the
/// actions, each section's header as a heading, its rows and footer, then the destructive actions. The photo is left
/// out where the title names it. The template writes to the log under "ui.info-template": at notice when it appears
/// and goes, as its phase changes, and the first time each section comes into view, by its position; at warning when
/// it shows the failure content; and at info for a pull to refresh. Never the title or the sections' words.
///
/// Don't use it for a thing people buy or read about, which takes a ``DetailTemplate``, or for settings, which take a
/// ``SettingsTemplate``.
///
/// - Made of: the template frame, a scroll view of the header, a grid of the actions and the grouped sections on the
///   theme's card surface with a ``Separator`` between rows, ``SkeletonBlock``s while loading, a ``Banner`` in the bar
///   style while offline, and the theme's background surface.
/// - Used by: an app's contact, group, channel and place info pages.
public struct InfoTemplate<
    Sections: View, Photo: View, Identifier: View, Actions: View, Destructive: View, Empty: View, Failure: View
>: View {
    private let title: Text
    private let subtitle: Text?
    private let phase: ContentPhase
    private let refresh: (@MainActor () async -> Void)?
    private let sections: Sections
    private let photo: Photo
    private let identifier: Identifier
    private let actions: Actions
    private let destructive: Destructive
    private let empty: Empty
    private let failure: Failure

    @State private var seenSections: Set<Int> = []
    @State private var isTitleInView = true

    /// Creates an info page titled by a localized string from the app's main bundle.
    public init(
        _ titleKey: LocalizedStringKey,
        subtitle: Text? = nil,
        phase: ContentPhase = .loaded,
        refresh: (@MainActor () async -> Void)? = nil,
        @ViewBuilder sections: () -> Sections,
        @ViewBuilder photo: () -> Photo = { EmptyView() },
        @ViewBuilder identifier: () -> Identifier = { EmptyView() },
        @ViewBuilder actions: () -> Actions = { EmptyView() },
        @ViewBuilder destructive: () -> Destructive = { EmptyView() },
        @ViewBuilder empty: () -> Empty = { EmptyView() },
        @ViewBuilder failure: () -> Failure = { EmptyView() }
    ) {
        self.init(
            Text(titleKey), subtitle: subtitle, phase: phase, refresh: refresh, sections: sections, photo: photo,
            identifier: identifier, actions: actions, destructive: destructive, empty: empty, failure: failure
        )
    }

    /// Creates an info page titled by a localized string resource, such as one from a package's own bundle.
    @_disfavoredOverload
    public init(
        _ titleResource: LocalizedStringResource,
        subtitle: Text? = nil,
        phase: ContentPhase = .loaded,
        refresh: (@MainActor () async -> Void)? = nil,
        @ViewBuilder sections: () -> Sections,
        @ViewBuilder photo: () -> Photo = { EmptyView() },
        @ViewBuilder identifier: () -> Identifier = { EmptyView() },
        @ViewBuilder actions: () -> Actions = { EmptyView() },
        @ViewBuilder destructive: () -> Destructive = { EmptyView() },
        @ViewBuilder empty: () -> Empty = { EmptyView() },
        @ViewBuilder failure: () -> Failure = { EmptyView() }
    ) {
        self.init(
            Text(titleResource), subtitle: subtitle, phase: phase, refresh: refresh, sections: sections, photo: photo,
            identifier: identifier, actions: actions, destructive: destructive, empty: empty, failure: failure
        )
    }

    /// Creates an info page titled by a string shown as it is, such as a person's name.
    @_disfavoredOverload
    public init<Title: StringProtocol>(
        _ title: Title,
        subtitle: Text? = nil,
        phase: ContentPhase = .loaded,
        refresh: (@MainActor () async -> Void)? = nil,
        @ViewBuilder sections: () -> Sections,
        @ViewBuilder photo: () -> Photo = { EmptyView() },
        @ViewBuilder identifier: () -> Identifier = { EmptyView() },
        @ViewBuilder actions: () -> Actions = { EmptyView() },
        @ViewBuilder destructive: () -> Destructive = { EmptyView() },
        @ViewBuilder empty: () -> Empty = { EmptyView() },
        @ViewBuilder failure: () -> Failure = { EmptyView() }
    ) {
        self.init(
            Text(title), subtitle: subtitle, phase: phase, refresh: refresh, sections: sections, photo: photo,
            identifier: identifier, actions: actions, destructive: destructive, empty: empty, failure: failure
        )
    }

    /// Creates an info page titled by a `Text` you have formatted.
    ///
    /// - Parameters:
    ///   - title: Who or what the page is about, such as a person's or a group's name: the header's title, and the
    ///     navigation bar's once the header has scrolled away.
    ///   - subtitle: A line under the title, such as a status or how many members; none by default.
    ///   - phase: What the content is doing: loaded by default.
    ///   - refresh: What a pull to refresh runs; nil for no pull to refresh. Give it, or nil, for the screen's life:
    ///     to pause it, wait inside it.
    ///   - sections: The sections, as `Section`s with their headers and footers.
    ///   - photo: A large picture above the title. None by default.
    ///   - identifier: A line people can copy, under the subtitle. None by default.
    ///   - actions: Tiles for what people do most, in one row. None by default.
    ///   - destructive: Buttons with the destructive role, after everything else. None by default.
    ///   - empty: What shows when there's nothing to show. Nothing by default.
    ///   - failure: What shows when the content failed to load. Nothing by default.
    public init(
        _ title: Text,
        subtitle: Text? = nil,
        phase: ContentPhase = .loaded,
        refresh: (@MainActor () async -> Void)? = nil,
        @ViewBuilder sections: () -> Sections,
        @ViewBuilder photo: () -> Photo = { EmptyView() },
        @ViewBuilder identifier: () -> Identifier = { EmptyView() },
        @ViewBuilder actions: () -> Actions = { EmptyView() },
        @ViewBuilder destructive: () -> Destructive = { EmptyView() },
        @ViewBuilder empty: () -> Empty = { EmptyView() },
        @ViewBuilder failure: () -> Failure = { EmptyView() }
    ) {
        self.title = title
        self.subtitle = subtitle
        self.phase = phase
        self.refresh = refresh
        self.sections = sections()
        self.photo = photo()
        self.identifier = identifier()
        self.actions = actions()
        self.destructive = destructive()
        self.empty = empty()
        self.failure = failure()
    }

    @Environment(\.resolvedTheme) private var theme
    @EnvironmentLog private var log

    /// The info page.
    public var body: some View {
        TemplateFrame(
            InfoTemplateEvents.self,
            phase: phase,
            refresh: refresh
        ) { arrangement in
            ScrollView {
                VStack(alignment: .leading, spacing: theme.spacing.large) {
                    InfoTemplateHeader(title: title, subtitle: subtitle, isTitleInView: $isTitleInView) {
                        photo
                    } identifier: {
                        identifier
                    }
                    if Actions.self != EmptyView.self {
                        InfoTemplateActions(actions: actions)
                    }
                    Group(sections: sections) { configurations in
                        TemplateSectionList(
                            sections: configurations,
                            style: .grouped,
                            report: TemplateSectionReport(sectionVisibility: sectionVisibility)
                        )
                    }
                    TemplateGroupedRows(content: destructive)
                }
                .padding(.horizontal, arrangement.readableInset(in: arrangement.width))
                .padding(.vertical, theme.spacing.large)
            }
        } placeholder: { arrangement in
            InfoTemplatePlaceholder()
                .padding(.horizontal, arrangement.readableInset(in: arrangement.width))
                .padding(.vertical, theme.spacing.large)
        } empty: {
            empty
        } failure: {
            failure
        } top: { _ in
            EmptyView()
        } bottom: {
            EmptyView()
        }
        .navigationTitle(title)
        .toolbarTitleDisplayMode(.inline)
        .toolbar(removing: InfoTemplateLook.barTitleRemoved(phase: phase, isTitleInView: isTitleInView) ? .title : nil)
    }

    /// Writes the section at `index` the first time it comes into view.
    private func sectionVisibility(_ index: Int, isVisible: Bool) {
        guard TemplateSectionsLook.firstSighting(index, isVisible: isVisible, seen: &seenSections) else { return }
        InfoTemplateEvents(log: log).sectionVisible(index: index)
    }
}

/// The page's header: the photo, the title as a heading, the subtitle and the identifier, centred one under another.
/// It tells the page whether the title is in view, so the navigation bar shows it only once it isn't.
private struct InfoTemplateHeader<Photo: View, Identifier: View>: View {
    let title: Text
    let subtitle: Text?
    @Binding var isTitleInView: Bool
    @ViewBuilder let photo: Photo
    @ViewBuilder let identifier: Identifier

    @Environment(\.resolvedTheme) private var theme

    var body: some View {
        VStack(spacing: theme.spacing.small) {
            photo
                .environment(\.avatarsNamedAround, true)
            title
                .textRole(.title)
                .viewAccessibility(InfoTemplateLook.title)
                .onScrollVisibilityChange { isVisible in
                    isTitleInView = isVisible
                }
            if let subtitle {
                subtitle
                    .textRole(.secondary)
            }
            identifier
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
    }
}

/// The action tiles: a grid that keeps them in one row, or in two at accessibility text sizes.
private struct InfoTemplateActions<Actions: View>: View {
    let actions: Actions

    @Environment(\.resolvedTheme) private var theme

    var body: some View {
        Group(subviews: actions) { tiles in
            let columns = InfoTemplateLook.actionColumns(count: tiles.count, stacksContent: theme.stacksContent)
            LazyVGrid(
                columns: Array(
                    repeating: GridItem(.flexible(), spacing: theme.spacing.small, alignment: .top),
                    count: columns
                ),
                spacing: theme.spacing.small
            ) {
                ForEach(tiles) { tile in
                    tile
                }
            }
        }
    }
}

/// What stands for an info page while it loads: a circle where the photo goes, a line for the title, then the
/// sections' cards of rows.
private struct InfoTemplatePlaceholder: View {
    @Environment(\.resolvedTheme) private var theme
    @TextScale(relativeTo: .body) private var textScale

    var body: some View {
        let diameter = Avatar.Size.extraLarge.diameter(density: theme.density, textScale: textScale)
        VStack(spacing: theme.spacing.large) {
            VStack(spacing: theme.spacing.small) {
                SkeletonBlock(.circle, width: diameter, height: diameter)
                HStack(spacing: 0) {
                    Spacer(minLength: 0)
                        .frame(maxWidth: .infinity)
                    SkeletonBlock()
                        .frame(maxWidth: .infinity)
                    Spacer(minLength: 0)
                        .frame(maxWidth: .infinity)
                }
            }
            TemplateSectionsPlaceholder(style: .grouped)
        }
    }
}

/// An info page's rules: what VoiceOver reads of its title, how many columns its action tiles take, and when the
/// navigation bar leaves its title out. Pure value code: it writes nothing to the log.
enum InfoTemplateLook {
    /// The header's title: a heading, the first on the page.
    static let title = ViewAccessibility(traits: .isHeader)

    /// How many columns `count` action tiles take: one each in a single row, or, where the theme stacks content at
    /// accessibility text sizes, half as many, rounded up, so they wrap to two rows. Never fewer than one.
    static func actionColumns(count: Int, stacksContent: Bool) -> Int {
        let count = max(count, 1)
        return stacksContent ? (count + 1) / 2 : count
    }

    /// Whether the navigation bar leaves its title out: while the header shows the title itself, which is while the
    /// page shows its content in `phase` and the header's title is in view.
    static func barTitleRemoved(phase: ContentPhase, isTitleInView: Bool) -> Bool {
        isTitleInView && [.loaded, .offline].contains(phase.kind)
    }
}

/// What an info template writes to the log, under "ui.info-template": the entries every template writes, and each
/// section the first time it comes into view, by its position from 0.
struct InfoTemplateEvents: TemplateEvents {
    /// The category its entries carry.
    static let category = "ui.info-template"

    let log: Log

    /// Events written to `log`, under the info template's category.
    init(log: Log) {
        self.log = log.component(Self.category)
    }

    /// The section at `index`, from 0, came into view for the first time.
    func sectionVisible(index: Int) {
        log.notice("sectionVisible index=\(index)")
    }
}
