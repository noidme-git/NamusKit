import NamusKitCore
import SwiftUI

/// The menu over the screen: the screen dimmed, the held view drawn again where it was, moved or shrunk to fit, the
/// reactions over it and the actions under it, each placed by the view's item and lined up with it.
///
/// Every part is laid out from the start, so the preview's place is known before it lifts: the reactions and the
/// actions show once it has lifted, or at once where motion is reduced or VoiceOver or Switch Control runs.
struct PreviewMenuLayer<Preview: View>: View {
    /// Where the held view and its item are on the screen.
    let held: PreviewMenuLook.Held
    /// Whether the layer covers the screen the view is on, so the view is drawn where it is; else in the middle.
    let placesOverItem: Bool
    /// The actions, in the app's order.
    let actions: [MenuAction]
    /// The quick reactions, where the menu offers them.
    let reactions: PreviewMenuReactions?
    /// Closes the menu, with what runs once it has gone, if anything.
    let close: (_ afterwards: (@MainActor () -> Void)?) -> Void
    /// The held view, drawn again.
    @ViewBuilder let preview: Preview

    @Environment(\.resolvedTheme) private var theme
    @Environment(\.layoutDirection) private var layoutDirection
    @EnvironmentLog private var log
    @AssistiveTechnologyRunning private var isAssistiveTechnologyRunning
    /// Whether the view has lifted off the screen.
    @State private var isLifted = false
    /// Whether the reactions and the actions show.
    @State private var showsMenu = false
    @State private var reactionsSize = CGSize.zero
    @State private var actionsSize = CGSize.zero

    var body: some View {
        let events = PreviewMenuEvents(log: log)
        let gap = theme.spacing.small
        GeometryReader { proxy in
            let room = proxy.frame(in: .global)
            let start = PreviewMenuLook.start(held, in: room, placesOverItem: placesOverItem)
            let placement = PreviewMenuLook.placement(
                item: start.item,
                in: room,
                above: reactions == nil ? 0 : reactionsSize.height + gap,
                below: actions.isEmpty ? 0 : actionsSize.height + gap
            )
            ZStack(alignment: .topLeading) {
                Color.black
                    .opacity(isLifted || showsMenu ? theme.opacities.backdropDimming : 0)
                    .ignoresSafeArea()
                    .contentShape(.rect)
                    .onTapGesture {
                        dismiss(.outside, events: events)
                    }
                    .viewAccessibility(PreviewMenuLook.backdropAccessibility) { (_: PreviewMenuLook.Close) in
                        dismiss(.outside, events: events)
                    }
                previewCopy(start, placement: placement, in: room)
                if let reactions {
                    let centre = PreviewMenuLook.reactionsCentre(
                        size: reactionsSize,
                        placement: placement,
                        gap: gap,
                        in: room
                    )
                    shown(reactionRow(reactions, events: events))
                        .position(centre)
                }
                if !actions.isEmpty {
                    let centre = PreviewMenuLook.actionsCentre(
                        size: actionsSize,
                        placement: placement,
                        gap: gap,
                        in: room
                    )
                    shown(actionList(events: events))
                        .position(centre)
                }
            }
            // Placed by the screen's left-to-right frames; each part keeps the reading direction inside it.
            .environment(\.layoutDirection, .leftToRight)
        }
        .viewAccessibility(PreviewMenuLook.accessibility) { (_: PreviewMenuLook.Close) in
            dismiss(.escape, events: events)
        }
        .onKeyPress(.escape) {
            dismiss(.escape, events: events)
            return .handled
        }
        .onAppear {
            events.shown()
            open()
        }
    }

    /// Lifts the view, then shows the menu; where motion is reduced nothing lifts, and the menu fades in at once, as it
    /// does while VoiceOver or Switch Control runs, so they read it from the start.
    private func open() {
        let opening = PreviewMenuLook.opening(
            reducesMotion: theme.settings.reducesMotion,
            isAssistiveTechnologyRunning: isAssistiveTechnologyRunning
        )
        if opening.lifts {
            withAnimation(theme.motion.animation(.emphasized)) {
                isLifted = true
            } completion: {
                withAnimation(theme.motion.animation(.quick)) {
                    showsMenu = true
                }
            }
        }
        if !opening.menuWaitsForLift {
            withAnimation(theme.motion.animation(.quick)) {
                showsMenu = true
            }
        }
    }

    /// The held view drawn again at the size of `start`'s view, its item at the item's frame until it lifts, then at
    /// the placement's, which it takes at once where motion is reduced; it grows and shrinks around its item.
    private func previewCopy(
        _ start: PreviewMenuLook.Held,
        placement: PreviewMenuLook.Placement,
        in room: CGRect
    ) -> some View {
        let reducesMotion = theme.settings.reducesMotion
        let item = isLifted || reducesMotion ? placement.preview : start.item
        let scale = isLifted || reducesMotion ? placement.scale : 1
        let shadow = isLifted ? theme.elevation.shadow(level: PreviewMenuLook.liftElevation) : nil
        let centre = PreviewMenuLook.copyCentre(start, itemAt: item, in: room)
        return preview
            .environment(\.layoutDirection, layoutDirection)
            .frame(width: start.view.width, height: start.view.height)
            .scaleEffect(
                scale * PreviewMenuLook.lift(isLifted: isLifted, reducesMotion: reducesMotion),
                anchor: PreviewMenuLook.scaleAnchor(start)
            )
            .compositingGroup()
            .shadow(color: shadow?.color ?? .clear, radius: shadow?.radius ?? 0, y: shadow?.yOffset ?? 0)
            .allowsHitTesting(false)
            .viewAccessibility(PreviewMenuLook.previewAccessibility)
            .position(centre)
    }

    /// `part` as the menu shows it: laid out from the start, so its size is known, but seen, touched and read only once
    /// the menu shows.
    private func shown(_ part: some View) -> some View {
        part
            .opacity(showsMenu ? 1 : 0)
            .allowsHitTesting(showsMenu)
            .viewAccessibility(PreviewMenuLook.partAccessibility(isShown: showsMenu))
    }

    /// The quick reactions, a reaction chosen or "+" closing the menu.
    private func reactionRow(_ reactions: PreviewMenuReactions, events: PreviewMenuEvents) -> some View {
        let selection = PreviewMenuLook.reactionSelection(reactions.selection) {
            dismiss(.reaction, events: events)
        }
        return ReactionPicker(reactions.choices, selection: selection) {
            dismiss(.reaction, events: events, afterwards: reactions.onMore)
        }
        .environment(\.layoutDirection, layoutDirection)
        .fixedSize()
        .onGeometryChange(for: CGSize.self) { $0.size } action: { reactionsSize = $0 }
    }

    /// The actions as a menu draws its items, one under another with the kit's separators between, on the theme's
    /// menu surface.
    private func actionList(events: PreviewMenuEvents) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(actions) { action in
                if action.id != actions.first?.id {
                    Separator()
                }
                MenuActionButton(item: action) {
                    choose(action.id, events: events)
                }
                .buttonStyle(PreviewMenuActionStyle())
                .viewAccessibility(MenuActionButton.accessibility(action)) { (id: MenuAction.ID) in
                    choose(id, events: events)
                }
            }
        }
        .environment(\.layoutDirection, layoutDirection)
        .fixedSize()
        .clipShape(theme.corners.shape(for: .menu))
        .surface(.menu)
        .onGeometryChange(for: CGSize.self) { $0.size } action: { actionsSize = $0 }
    }

    /// Writes the choice of the action `id`, then closes the menu, the action to run once it has gone; nothing where
    /// the actions no longer hold it.
    private func choose(_ id: MenuAction.ID, events: PreviewMenuEvents) {
        if let chosen = PreviewMenuLook.choose(id, in: actions, events: events) {
            dismiss(.action, events: events, afterwards: chosen.perform)
        }
    }

    /// Closes the menu for `reason`, written first, with `afterwards` to run once it has gone.
    private func dismiss(
        _ reason: PreviewMenuLook.DismissReason,
        events: PreviewMenuEvents,
        afterwards: (@MainActor () -> Void)? = nil
    ) {
        events.dismissed(reason)
        close(afterwards)
    }
}

/// A preview menu's action, drawn as a menu draws its items: its words in the body look, with its symbol on the
/// trailing side, in the main text colour, a destructive one in danger; it takes taps across the menu's width, dims
/// as it's pressed without settling, and shows the theme's focus ring.
private struct PreviewMenuActionStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        PreviewMenuActionChrome(configuration: configuration)
    }
}

/// A preview menu's action, its press and its focus ring.
private struct PreviewMenuActionChrome: View {
    let configuration: ButtonStyleConfiguration

    @Environment(\.resolvedTheme) private var theme
    @Environment(\.isFocused) private var isFocused

    var body: some View {
        configuration.label
            .labelStyle(PreviewMenuActionLabelStyle())
            .textLook(PreviewMenuLook.actionLook(role: configuration.role))
            .padding(.horizontal, theme.spacing.medium)
            .padding(.vertical, theme.spacing.small)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(.rect)
            .focusRing(isFocused: isFocused, in: SurfaceShape.rectangle)
            .viewAccessibility(ButtonChromeLook.labelAccessibility)
            .pressResponse(isPressed: configuration.isPressed, settles: false)
    }
}

/// A preview menu action's words on the leading side and its symbol on the trailing side, as a menu lays out its items.
private struct PreviewMenuActionLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        PreviewMenuActionLabel(configuration: configuration)
    }
}

/// A preview menu action's words, then its symbol at the far side, the theme's space at least between them.
private struct PreviewMenuActionLabel: View {
    let configuration: LabelStyleConfiguration

    @Environment(\.resolvedTheme) private var theme

    var body: some View {
        HStack(spacing: 0) {
            configuration.title
            Spacer(minLength: theme.spacing.large)
            configuration.icon
        }
    }
}
