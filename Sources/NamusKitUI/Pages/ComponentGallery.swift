import NamusKitCore
import SwiftUI

/// Every public component of the kit, in the states worth seeing: what the previews show in each built-in theme, and
/// what the tests render in each. Each group of components lists its own samples, so every switch over a group names
/// each of its samples, and none can be added without being drawn and accounted for.
enum ComponentSample: Hashable, CaseIterable, Identifiable {
    /// A sample of the kit's base components: avatars, badges, chips, buttons, rows, banners, fields, surfaces, type,
    /// motion and haptics.
    case base(BaseSample)
    /// A sample of text, prices and counts.
    case text(TextSample)
    /// A sample of a mark, a placeholder or the card surface button.
    case mark(MarkSample)
    /// A sample of a control, a layout or an overlay: the scrim, concealed content, the flow, the slider's parts
    /// and its filled track, swatches, the symbol toggle, the gauges, a code's boxes, the rings and the checkbox
    /// toggle.
    case control(ControlSample)
    /// A sample of the shapes, marks and text a conversation shows.
    case conversation(ConversationSample)
    /// A sample of a gesture modifier: a swipe, a selectable row, a view that snaps to corners, a hold.
    case gesture(GestureSample)

    static var allCases: [ComponentSample] {
        BaseSample.allCases.map(Self.base) + TextSample.allCases.map(Self.text) + MarkSample.allCases.map(Self.mark)
            + ControlSample.allCases.map(Self.control) + ConversationSample.allCases.map(Self.conversation)
            + GestureSample.allCases.map(Self.gesture)
    }

    var id: Self {
        self
    }

    /// The sample's name, shown above it in the gallery.
    var name: String {
        switch self {
        case .base(let sample): sample.rawValue
        case .text(let sample): sample.rawValue
        case .mark(let sample): sample.rawValue
        case .control(let sample): sample.rawValue
        case .conversation(let sample): sample.rawValue
        case .gesture(let sample): sample.rawValue
        }
    }
}

/// The samples of the kit's base components.
enum BaseSample: String, CaseIterable {
    case avatar
    case avatarSymbol
    case avatarWithoutName
    case badgeCount
    case badgeOverflow
    case badgeLabel
    case badgeMuted
    case badgeDiscount
    case chip
    case chipSelected
    case chipWithTone
    case chipWithCount
    case chipToggle
    case primaryButton
    case destructivePrimaryButton
    case secondaryButton
    case floatingButton
    case floatingButtonOverMedia
    case iconButtonBorderless
    case iconButtonPrimary
    case iconButtonSecondaryDestructive
    case iconButtonFloating
    case iconButtonFloatingDisabled
    case iconButtonOverMedia
    case listRow
    case listRowPlain
    case banner
    case bannerPlain
    case emptyState
    case field
    case fieldFocused
    case fieldInvalid
    case surfaceBackground
    case surfaceCard
    case surfaceField
    case surfaceChip
    case surfaceBar
    case surfaceFloatingControl
    case surfaceSheet
    case surfaceMenu
    case surfaceOverlayOnMedia
    case surfaceInShape
    case textStyle
    case motion
    case haptic
}

/// One sample, drawn with the theme above it.
struct ComponentSampleView: View {
    let sample: ComponentSample

    var body: some View {
        switch sample {
        case .base(let sample): BaseSampleView(sample: sample)
        case .text(let sample): TextSampleView(sample: sample)
        case .mark(let sample): MarkSampleView(sample: sample)
        case .control(let sample): ControlSampleView(sample: sample)
        case .conversation(let sample): ConversationSampleView(sample: sample)
        case .gesture(let sample): GestureSampleView(sample: sample)
        }
    }
}

/// One of the base components' samples, drawn with the theme above it.
struct BaseSampleView: View {
    let sample: BaseSample

    @Environment(\.theme) private var theme

    // The samples' words are shown as they are, so they never reach the kit's String Catalog.
    private static let name = "Ada Lovelace"
    private static let team = "Design team"
    private static let design = "Design"
    private static let hiking = "Hiking"
    private static let reaction = "👍"
    private static let unread = "Unread"
    private static let new = "New"
    private static let share = "Share"
    private static let add = "Add"
    private static let delete = "Delete"
    private static let close = "Close"

    var body: some View {
        switch sample {
        case .avatar:
            Avatar(Self.name)
        case .avatarSymbol:
            Avatar(Self.team, systemImage: "person.3.fill", size: .large)
        case .avatarWithoutName:
            Avatar("", size: .small)
        case .badgeCount:
            Badge(count: 7)
        case .badgeOverflow:
            Badge(count: 1_000)
        case .badgeLabel:
            Badge(Self.new, tone: .success)
        case .badgeMuted:
            Badge(count: 3).badgeProminence(.decreased)
        case .badgeDiscount:
            Badge(discount: Decimal(string: "0.5"))
        case .chip:
            Chip(Self.design, systemImage: "paintbrush")
        case .chipSelected:
            Chip(Self.design, isSelected: true)
        case .chipWithTone:
            Chip(Self.hiking, systemImage: "person.2", tone: .accent)
        case .chipWithCount:
            Chip(Text(verbatim: Self.reaction), tone: .accent) {
                CountText(12)
            }
        case .chipToggle:
            Toggle(isOn: .constant(true)) { Text(verbatim: Self.unread) }
                .toggleStyle(.chip)
        case .primaryButton:
            Button { } label: { Text(verbatim: "Continue") }
                .buttonStyle(.primary)
        case .destructivePrimaryButton:
            Button(role: .destructive) { } label: { Text(verbatim: Self.delete) }
                .buttonStyle(.primary)
        case .secondaryButton:
            Button { } label: { Text(verbatim: "Later") }
                .buttonStyle(.secondary)
        case .floatingButton:
            Button { } label: { Text(verbatim: "Done") }
                .buttonStyle(.floating(tint: .accent))
        case .floatingButtonOverMedia:
            MediaBackdrop {
                Button { } label: { Text(verbatim: "Retake") }
                    .buttonStyle(.floating(over: .media))
            }
        case .iconButtonBorderless:
            IconButton(Self.share, systemImage: "square.and.arrow.up") { }
        case .iconButtonPrimary:
            IconButton(Self.add, systemImage: "plus", style: .primary) { }
        case .iconButtonSecondaryDestructive:
            IconButton(Self.delete, systemImage: "trash", style: .secondary, role: .destructive) { }
        case .iconButtonFloating:
            IconButton(Self.share, systemImage: "square.and.arrow.up", style: .floating) { }
        case .iconButtonFloatingDisabled:
            IconButton(Self.close, systemImage: "xmark", style: .floating(tint: .accent)) { }
                .disabled(true)
        case .iconButtonOverMedia:
            MediaBackdrop {
                IconButton(Self.delete, systemImage: "trash", style: .floating(over: .media), role: .destructive) { }
            }
        case .listRow:
            ListRow(Text(verbatim: Self.name), subtitle: Text(verbatim: "Online")) {
                Avatar(Self.name)
            } trailing: {
                Badge(count: 2)
            }
        case .listRowPlain:
            ListRow(Text(verbatim: "Wi-Fi"))
        case .banner:
            Banner(
                Text(verbatim: "You're offline"),
                message: Text(verbatim: "Messages send when you're back online."),
                systemImage: "wifi.slash",
                tone: .warning,
                isPresented: .constant(true)
            ) {
                Button { } label: { Text(verbatim: "Settings") }
            }
        case .bannerPlain:
            Banner(Text(verbatim: "Saved"), systemImage: "checkmark.circle", tone: .success)
        case .emptyState:
            EmptyState(
                Text(verbatim: "No Messages"),
                systemImage: "tray",
                description: Text(verbatim: "New messages appear here.")
            ) {
                Button { } label: { Text(verbatim: "Start") }
                    .buttonStyle(.primary)
            }
        case .field:
            TextField(text: .constant("")) { Text(verbatim: "Email") }
                .fieldSurface()
        case .fieldFocused:
            TextField(text: .constant("ada@example.com")) { Text(verbatim: "Email") }
                .fieldSurface(isFocused: true)
        case .fieldInvalid:
            TextField(text: .constant("ada@")) { Text(verbatim: "Email") }
                .fieldSurface(isInvalid: true)
        case .surfaceBackground:
            surfaceSample(.background)
        case .surfaceCard:
            surfaceSample(.card)
        case .surfaceField:
            surfaceSample(.field)
        case .surfaceChip:
            surfaceSample(.chip)
        case .surfaceBar:
            surfaceSample(.bar)
        case .surfaceFloatingControl:
            surfaceSample(.floatingControl)
        case .surfaceSheet:
            surfaceSample(.sheet)
        case .surfaceMenu:
            surfaceSample(.menu)
        case .surfaceOverlayOnMedia:
            MediaBackdrop {
                surfaceSample(.overlayOnMedia)
            }
        case .surfaceInShape:
            Image(systemName: "heart.fill")
                .padding(theme.spacing.medium)
                .surface(.floatingControl, in: Circle(), isSelected: true, isInteractive: true)
        case .textStyle:
            // Font only: the surface over the picture colours the words.
            MediaBackdrop {
                Text(verbatim: "Title")
                    .textStyle(.title)
                    .padding(theme.spacing.small)
                    .surface(.overlayOnMedia)
            }
        case .motion:
            Text(verbatim: "Moves")
                .motion(.emphasized, value: 1)
                .motionTransition(.move(edge: .bottom))
                .minimumHitArea()
        case .haptic:
            Text(verbatim: "Selected")
                .haptic(.selection, trigger: 1)
        }
    }

    /// The role's name on its surface.
    private func surfaceSample(_ role: SurfaceRole) -> some View {
        Text(verbatim: "\(role)")
            .padding(.horizontal, theme.spacing.large)
            .padding(.vertical, theme.spacing.medium)
            .surface(role)
    }
}

/// A stand-in for a photo behind controls over media: a gradient of the palette's fills.
struct MediaBackdrop<Content: View>: View {
    @ViewBuilder let content: Content

    @Environment(\.theme) private var theme

    var body: some View {
        content
            .padding(theme.spacing.large)
            .background(
                LinearGradient(
                    colors: [theme.palette.accent.fill, theme.palette.success.fill, theme.palette.warning.fill],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                ),
                in: SurfaceShape.roundedRectangle(radius: theme.corners.large)
            )
    }
}

/// Every sample in one column, on the surface the theme gives a screen's background.
struct ComponentGallery: View {
    @Environment(\.resolvedTheme) private var theme

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: theme.spacing.large) {
                ForEach(ComponentSample.allCases) { sample in
                    VStack(alignment: .leading, spacing: theme.spacing.xSmall) {
                        Text(verbatim: sample.name)
                            .textRole(.caption)
                        ComponentSampleView(sample: sample)
                    }
                }
            }
            .padding(theme.spacing.large)
        }
        .surface(.background)
        .logsShowing(GallerySummary(sampleCount: ComponentSample.allCases.count), as: GalleryEvents.self)
    }
}

/// What the log may say about the gallery: how many samples it shows.
struct GallerySummary: Equatable {
    /// The number of samples.
    let sampleCount: Int
}

/// What the gallery writes to the log, under "ui.gallery": when it shows, changes and goes.
struct GalleryEvents: ShowingEvents {
    private let log: Log

    /// The category its entries carry.
    static let category = "ui.gallery"

    /// Events written to `log`, under the gallery's category.
    init(log: Log) {
        self.log = log.component(Self.category)
    }

    /// The gallery appeared, showing `summary`'s samples.
    func appeared(_ summary: GallerySummary) {
        log.notice("appeared samples=\(summary.sampleCount)")
    }

    /// The samples the gallery shows changed.
    func changed(_ summary: GallerySummary) {
        log.notice("changed samples=\(summary.sampleCount)")
    }

    /// The gallery went.
    func disappeared() {
        log.notice("disappeared")
    }
}

/// The gallery in `theme`, light and dark side by side, writing every level of the kit's entries to the system log,
/// where Xcode's console shows them.
private struct ThemePreview: View {
    let theme: Theme

    @State private var log = Log(
        category: "ui",
        sink: SystemLogSink(subsystem: "NamusKitUI", privacy: .public),
        minimumLevel: .debug
    )

    var body: some View {
        HStack(spacing: 0) {
            ComponentGallery()
                .environment(\.colorScheme, .light)
            ComponentGallery()
                .environment(\.colorScheme, .dark)
        }
        .theme(theme)
        .log(log)
    }
}

#Preview("Glass") {
    ThemePreview(theme: .glass)
}

#Preview("Solid") {
    ThemePreview(theme: .solid)
}

#Preview("Elevated") {
    ThemePreview(theme: .elevated)
}

#Preview("Outlined") {
    ThemePreview(theme: .outlined)
}

#Preview("Immersive") {
    ThemePreview(theme: .immersive)
}

#Preview("High contrast") {
    ThemePreview(theme: .highContrast)
}
