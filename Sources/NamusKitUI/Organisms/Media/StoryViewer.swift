import NamusKitCore
import SwiftUI

/// People's updates shown full screen, one item at a time, such as the photos, videos and words on a colour each person
/// posted: a bar for each of their items over the item, who posted it and when, and a way to close it.
///
/// The app gives the stories, as ``Story`` values, the position showing, which moves both ways, and how far the item
/// showing has played, from 0 to 1, and draws each item itself. The viewer keeps no clock, so the playing is the
/// app's: it starts the progress again from 0 whenever the position changes, whoever moved it; it holds the progress
/// while `onPauseChange` says the viewer is paused, as a finger is down on the item, focus is in the footer, such as
/// on its reply field, or VoiceOver or Switch Control runs, and plays on after; and as an item plays to its end, it
/// moves on with ``Story/Position/next(in:)``, the step a tap takes, and closes the viewer itself where that's nil,
/// after the last item.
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
///     StoryViewer(stories, position: $position, progress: player.progress) { story, item in
///         UpdateView(item.id)
///             .accessibilityLabel(updates.description(of: item.id))
///     } footer: { story in
///         ReplyField(to: story.id)
///     } onPauseChange: { isPaused in
///         player.isPaused = isPaused
///     } onDismiss: {
///         isViewing = false
///     }
///     .onChange(of: position) { player.restart() }
///     .onChange(of: player.hasPlayedOut) { _, hasPlayedOut in
///         guard hasPlayedOut else { return }
///         if let next = position.next(in: stories) { position = next } else { isViewing = false }
///     }
/// }
/// ```
///
/// - States: an item partly played, its bar filling to the app's progress; paused, while a finger is down, focus is in
///   the footer, or VoiceOver or Switch Control runs; a story's first, middle and last item; no story with items, the
///   X button alone.
/// - Interactions: a tap on either half, a hold, a swipe across and a swipe down on the item; a tap or a drag on the
///   item bars, as a ``PageIndicator``'s; the X button; VoiceOver's escape and the item's Next and Previous actions.
///   Nothing moves in the kit's own motion: the item and the story change at once, and the app's content changes as it
///   draws it.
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
/// notice each story it shows, by its index among the stories, and how a person closed it, the X button, a swipe,
/// VoiceOver's escape or a tap past the last item; at info each move a person makes, on to the next item or back,
/// with how (a tap or VoiceOver), and each swipe to another story, with its way; at debug each item it shows, by its
/// index and the story's count, whoever moved there, and each time it tells the app it's paused or plays on. The
/// app's move on as an item plays out, and its close after the last one, are the app's to write. Its item bars and its
/// face write their own. Never a name, an identifier or a date.
///
/// Don't use it for photos and videos a person opened from a conversation: that's a ``MediaViewer``, which swipes
/// between them and zooms into a photo. The item takes no touches of its own: what a person does with an item, such
/// as replying, goes in the footer.
///
/// - Made of: a ``PageIndicator`` in its segments, an ``Avatar`` with its photo, the name in a text role, a
///   ``TimestampText``, an ``IconButton`` to close, on the theme's bar surface; the app's item, and its footer on a
///   bar.
/// - Used by: an app's viewer of the updates its people post.
public struct StoryViewer<Content: View, Footer: View>: View {
    private let stories: [Story]
    private let position: Binding<Story.Position>
    private let progress: Double
    private let onPauseChange: (Bool) -> Void
    private let onDismiss: () -> Void
    private let content: (Story, Story.Item) -> Content
    private let footer: (Story) -> Footer

    /// Creates a story viewer with the app's footer under each item.
    ///
    /// - Parameters:
    ///   - stories: The people's stories, in the order a person swipes through them.
    ///   - position: The item showing, which taps, swipes and VoiceOver move. The app moves it as an item plays to
    ///     its end, with ``Story/Position/next(in:)``, and closes the viewer itself where that's nil.
    ///   - progress: How far the item showing has played, from 0 to 1: its bar fills to it. Start it again from 0
    ///     whenever the position changes, whoever moved it, so the new item's bar doesn't start where the last one
    ///     stopped.
    ///   - content: The app's drawing of an item of a story. Give it an accessibility label, such as what a photo
    ///     shows or the words on a colour: VoiceOver reads the item as one element, by that label.
    ///   - footer: What goes under a story's items, such as the app's reply field. It starts afresh for each story,
    ///     so nothing typed under one person's item stays under the next person's.
    ///   - onPauseChange: Called with true while nothing should move on, as a finger holds the item, a person types a
    ///     reply in the footer, or VoiceOver or Switch Control runs, and with false once it may play on.
    ///   - onDismiss: Closes the viewer, once a person taps its X button, swipes down, uses VoiceOver's escape or moves
    ///     on past the last item.
    public init(
        _ stories: [Story],
        position: Binding<Story.Position>,
        progress: Double,
        @ViewBuilder content: @escaping (Story, Story.Item) -> Content,
        @ViewBuilder footer: @escaping (Story) -> Footer,
        onPauseChange: @escaping (Bool) -> Void,
        onDismiss: @escaping () -> Void
    ) {
        self.stories = stories
        self.position = position
        self.progress = progress
        self.onPauseChange = onPauseChange
        self.onDismiss = onDismiss
        self.content = content
        self.footer = footer
    }

    @Environment(\.resolvedTheme) private var theme
    @AssistiveTechnologyRunning private var isAssistiveTechnologyRunning
    @Environment(\.layoutDirection) private var layoutDirection
    @EnvironmentLog private var log
    /// When the finger on the item went down, which says a tap from a hold once it lifts.
    @State private var touchStart: Date?
    /// Whether a finger is down on the item: it turns false whenever a touch ends, also where the system took it and
    /// `onEnded` never runs.
    @GestureState private var touchIsDown = false
    /// Whether focus is in the footer, such as on the reply field a person types in.
    @FocusedValue(\.storyFooterHoldsFocus) private var footerHoldsFocus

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
        VStack(spacing: 0) {
            // With nothing to show, such as before the app's stories load, the bar keeps its X button: a way out.
            StoryViewerTopBar(showing: shown.map { topBarShowing($0) }, metrics: metrics) {
                close(.closeButton, events: events)
            }
            if let shown {
                let story = stories[shown.storyIndex]
                let item = story.items[shown.itemIndex]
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
        }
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
            count: shown.count,
            progress: progress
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
        switch StoryViewerLook.perform(touch, source: source, from: current, in: stories, events: events) {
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
    ///   - stories: The people's stories, in the order a person swipes through them.
    ///   - position: The item showing, which taps, swipes and VoiceOver move. The app moves it as an item plays to
    ///     its end, with ``Story/Position/next(in:)``, and closes the viewer itself where that's nil.
    ///   - progress: How far the item showing has played, from 0 to 1: its bar fills to it. Start it again from 0
    ///     whenever the position changes, whoever moved it, so the new item's bar doesn't start where the last one
    ///     stopped.
    ///   - content: The app's drawing of an item of a story. Give it an accessibility label, such as what a photo
    ///     shows or the words on a colour: VoiceOver reads the item as one element, by that label.
    ///   - onPauseChange: Called with true while nothing should move on, as a finger holds the item or VoiceOver or
    ///     Switch Control runs, and with false once it may play on.
    ///   - onDismiss: Closes the viewer, once a person taps its X button, swipes down, uses VoiceOver's escape or moves
    ///     on past the last item.
    public init(
        _ stories: [Story],
        position: Binding<Story.Position>,
        progress: Double,
        @ViewBuilder content: @escaping (Story, Story.Item) -> Content,
        onPauseChange: @escaping (Bool) -> Void,
        onDismiss: @escaping () -> Void
    ) {
        self.init(
            stories,
            position: position,
            progress: progress,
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

/// The viewer's top bar: the item bars, then the person's face, name and when the item was posted, and the X button;
/// with nothing to show, the X button alone.
private struct StoryViewerTopBar: View {
    /// What the bar says of the item showing.
    struct Showing {
        let story: Story
        let item: Story.Item
        /// The item showing, which the bars move.
        let page: Binding<Int>
        /// How many items the story has.
        let count: Int
        /// How far the item showing has played.
        let progress: Double
    }

    /// The item showing; nil where there's none, which leaves the X button alone.
    let showing: Showing?
    let metrics: MediaViewerMetrics
    let close: () -> Void

    @Environment(\.resolvedTheme) private var theme

    var body: some View {
        VStack(alignment: .leading, spacing: metrics.spacing) {
            if let showing {
                PageIndicator(
                    count: showing.count,
                    selection: showing.page,
                    style: .segments(progress: showing.progress)
                )
            }
            HStack(spacing: metrics.spacing) {
                if let showing {
                    poster(showing)
                } else {
                    Spacer(minLength: 0)
                }
                IconButton(Text(KitWords.close), systemImage: "xmark", action: close)
            }
        }
        .padding(metrics.padding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .surface(.bar, extendingInto: .top)
    }

    /// Who posted the item, their face and name, and when.
    @ViewBuilder
    private func poster(_ showing: Showing) -> some View {
        Avatar(showing.story.name, colorSeed: showing.story.id, size: .small)
            .photo(showing.story.photo)
            // The name beside it says who it is.
            .environment(\.avatarsNamedAround, true)
        VStack(alignment: .leading, spacing: theme.spacing.xxSmall) {
            Text(verbatim: showing.story.name)
                .textRole(.headline)
                .fixedSize(horizontal: false, vertical: true)
            TimestampText(showing.item.date, style: .relative)
                .textRole(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .viewAccessibility(StoryViewerLook.headerAccessibility)
    }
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
    StoryViewer(stories, position: $position, progress: 0.4) { _, item in
        Text(verbatim: item.id)
    } footer: { _ in
        Text(verbatim: "Reply")
    } onPauseChange: { _ in
    } onDismiss: {
    }
}
