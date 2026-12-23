import NamusKitCore
import SwiftUI

/// Where a preview menu places the held item's preview, its reactions and its actions, how the item lifts and the
/// menu opens, how an action looks, what VoiceOver hears of it, and what a choice does. The item is the part of the
/// held view it marks with `previewMenuItem()`, such as a message in its row (its bubble, Try Again and its reactions),
/// or the whole view.
///
/// Pure value code but ``choose(_:in:events:)``, whose action, run once the menu has gone, writes its place to the
/// log first, and ``reactionSelection(_:chosen:)``, the reactions' binding, which closes the menu once a reaction is
/// set.
enum PreviewMenuLook {
    /// How a preview menu closed.
    enum DismissReason: Hashable, Sendable, CaseIterable {
        /// A tap on the dimmed screen around the item, or its Close for VoiceOver and Voice Control.
        case outside
        /// One of the actions, which runs once the menu has gone.
        case action
        /// A reaction chosen, or "+" for every emoji, which shows once the menu has gone.
        case reaction
        /// The Escape key, or VoiceOver's escape.
        case escape
    }

    /// What closing asks of the menu, as Escape, VoiceOver's escape and the backdrop's Close do.
    enum Close: Hashable, Sendable {
        /// Close.
        case dismiss
    }

    /// Where a held view is: its own frame, which the menu draws again, and the frame of the part of it that's the
    /// item, which the menu places, lines up with and lifts, such as a message, its bubble, Try Again and its
    /// reactions, in a row as wide as the conversation; the view's own frame where it marks no part. Both in the same
    /// space.
    struct Held: Equatable, Sendable {
        /// The held view's frame.
        let view: CGRect
        /// The item's frame, inside the view's.
        let item: CGRect
    }

    /// Where the menu's parts go over the screen, in the left-to-right space it covers.
    struct Placement: Equatable {
        /// The preview's frame: where the item was, moved just enough, or shrunk, for the reactions above it and the
        /// actions below to fit.
        let preview: CGRect
        /// How far the preview is shrunk: 1 where the item fits as it is.
        let scale: CGFloat
        /// The side of the preview the reactions and the actions line up with: the left where the item sits in the
        /// left half of the space, as an item sent by the other person does in a left-to-right conversation.
        let edge: HorizontalEdge
    }

    /// The least a tall item's preview shrinks to, as a share of its height, so it stays something a person
    /// recognises: a quarter.
    static let smallestScale: CGFloat = 0.25

    /// How much larger the item grows as it lifts off the screen.
    static let liftScale: CGFloat = 1.04

    /// The elevation the lifted item's shadow takes: a floating control's.
    static let liftElevation = 3

    /// Where the parts go for an item at `item`, in `room`, the space the menu may use, both in the same left-to-right
    /// space, with `above` taken by the reactions and their gap, and `below` by the actions and theirs. The item stays
    /// where it was where everything fits; otherwise it moves just enough, down for the reactions or up for the
    /// actions, and where it's taller than the room left between them, it shrinks to that height, though never below
    /// ``smallestScale``. Sideways it keeps its centre, kept inside the room.
    static func placement(item: CGRect, in room: CGRect, above: CGFloat, below: CGFloat) -> Placement {
        let left = room.height - above - below
        let scale = item.height > 0 ? min(1, max(left / item.height, smallestScale)) : 1
        let size = CGSize(width: item.width * scale, height: item.height * scale)
        let top = max(min(item.minY, room.maxY - below - size.height), room.minY + above)
        let leading = max(min(item.midX - size.width / 2, room.maxX - size.width), room.minX)
        let preview = CGRect(origin: CGPoint(x: leading, y: top), size: size)
        return Placement(preview: preview, scale: scale, edge: preview.midX <= room.midX ? .leading : .trailing)
    }

    /// Whether the menu draws the item where it is on the screen: on iOS, where it covers the screen; on macOS, where
    /// it shows in a sheet of its own, the item is drawn in the middle of the sheet.
    static var placesOverItem: Bool {
        #if os(iOS)
        true
        #else
        false
        #endif
    }

    /// Where a view at `view` is held, with `item`, its marked part, in the view's own space: the item there, in the
    /// view's space; the whole view where it marks none.
    static func held(view: CGRect, item: CGRect?) -> Held {
        Held(view: view, item: item?.offsetBy(dx: view.minX, dy: view.minY) ?? view)
    }

    /// Where the held view is in `room` for the menu to start from: `held` where the menu draws it where it is, else
    /// moved so its item is in the middle of the room, the view with it.
    static func start(_ held: Held, in room: CGRect, placesOverItem: Bool) -> Held {
        guard !placesOverItem else { return held }
        let shift = CGSize(width: room.midX - held.item.midX, height: room.midY - held.item.midY)
        return Held(
            view: held.view.offsetBy(dx: shift.width, dy: shift.height),
            item: held.item.offsetBy(dx: shift.width, dy: shift.height)
        )
    }

    /// The centre of the held view's copy in `room`'s own space, its item at `item`: the view moved as its item is,
    /// so the rest of the view keeps its place around the item.
    static func copyCentre(_ held: Held, itemAt item: CGRect, in room: CGRect) -> CGPoint {
        CGPoint(
            x: item.midX + held.view.midX - held.item.midX - room.minX,
            y: item.midY + held.view.midY - held.item.midY - room.minY
        )
    }

    /// The point of the held view its copy grows and shrinks around: its item's centre, so the item stays where it's
    /// placed as it lifts or shrinks; the view's centre where it has no size.
    static func scaleAnchor(_ held: Held) -> UnitPoint {
        guard held.view.width > 0, held.view.height > 0 else { return .center }
        return UnitPoint(
            x: (held.item.midX - held.view.minX) / held.view.width,
            y: (held.item.midY - held.view.minY) / held.view.height
        )
    }

    /// The centre of the reactions, `size`, over `placement`'s preview with `gap` between, in `room`'s own space: lined
    /// up with the preview's edge, kept inside the room.
    static func reactionsCentre(size: CGSize, placement: Placement, gap: CGFloat, in room: CGRect) -> CGPoint {
        CGPoint(
            x: partMinX(width: size.width, placement: placement, in: room) - room.minX + size.width / 2,
            y: placement.preview.minY - room.minY - gap - size.height / 2
        )
    }

    /// The centre of the actions, `size`, under `placement`'s preview with `gap` between, in `room`'s own space: lined
    /// up with the preview's edge, kept inside the room.
    static func actionsCentre(size: CGSize, placement: Placement, gap: CGFloat, in room: CGRect) -> CGPoint {
        CGPoint(
            x: partMinX(width: size.width, placement: placement, in: room) - room.minX + size.width / 2,
            y: placement.preview.maxY - room.minY + gap + size.height / 2
        )
    }

    /// Where a part `width` wide lines up with `placement`'s preview, by its left side: with the preview's left edge or
    /// its right, as the placement says, kept inside `room`.
    static func partMinX(width: CGFloat, placement: Placement, in room: CGRect) -> CGFloat {
        let preview = placement.preview
        let minX = placement.edge == .leading ? preview.minX : preview.maxX - width
        return max(min(minX, room.maxX - width), room.minX)
    }

    /// How large the item draws: grown by ``liftScale`` once `isLifted`, but never where motion is reduced, so
    /// nothing moves for a person who turned motion down.
    static func lift(isLifted: Bool, reducesMotion: Bool) -> CGFloat {
        isLifted && !reducesMotion ? liftScale : 1
    }

    /// How the menu opens.
    struct Opening: Equatable {
        /// Whether the item lifts with the theme's spring.
        let lifts: Bool
        /// Whether the reactions and the actions wait for the lift to end before they show.
        let menuWaitsForLift: Bool
    }

    /// How the menu opens where `reducesMotion`, and where `isAssistiveTechnologyRunning`, as VoiceOver or Switch
    /// Control: the item lifts, then the menu shows; where motion is reduced nothing lifts and the menu shows at once;
    /// and while VoiceOver or Switch Control runs the menu shows at once beside the lift, so focus finds its choices
    /// from the start.
    static func opening(reducesMotion: Bool, isAssistiveTechnologyRunning: Bool) -> Opening {
        Opening(lifts: !reducesMotion, menuWaitsForLift: !reducesMotion && !isAssistiveTechnologyRunning)
    }

    /// How an action's words and symbol look in the menu: the body look in the main text colour, a destructive
    /// `role`'s in danger, as a menu draws it.
    static func actionLook(role: ButtonRole?) -> TextLook {
        TextLook(.body, coloring: role == .destructive ? .tone(.danger) : .primary)
    }

    /// The person's reaction, `selection`, as the menu gives it to its picker: a reaction chosen, or the one chosen
    /// taken back, sets it, then calls `chosen`, which closes the menu.
    @MainActor
    static func reactionSelection(
        _ selection: Binding<ReactionSummary.Content?>,
        chosen: @escaping @MainActor () -> Void
    ) -> Binding<ReactionSummary.Content?> {
        Binding {
            selection.wrappedValue
        } set: { reaction in
            selection.wrappedValue = reaction
            chosen()
        }
    }

    /// What choosing the action `id` among `actions` runs once the menu has gone: the action, through the one place a
    /// component runs the app's items (`run(_:chosen:)`), which writes its place to `events` first, never its words or
    /// identifier; nothing, and nothing written, where the actions no longer hold it, so actions that changed never
    /// run one in place of another.
    static func choose(
        _ id: MenuAction.ID,
        in actions: [MenuAction],
        events: PreviewMenuEvents
    ) -> @MainActor () -> Void {
        {
            actions.run(id) { events.actionChosen(index: $0) }
        }
    }

    /// What VoiceOver hears of the menu: a group over the screen, which its escape closes.
    static let accessibility = ViewAccessibility(
        element: .container,
        escape: ViewAccessibility.ActionValue(Close.dismiss)
    )

    /// What VoiceOver and Voice Control hear of the dimmed screen around the item: "Close", a button that closes the
    /// menu, as a tap there does, read after the menu's choices.
    static let backdropAccessibility = ViewAccessibility(
        label: .words(.kit(KitWords.close)),
        traits: .isButton,
        activation: ViewAccessibility.ActionValue(Close.dismiss),
        inputLabels: [.kit(KitWords.close)],
        sortPriority: -1
    )

    /// What VoiceOver hears of the reactions and of the actions: themselves once the menu shows; nothing while they're
    /// laid out unseen, as the view lifts.
    static func partAccessibility(isShown: Bool) -> ViewAccessibility {
        ViewAccessibility(isHidden: !isShown)
    }

    /// What VoiceOver hears of the preview: nothing, as the item it copies stays under the menu and VoiceOver reads the
    /// menu's choices.
    static let previewAccessibility = ViewAccessibility.hidden
}

/// What a preview menu writes to the log, under "ui.preview-menu": that it shows, how it closed, and each action
/// chosen, by its place. Never the item, an action's words or its identifier.
struct PreviewMenuEvents {
    private let log: Log

    /// The category its entries carry.
    static let category = "ui.preview-menu"

    /// Events written to `log`, under the menu's category.
    init(log: Log) {
        self.log = log.component(Self.category)
    }

    /// The menu came up over the held item.
    func shown() {
        log.notice("shown")
    }

    /// The menu closed, for `reason`.
    func dismissed(_ reason: PreviewMenuLook.DismissReason) {
        log.notice("dismissed reason=\(name: reason)")
    }

    /// A person chose the action at `index`, from 0.
    func actionChosen(index: Int) {
        log.info("actionChosen index=\(index)")
    }
}
