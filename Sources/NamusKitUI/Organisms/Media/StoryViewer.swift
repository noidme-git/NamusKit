import NamusKitCore
import SwiftUI

/// People's updates shown full screen, one item at a time, such as the photos, videos and words on a colour each person
/// posted: a bar for each of their items over the item, who posted it and when, and a way to close it.
///
/// The app gives the stories, as ``Story`` values, and the position showing, which moves both ways, and draws each
/// item itself. Each item shows for its ``Story/Item/duration``, a video's length or 5 seconds, its bar filling on the
/// view's clock; then the viewer moves on with ``Story/Position/next(in:)``, the step a tap takes, and after the last
/// item it closes itself. Nothing moves on while the viewer is paused, as a finger is down on the item, focus is in the
/// footer, such as on its reply field, or VoiceOver or Switch Control runs, which `onPauseChange` tells the app so it
/// can pause what it plays, such as a video; nor while the app says its item is waiting, as a video loads or buffers;
/// nor under Reduce Motion, where a person moves on with a tap; nor while the app isn't in front of the person. A pause
/// or a wait keeps the time an item played, and a move, whoever makes it, starts the next item's time afresh.
///
/// A tap on the item's trailing half moves on to the next item, and past a person's last item to the next person's
/// first; a tap on its leading half goes back; a swipe toward the leading edge goes to the next person's first item,
/// toward the trailing edge to the person's before; a swipe down closes it, as the X button does; a hold only pauses.
/// Moving on past the very last item closes it. The halves mirror in right-to-left languages. Stories without items
/// are skipped; a position the stories don't hold shows the first item there is. Where no story has items, such as
/// before the app's stories load or once a person deleted their only item, it shows its top bar with the X button
/// alone, so there's always a way out. The background reaches under the status bar and the home indicator; a bar at
/// the top holds the item bars, the person's face and name, when the item was posted, and the X button; under the
/// item, the app's footer, such as its reply field, on a bar of its own, which starts afresh for each story.
///
/// ```swift
/// .fullScreenCover(isPresented: $isViewing) {
///     StoryViewer(stories, position: $position, isWaiting: player.isBuffering) { story, item in
///         UpdateView(item.id)
///             .accessibilityLabel(updates.description(of: item.id))
///     } footer: { story in
///         ReplyField(to: story.id)
///     } onPauseChange: { isPaused in
///         player.isPaused = isPaused
///     } onDismiss: {
///         isViewing = false
///     }
/// }
/// ```
///
/// - States: an item playing, its bar filling; paused, while a finger is down, focus is in the footer, or VoiceOver or
///   Switch Control runs; waiting for the app's item; held still under Reduce Motion; a story's first, middle and last
///   item; no story with items, the X button alone.
/// - Interactions: a tap on either half, a hold, a swipe across and a swipe down on the item; a tap or a drag on the
///   item bars, as a ``PageIndicator``'s; the X button; VoiceOver's escape and the item's Next and Previous actions.
///   Moving to another person, their bars, item and footer slide in from the way the viewer went, the trailing edge
///   moving on and the leading edge going back, as the theme moves them, over the last person's fading out; under
///   Reduce Motion they fade. Within a person's items, the item changes at once, as the app draws it.
///
/// VoiceOver reads the top bar first, the item bars as a ``PageIndicator``, "Page, 2 of 3", adjustable to change items,
/// then the name and the time as one element, then the X button; then the item, the app's drawing of it read as one
/// element by the accessibility label the app gives it, with Next and Previous among its actions, in place of the
/// taps; then the footer. The halves a finger taps are left out, VoiceOver's escape closes the viewer from anywhere,
/// and nothing moves on while VoiceOver or Switch Control runs, so there's time to hear an item and to reach its
/// footer. The name wraps at every text size, and the bars start at the leading edge, so they mirror in right-to-left
/// languages, as the halves do. Its padding and spacing come from ``MediaViewerTokens``, as a ``MediaViewer``'s bars
/// do.
///
/// It writes to the log under "ui.story-viewer" what it shows and what a person does, not the app's own moves: at
/// notice each story it shows, by its index among the stories, and how it closed, the X button, a swipe, VoiceOver's
/// escape, a tap past the last item, or the last item playing out; at info each move a person makes, on to the next
/// item or back, with how (a tap or VoiceOver), and each swipe to another story, with its way; at debug each item it
/// shows, by its index and the story's count, whoever moved there, each item that plays out, and each time it tells the
/// app it's paused or plays on. Its item bars and its face write their own. Never a name, an identifier or a date.
///
/// Don't use it for photos and videos a person opened from a conversation: that's a ``MediaViewer``, which swipes
/// between them and zooms into a photo. The item takes no touches of its own: what a person does with an item, such
/// as replying, goes in the footer.
///
/// - Made of: a ``PageIndicator`` in its segments, filling on the view's clock, an ``Avatar`` with its photo, the name
///   in a text role over a ``TimestampText`` in a ``TextMarkStack``, an ``IconButton`` to close, on the theme's bar
///   surface; the app's item, and its footer on a bar; moved between people with the theme's motion.
/// - Used by: an app's viewer of the updates its people post.
public struct StoryViewer<Content: View, Footer: View>: View {
    private let stories: [Story]
    private let position: Binding<Story.Position>
    private let isWaiting: Bool
    private let onPauseChange: (Bool) -> Void
    private let onDismiss: () -> Void
    private let content: (Story, Story.Item) -> Content
    private let footer: (Story) -> Footer

    /// Creates a story viewer with the app's footer under each item.
    ///
    /// - Parameters:
    ///   - stories: The people's stories, in the order a person swipes through them, each item showing for its
    ///     ``Story/Item/duration``.
    ///   - position: The item showing, which taps, swipes and VoiceOver move, and the viewer itself as an item plays
    ///     to its end, with ``Story/Position/next(in:)``. The app may move it too: the next item's time starts afresh.
    ///   - isWaiting: Whether the item showing can't play yet, such as a video that loads or buffers: its time holds
    ///     while it's true, as a pause holds it, and plays on from there once it's false. False by default, for items
    ///     that are ready as they show. It's the app's to say, so `onPauseChange` doesn't repeat it.
    ///   - content: The app's drawing of an item of a story. Give it an accessibility label, such as what a photo
    ///     shows or the words on a colour: VoiceOver reads the item as one element, by that label.
    ///   - footer: What goes under a story's items, such as the app's reply field. It starts afresh for each story,
    ///     so nothing typed under one person's item stays under the next person's.
    ///   - onPauseChange: Called with true while nothing should move on, as a finger holds the item, a person types a
    ///     reply in the footer, or VoiceOver or Switch Control runs, and with false once it may play on, so the app
    ///     pauses and plays what it plays, such as a video, as the viewer holds and plays on.
    ///   - onDismiss: Closes the viewer, once a person taps its X button, swipes down, uses VoiceOver's escape or moves
    ///     on past the last item, or the last item plays to its end.
    public init(
        _ stories: [Story],
        position: Binding<Story.Position>,
        isWaiting: Bool = false,
        @ViewBuilder content: @escaping (Story, Story.Item) -> Content,
        @ViewBuilder footer: @escaping (Story) -> Footer,
        onPauseChange: @escaping (Bool) -> Void,
        onDismiss: @escaping () -> Void
    ) {
        self.stories = stories
        self.position = position
        self.isWaiting = isWaiting
        self.onPauseChange = onPauseChange
        self.onDismiss = onDismiss
        self.content = content
        self.footer = footer
    }

    @Environment(\.resolvedTheme) private var theme
    @AssistiveTechnologyRunning private var isAssistiveTechnologyRunning
    @Environment(\.layoutDirection) private var layoutDirection
    @Environment(\.scenePhase) private var scenePhase
    @EnvironmentLog private var log
    /// When the finger on the item went down, which says a tap from a hold once it lifts.
    @State private var touchStart: Date?
    /// Whether a finger is down on the item: it turns false whenever a touch ends, also where the system took it and
    /// `onEnded` never runs.
    @GestureState private var touchIsDown = false
    /// Whether focus is in the footer, such as on the reply field a person types in.
    @FocusedValue(\.storyFooterHoldsFocus) private var footerHoldsFocus
    /// The index of the story shown last among the stories, which says the way the viewer goes as it moves to another.
    @State private var lastStoryIndex: Int?

    /// Whether nothing should move on: while a finger is down on the item, focus is in the footer, or VoiceOver or
    /// Switch Control runs.
    private var isPaused: Bool {
        StoryViewerLook.isPaused(
            isHeld: touchIsDown,
            isFooterFocused: footerHoldsFocus == true,
            isAssistiveTechnologyRunning: isAssistiveTechnologyRunning
        )
    }

    /// The bars, the item and the footer.
    public var body: some View {
        let metrics = MediaViewerMetrics(theme.components.mediaViewer, in: theme)
        let events = StoryViewerEvents(log: log)
        let shown = StoryViewerLook.shown(position.wrappedValue, in: stories)
        let plays = StoryViewerLook.plays(
            isPaused: isPaused,
            isWaiting: isWaiting,
            reducesMotion: theme.settings.reducesMotion,
            scenePhase: scenePhase
        )
        ZStack(alignment: .top) {
            if let shown {
                page(shown, metrics: metrics, plays: plays, events: events)
                    // Each person's own, coming in from the way the viewer went as it moves to another.
                    .id(stories[shown.storyIndex].id)
                    .motionTransition(
                        StoryViewerLook.slide(
                            enteringFrom: StoryViewerLook.entryEdge(from: lastStoryIndex, to: shown.storyIndex)
                        )
                    )
            } else {
                // With nothing to show, such as before the app's stories load, the bar keeps its X button: a way out.
                StoryViewerTopBar(showing: nil, metrics: metrics, plays: false) {
                    close(.closeButton, events: events)
                } playedOut: { _ in }
            }
        }
        .motion(.standard, value: shown?.storyIndex)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        // Under the status bar and the home indicator too, so the presenter's background never shows as a band.
        .surface(.background, extendingInto: .all)
        .viewAccessibility(StoryViewerLook.accessibility) { (_: StoryViewerLook.Close) in
            close(.escape, events: events)
        }
        .onChange(of: shown, initial: true) { old, new in
            guard let new else { return }
            if old == new || old?.storyIndex != new.storyIndex {
                events.storyShown(index: new.storyIndex)
            }
            events.item(index: new.itemIndex, count: new.count)
            lastStoryIndex = new.storyIndex
        }
        .onChange(of: isPaused, initial: true) { old, new in
            guard StoryViewerLook.reportsPause(from: old, to: new) else { return }
            events.paused(new)
            onPauseChange(new)
        }
        .onChange(of: touchIsDown) { _, isDown in
            // A touch the system took ends without `onEnded`: the next touch starts afresh.
            if !isDown {
                touchStart = nil
            }
        }
    }

    /// The person's page for the item `shown`: the top bar with its bars, which fill while it `plays`, the item, and
    /// the footer.
    private func page(
        _ shown: StoryViewerLook.Shown,
        metrics: MediaViewerMetrics,
        plays: Bool,
        events: StoryViewerEvents
    ) -> some View {
        let story = stories[shown.storyIndex]
        let item = story.items[shown.itemIndex]
        return VStack(spacing: 0) {
            StoryViewerTopBar(showing: topBarShowing(shown), metrics: metrics, plays: plays) {
                close(.closeButton, events: events)
            } playedOut: { ended in
                playedOut(ended, events: events)
            }
            content(story, item)
                .id([story.id, item.id])
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .clipped()
                .viewAccessibility(StoryViewerLook.itemAccessibility) { (action: StoryViewerLook.Action) in
                    perform(action == .next ? .next : .previous, source: .accessibilityAction, events: events)
                }
                .overlay {
                    HStack(spacing: 0) {
                        zone(.leading, events: events)
                        zone(.trailing, events: events)
                    }
                    .viewAccessibility(StoryViewerLook.touchAccessibility)
                }
            if Footer.self != EmptyView.self {
                footer(story)
                    // Each story's its own, so nothing typed under one person's item stays under the next's.
                    .id(story.id)
                    // While a person types in it, the item holds, so the story doesn't move on from under them.
                    .focusedValue(\.storyFooterHoldsFocus, true)
                    .padding(metrics.padding)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .surface(.bar, extendingInto: .bottom)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    /// The item's `half` a finger taps, holds and swipes.
    private func zone(_ half: HorizontalEdge, events: StoryViewerEvents) -> some View {
        Color.clear
            .contentShape(.rect)
            .gesture(
                DragGesture(minimumDistance: 0)
                    .updating($touchIsDown) { _, isDown, _ in isDown = true }
                    .onChanged { value in
                        if touchStart == nil {
                            touchStart = value.time
                        }
                    }
                    .onEnded { value in
                        let held = Duration.seconds(value.time.timeIntervalSince(touchStart ?? value.time))
                        touchStart = nil
                        let touch = StoryViewerLook.touch(
                            on: half,
                            moved: value.translation,
                            held: held,
                            direction: layoutDirection
                        )
                        perform(touch, source: .gesture, events: events)
                    }
            )
    }

    /// What the top bar says of the item `shown`: who posted it and when, and its story's bars.
    private func topBarShowing(_ shown: StoryViewerLook.Shown) -> StoryViewerTopBar.Showing {
        let story = stories[shown.storyIndex]
        return StoryViewerTopBar.Showing(
            story: story,
            item: story.items[shown.itemIndex],
            page: pageBinding(shown),
            count: shown.count
        )
    }

    /// The item bars' page: the item showing, which a tap or a drag on them moves within its story.
    private func pageBinding(_ shown: StoryViewerLook.Shown) -> Binding<Int> {
        Binding {
            shown.itemIndex
        } set: { page in
            position.wrappedValue = Story.Position(story: shown.position.story, item: page)
        }
    }

    /// Does what `touch` asks, from `source`, of the item showing: shows another item, closes, or stays.
    private func perform(_ touch: StoryViewerLook.Touch, source: ActionSource, events: StoryViewerEvents) {
        guard let current = StoryViewerLook.shown(position.wrappedValue, in: stories)?.position else { return }
        take(StoryViewerLook.perform(touch, source: source, from: current, in: stories, events: events))
    }

    /// Moves on from `ended`, the item that played to its end, where it's still the one showing: to the next item, or
    /// after the last, closes.
    private func playedOut(_ ended: StoryViewerLook.ItemKey, events: StoryViewerEvents) {
        guard let current = StoryViewerLook.shown(position.wrappedValue, in: stories)?.position else { return }
        take(StoryViewerLook.playedOut(ended, from: current, in: stories, events: events))
    }

    /// Takes `step`: shows another item, closes, or stays.
    private func take(_ step: StoryViewerLook.Step) {
        switch step {
        case .show(let next): position.wrappedValue = next
        case .close: onDismiss()
        case .stay: break
        }
    }

    /// Closes the viewer, for `reason`, and writes it.
    private func close(_ reason: StoryViewerLook.DismissReason, events: StoryViewerEvents) {
        events.dismissed(reason)
        onDismiss()
    }
}

extension StoryViewer where Footer == EmptyView {
    /// Creates a story viewer with nothing under its items.
    ///
    /// - Parameters:
    ///   - stories: The people's stories, in the order a person swipes through them, each item showing for its
    ///     ``Story/Item/duration``.
    ///   - position: The item showing, which taps, swipes and VoiceOver move, and the viewer itself as an item plays
    ///     to its end, with ``Story/Position/next(in:)``. The app may move it too: the next item's time starts afresh.
    ///   - isWaiting: Whether the item showing can't play yet, such as a video that loads or buffers: its time holds
    ///     while it's true, as a pause holds it, and plays on from there once it's false. False by default, for items
    ///     that are ready as they show. It's the app's to say, so `onPauseChange` doesn't repeat it.
    ///   - content: The app's drawing of an item of a story. Give it an accessibility label, such as what a photo
    ///     shows or the words on a colour: VoiceOver reads the item as one element, by that label.
    ///   - onPauseChange: Called with true while nothing should move on, as a finger holds the item or VoiceOver or
    ///     Switch Control runs, and with false once it may play on, so the app pauses and plays what it plays, such
    ///     as a video, as the viewer holds and plays on.
    ///   - onDismiss: Closes the viewer, once a person taps its X button, swipes down, uses VoiceOver's escape or moves
    ///     on past the last item, or the last item plays to its end.
    public init(
        _ stories: [Story],
        position: Binding<Story.Position>,
        isWaiting: Bool = false,
        @ViewBuilder content: @escaping (Story, Story.Item) -> Content,
        onPauseChange: @escaping (Bool) -> Void,
        onDismiss: @escaping () -> Void
    ) {
        self.init(
            stories,
            position: position,
            isWaiting: isWaiting,
            content: content,
            footer: { _ in EmptyView() },
            onPauseChange: onPauseChange,
            onDismiss: onDismiss
        )
    }
}

extension FocusedValues {
    /// Whether focus is in a ``StoryViewer``'s footer, such as on its reply field: true there, and nil elsewhere.
    @Entry var storyFooterHoldsFocus: Bool?
}

#Preview("Story viewer") {
    @Previewable @State var position = Story.Position(story: "asha", item: 1)
    let stories = [
        Story(
            id: "asha",
            name: "Asha",
            items: [
                Story.Item(id: "beach", date: .now.addingTimeInterval(-3_600)),
                Story.Item(id: "hill", date: .now.addingTimeInterval(-1_800)),
                Story.Item(id: "tea", date: .now.addingTimeInterval(-600))
            ]
        ),
        Story(id: "ravi", name: "Ravi", items: [Story.Item(id: "rain", date: .now.addingTimeInterval(-7_200))])
    ]
    StoryViewer(stories, position: $position) { _, item in
        Text(verbatim: item.id)
    } footer: { _ in
        Text(verbatim: "Reply")
    } onPauseChange: { _ in
    } onDismiss: {
    }
}
