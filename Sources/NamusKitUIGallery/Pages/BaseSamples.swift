import NamusKitUI
import SwiftUI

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
    case badgeStill
    case chip
    case chipSelected
    case chipWithTone
    case chipWithCount
    case chipToggle
    case chipWithTokens
    case primaryButton
    case destructivePrimaryButton
    case secondaryButton
    case floatingButton
    case floatingButtonOverMedia
    case textButton
    case textButtonDestructive
    case textButtonDisabled
    case iconButtonBorderless
    case iconButtonPrimary
    case iconButtonSecondaryDestructive
    case iconButtonFloating
    case iconButtonFloatingDisabled
    case iconButtonOverMedia
    case iconButtonWithTokens
    case iconButtonBadge
    case iconButtonBadgeOverflow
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
    case autoplaysWhenVisible
    case haptic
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
    private static let cart = "Cart"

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
        case .badgeStill:
            // A part of an app whose counts change often keeps its badges still.
            Badge(count: 3).badgeTransition(.none)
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
        case .chipWithTokens:
            // One part of an app draws its chips its own way, over the theme's look.
            Chip(Self.design, systemImage: "paintbrush", isSelected: true)
                .componentTokens(\.chip, ChipTokens(shape: .roundedRectangle, selectedTone: .success))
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
        case .textButton:
            Button { } label: { Text(verbatim: "See all") }
                .buttonStyle(TextButtonStyle())
        case .textButtonDestructive:
            Button(role: .destructive) { } label: { Text(verbatim: "Remove") }
                .buttonStyle(TextButtonStyle())
        case .textButtonDisabled:
            // Nothing to clear yet.
            Button { } label: { Text(verbatim: "Clear all") }
                .buttonStyle(TextButtonStyle())
                .disabled(true)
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
        case .iconButtonWithTokens:
            IconButton(Self.add, systemImage: "plus", style: .secondary) { }
                .componentTokens(\.iconButton, IconButtonTokens(diameters: [.regular: 40], shape: .roundedRectangle))
        case .iconButtonBadge:
            IconButton(Self.cart, systemImage: "cart", style: .floating, badge: 3) { }
        case .iconButtonBadgeOverflow:
            IconButton(Self.cart, systemImage: "cart", badge: 250) { }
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
        case .autoplaysWhenVisible:
            Text(verbatim: "Plays by itself while it shows")
                .autoplaysWhenVisible(.constant(false))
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
