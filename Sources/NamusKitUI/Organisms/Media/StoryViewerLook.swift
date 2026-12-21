import NamusKitCore
import SwiftUI

/// Which item a story viewer shows, what a touch on it means, what VoiceOver reads of it, and what each way of moving
/// does.
///
/// Pure value code; ``perform(_:source:from:in:events:)`` writes each move it asks for.
enum StoryViewerLook {
    /// What VoiceOver asks of the item showing.
    enum Action: Hashable, Sendable {
        /// The next item.
        case next
        /// The item before.
        case previous
    }

    /// What VoiceOver's escape and the Close button ask of the viewer.
    enum Close: Hashable, Sendable {
        /// Close.
        case dismiss
    }

    /// What a finger did on the item, once it lifts.
    enum Touch: Hashable, Sendable {
        /// Tapped the trailing half: the next item.
        case next
        /// Tapped the leading half: the item before.
        case previous
        /// Held for the kit's long press: paused while down, and nothing once it lifts.
        case hold
        /// Swiped toward the leading edge: the next story.
        case nextStory
        /// Swiped toward the trailing edge: the story before.
        case previousStory
        /// Swiped down: close.
        case dismiss
        /// Too far to be a tap and too short to be a swipe, or a swipe up: nothing.
        case nothing
    }

    /// What a touch asks of the viewer, once it lifts.
    enum Step: Hashable, Sendable {
        /// Show the item at the position.
        case show(Story.Position)
        /// Close.
        case close
        /// Stay where it is.
        case stay
    }

    /// The way a swipe went between stories.
    enum Swipe: Hashable, Sendable, CaseIterable {
        /// To the next story.
        case next
        /// To the story before.
        case previous
    }

    /// How a person closed the viewer.
    enum DismissReason: Hashable, Sendable, CaseIterable {
        /// The Close button.
        case closeButton
        /// A swipe down on the item.
        case swipe
        /// VoiceOver's escape.
        case escape
        /// Moving on past the last item.
        case finished
    }

    /// Which item shows: the story's index among the viewer's, the item's index in it, how many items it has, and its
    /// position, which each step starts from.
    struct Shown: Equatable {
        /// The story's index among the viewer's stories.
        let storyIndex: Int
        /// The item's index in the story.
        let itemIndex: Int
        /// How many items the story has.
        let count: Int
        /// The position of the item showing, which may differ from the app's: kept within the story's items, or the
        /// first item there is where the app's story isn't among them.
        let position: Story.Position
    }

    /// The item `position` shows among `stories`: its story's, kept within its items; for a story `stories` doesn't
    /// hold, or one without items, the first item of the first story that has any; nil where none has.
    static func shown(_ position: Story.Position, in stories: [Story]) -> Shown? {
        if let index = stories.firstIndex(where: { $0.id == position.story }), !stories[index].items.isEmpty {
            let count = stories[index].items.count
            let item = min(max(position.item, 0), count - 1)
            return Shown(
                storyIndex: index,
                itemIndex: item,
                count: count,
                position: Story.Position(story: position.story, item: item)
            )
        }
        guard let index = stories.firstIndex(where: { !$0.items.isEmpty }) else { return nil }
        let first = Story.Position(story: stories[index].id)
        return Shown(storyIndex: index, itemIndex: 0, count: stories[index].items.count, position: first)
    }

    /// The first item of the story with items after `position`'s; nil after the last.
    static func story(after position: Story.Position, in stories: [Story]) -> Story.Position? {
        guard let index = stories.firstIndex(where: { $0.id == position.story }) else { return nil }
        return stories[(index + 1)...].first { !$0.items.isEmpty }.map { Story.Position(story: $0.id) }
    }

    /// The first item of the story with items before `position`'s; nil before the first.
    static func story(before position: Story.Position, in stories: [Story]) -> Story.Position? {
        guard let index = stories.firstIndex(where: { $0.id == position.story }) else { return nil }
        return stories[..<index].last { !$0.items.isEmpty }.map { Story.Position(story: $0.id) }
    }

    /// What a finger did on the item's `half`, having `moved` that far from where it went down and been down for
    /// `held`, in a layout of `direction`. Less than ``HitArea/dragDistance`` is a tap, or a hold from
    /// ``LongPress/duration``; from the kit's swipe threshold, the edge swipe's, a swipe, sideways between stories,
    /// mirrored right to left, or down to close. Drags report the screen's direction, rightward positive, in every
    /// layout direction.
    static func touch(on half: HorizontalEdge, moved: CGSize, held: Duration, direction: LayoutDirection) -> Touch {
        let distance = max(abs(moved.width), abs(moved.height))
        if distance < HitArea.dragDistance {
            if held >= LongPress.duration {
                return .hold
            }
            return half == .trailing ? .next : .previous
        }
        guard distance >= EdgeSwipeMetrics.threshold else { return .nothing }
        if abs(moved.width) > abs(moved.height) {
            let towardTrailing = direction == .rightToLeft ? -moved.width : moved.width
            return towardTrailing < 0 ? .nextStory : .previousStory
        }
        return moved.height > 0 ? .dismiss : .nothing
    }

    /// Whether nothing should move on: while a finger is down, `isHeld`, or VoiceOver runs, so it has time to read.
    static func isPaused(isHeld: Bool, isVoiceOverRunning: Bool) -> Bool {
        isHeld || isVoiceOverRunning
    }

    /// Whether the viewer tells the app that it's paused or plays again, as that goes from `old` to `new`: each change,
    /// and at the start, only where it starts paused.
    static func reportsPause(from old: Bool, to new: Bool) -> Bool {
        old != new || new
    }

    /// What `touch`, or VoiceOver's action from `source`, asks of the viewer at `position` among `stories`: another
    /// item to show, to close, past the last item or for a swipe down, or to stay, where a step has nowhere to go.
    /// Writes each move and each close to `events`; a stay writes nothing.
    static func perform(
        _ touch: Touch,
        source: ActionSource,
        from position: Story.Position,
        in stories: [Story],
        events: StoryViewerEvents
    ) -> Step {
        switch touch {
        case .next:
            if let next = position.next(in: stories) {
                events.advanced(source: source)
                return .show(next)
            }
            events.dismissed(.finished)
            return .close
        case .previous:
            guard let previous = position.previous(in: stories) else { return .stay }
            events.wentBack(source: source)
            return .show(previous)
        case .nextStory:
            guard let next = story(after: position, in: stories) else { return .stay }
            events.storySwiped(.next)
            return .show(next)
        case .previousStory:
            guard let previous = story(before: position, in: stories) else { return .stay }
            events.storySwiped(.previous)
            return .show(previous)
        case .dismiss:
            events.dismissed(.swipe)
            return .close
        case .hold, .nothing:
            return .stay
        }
    }

    /// "Next": VoiceOver's action that moves on to the next item.
    static var nextWords: LocalizedStringResource {
        LocalizedStringResource(
            "story-viewer.next",
            defaultValue: "Next",
            bundle: #bundle,
            comment: """
                VoiceOver's action on a person's update shown full screen, such as a photo or a video they posted: \
                moves on to their next update, or to the next person's.
                """
        )
    }

    /// "Previous": VoiceOver's action that goes back to the item before.
    static var previousWords: LocalizedStringResource {
        LocalizedStringResource(
            "story-viewer.previous",
            defaultValue: "Previous",
            bundle: #bundle,
            comment: """
                VoiceOver's action on a person's update shown full screen, such as a photo or a video they posted: \
                goes back to their update before, or to the previous person's last.
                """
        )
    }

    /// What VoiceOver hears of the viewer: a group, which its escape closes.
    static let accessibility = ViewAccessibility(
        element: .container,
        escape: ViewAccessibility.ActionValue(Close.dismiss)
    )

    /// What VoiceOver hears of the item showing: the app's drawing of it, read as one element, with Next and Previous
    /// among its actions, in place of the taps on its halves.
    static let itemAccessibility = ViewAccessibility(
        element: .combined,
        actions: [
            ViewAccessibility.NamedAction(.kit(nextWords), runs: Action.next),
            ViewAccessibility.NamedAction(.kit(previousWords), runs: Action.previous)
        ]
    )

    /// What VoiceOver hears of who posted the story and when: one element.
    static let headerAccessibility = ViewAccessibility(element: .combined)

    /// The halves a finger taps, holds and swipes: left out of what VoiceOver reads, as the item offers its actions.
    static let touchAccessibility = ViewAccessibility.hidden
}

/// What a story viewer writes to the log, under "ui.story-viewer": the story and the item it shows, each move a person
/// makes and how, pausing, and closing and why. Never a name, an identifier or a date.
struct StoryViewerEvents {
    private let log: Log

    /// The category its entries carry.
    static let category = "ui.story-viewer"

    /// Events written to `log`, under the viewer's category.
    init(log: Log) {
        self.log = log.component(Self.category)
    }

    /// The story at `index` among the viewer's came to show.
    func storyShown(index: Int) {
        log.notice("storyShown index=\(index)")
    }

    /// The item at `index` of `count` came to show, whoever moved it there.
    func item(index: Int, count: Int) {
        log.debug("item index=\(index) count=\(count)")
    }

    /// A person moved on to the next item, by a tap or VoiceOver's action.
    func advanced(source: ActionSource) {
        log.info("advanced source=\(name: source)")
    }

    /// A person went back to the item before, by a tap or VoiceOver's action.
    func wentBack(source: ActionSource) {
        log.info("wentBack source=\(name: source)")
    }

    /// A person swiped to another story.
    func storySwiped(_ swipe: StoryViewerLook.Swipe) {
        log.info("storySwiped direction=\(name: swipe)")
    }

    /// The viewer told the app to hold the progress, `isPaused`, or to play on.
    func paused(_ isPaused: Bool) {
        log.debug("paused isOn=\(isPaused)")
    }

    /// The viewer closed, for `reason`.
    func dismissed(_ reason: StoryViewerLook.DismissReason) {
        log.notice("dismissed reason=\(name: reason)")
    }
}
