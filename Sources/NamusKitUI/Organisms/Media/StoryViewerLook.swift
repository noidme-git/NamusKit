import NamusKitCore
import SwiftUI

/// Which item a story viewer shows, what a touch on it means, how an item plays on, what VoiceOver reads of it, and
/// what each way of moving does.
///
/// Pure value code but ``play(from:for:stopwatch:step:)``, which waits on the clock it's given;
/// ``perform(_:source:from:in:events:)`` and ``playedOut(from:in:events:)`` write each move they ask for.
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

    /// How the viewer came to close: a person's way, or the last item playing out.
    enum DismissReason: Hashable, Sendable, CaseIterable {
        /// The Close button.
        case closeButton
        /// A swipe down on the item.
        case swipe
        /// VoiceOver's escape.
        case escape
        /// Moving on past the last item.
        case finished
        /// The last item played to its end.
        case playedOut
    }

    /// An item of a story, by its story's identity and its own: what the time played belongs to, and what the wait
    /// for it to play out hangs on.
    struct ItemKey: Hashable, Sendable {
        /// The story's identity.
        let story: Story.ID
        /// The item's identity in it.
        let item: Story.Item.ID
    }

    /// How far an item has played, which only the item showing keeps: any other has played none, so an item starts
    /// its time and its bar afresh, whoever moved to it.
    struct Played: Equatable, Sendable {
        /// The item the time belongs to; nil before any has played.
        var item: ItemKey?
        /// How long it played.
        var time: Duration = .zero
        /// Whether it played to its end, which the viewer moves on from once.
        var hasEnded = false

        /// How long `key`'s item has played: none unless it's the one this holds.
        func time(of key: ItemKey) -> Duration {
            item == key ? time : .zero
        }
    }

    /// What the wait for the item showing to play out hangs on: a change of either starts it again, from the time the
    /// item has played.
    struct Playing: Hashable, Sendable {
        /// The item showing.
        let item: ItemKey
        /// How long it shows; nil while it doesn't play on by itself.
        let duration: Duration?
    }

    /// The steps the bars fill in as an item plays: a frame of the theme's motion at a time, moving to each at an even
    /// pace, as a hold's progress does.
    static let fillAnimation = Animation.linear(duration: Theme.MotionStyle.frameInterval)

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

    /// The item `position` shows among `stories`, as ``Story/Position`` resolves it for every step: its story's, kept
    /// within its items; for a story `stories` doesn't hold, or one without items, the first item of the first story
    /// that has any; nil where none has.
    static func shown(_ position: Story.Position, in stories: [Story]) -> Shown? {
        guard let found = position.resolved(in: stories) else { return nil }
        let (index, shown) = found
        return Shown(storyIndex: index, itemIndex: shown.item, count: stories[index].items.count, position: shown)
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

    /// Whether nothing should move on: while a finger is down, `isHeld`; while focus is in the footer,
    /// `isFooterFocused`, as a person types a reply there, so the story doesn't move on from under it; or while
    /// VoiceOver or Switch Control runs, so there's time to hear the item and to reach the footer.
    static func isPaused(isHeld: Bool, isFooterFocused: Bool, isAssistiveTechnologyRunning: Bool) -> Bool {
        isHeld || isFooterFocused || isAssistiveTechnologyRunning
    }

    /// Whether the item showing plays on by itself now: not while `isPaused`, as a finger holds it, a reply is typed or
    /// VoiceOver or Switch Control runs; not while `reducesMotion`, as Reduce Motion holds the viewer still for a
    /// person to move on with a tap; and only while its scene, at `scenePhase`, is in front of the person, so nothing
    /// moves on behind the app switcher or in the background.
    static func plays(isPaused: Bool, reducesMotion: Bool, scenePhase: ScenePhase) -> Bool {
        !isPaused && !reducesMotion && scenePhase == .active
    }

    /// The wait for `item` to play out: `duration` while it `plays`, and none while it doesn't, nor for an item of no
    /// length, which stays until a person moves on.
    static func playing(_ item: ItemKey, duration: Duration, plays: Bool) -> Playing {
        Playing(item: item, duration: plays && duration > .zero ? duration : nil)
    }

    /// How full the bar of an item of `duration` is once it has played `played`: evenly from empty to full; empty for
    /// an item of no length, which stays as a held item does.
    static func share(played: Duration, of duration: Duration) -> Double {
        guard duration > .zero else { return 0 }
        return min(max(played / duration, 0), 1)
    }

    /// Plays an item of `duration` from `played`, on `stopwatch`, a frame of the theme's motion at a time: `step` gets
    /// the time played after each frame, up to the end. True once it has played to its end; false where the wait was
    /// cut short, as a pause, a move or the viewer going does, which leaves the time played as the last step gave it.
    @MainActor
    static func play(
        from played: Duration,
        for duration: Duration,
        stopwatch: Stopwatch,
        step: (Duration) -> Void
    ) async -> Bool {
        let frame = Duration.seconds(Theme.MotionStyle.frameInterval)
        let end = duration - played
        var elapsed = Duration.zero
        while elapsed < end {
            do {
                try await stopwatch.sleep(until: min(elapsed + frame, end))
            } catch {
                return false
            }
            guard !Task.isCancelled else { return false }
            elapsed = min(stopwatch.elapsed, end)
            step(played + elapsed)
        }
        return true
    }

    /// What the item at `position` among `stories` playing to its end asks: the next item, the step a tap takes, or
    /// after the last, to close. Writes each to `events`: a move at debug, as the clock's and not a person's, and the
    /// close as played out.
    static func playedOut(from position: Story.Position, in stories: [Story], events: StoryViewerEvents) -> Step {
        if let next = position.next(in: stories) {
            events.playedOut()
            return .show(next)
        }
        events.dismissed(.playedOut)
        return .close
    }

    /// The edge a person's items come in from as the viewer moves from the story at index `old` among its stories to
    /// the one at `new`: the trailing edge moving on, as with the first shown, and the leading edge going back. The
    /// edges mirror in right-to-left languages, as the taps' halves do.
    static func entryEdge(from old: Int?, to new: Int) -> Edge {
        guard let old, new < old else { return .trailing }
        return .leading
    }

    /// How a person's items come and go between people: in from `edge`, sliding across, as the theme moves them;
    /// out by fading, whichever way the viewer went, under the items coming in.
    static func slide(enteringFrom edge: Edge) -> some Transition {
        AsymmetricTransition(insertion: MoveTransition(edge: edge), removal: OpacityTransition())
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
/// makes and how, each item that plays out, pausing, and closing and why. Never a name, an identifier or a date.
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

    /// The item showing played to its end, and the viewer moved on by itself.
    func playedOut() {
        log.debug("playedOut")
    }

    /// The viewer told the app it's paused, `isPaused`, as nothing moves on, or that it plays on.
    func paused(_ isPaused: Bool) {
        log.debug("paused isOn=\(isPaused)")
    }

    /// The viewer closed, for `reason`.
    func dismissed(_ reason: StoryViewerLook.DismissReason) {
        log.notice("dismissed reason=\(name: reason)")
    }
}
