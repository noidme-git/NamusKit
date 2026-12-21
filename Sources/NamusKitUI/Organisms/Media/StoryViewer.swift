import NamusKitCore
import SwiftUI

/// People's updates shown full screen, one item at a time, such as the photos, videos and words on a colour each person
/// posted: a bar for each of their items over the item, who posted it and when, and a way to close it.
///
/// The app gives the stories, as ``Story`` values, the position showing, which moves both ways, and how far the item
/// showing has played, from 0 to 1; it draws each item itself, and moves on as an item plays to its end with
/// ``Story/Position/next(in:)``, the step a tap takes. The viewer keeps no clock: it tells the app through
/// `onPauseChange` while a finger is down on the item or VoiceOver runs, so the app holds the progress then and plays
/// on after. A tap on the item's trailing half moves on to the next item, and past a person's last item to the next
/// person's first; a tap on its leading half goes back; a swipe toward the leading edge goes to the next person's first
/// item, toward the trailing edge to the person's before; a swipe down closes it, as the X button does; a hold only
/// pauses. Moving on past the very last item closes it. The halves mirror in right-to-left languages. Stories without
/// items are skipped; a position the stories don't hold shows the first item there is. The background reaches under
/// the status bar and the home indicator; a bar at the top holds the item bars, the person's face and name, when the
/// item was posted, and the X button; under the item, the app's footer, such as its reply field, on a bar of its own.
///
/// ```swift
/// .fullScreenCover(isPresented: $isViewing) {
///     StoryViewer(stories, position: $position, progress: player.progress) { isPaused in
///         player.isPaused = isPaused
///     } onDismiss: {
///         isViewing = false
///     } content: { story, item in
///         UpdateView(item.id)
///     } footer: { story in
///         ReplyField(to: story.id)
///     }
/// }
/// ```
///
/// - States: an item partly played, its bar filling to the app's progress; paused, while a finger is down or VoiceOver
///   runs; a story's first, middle and last item.
/// - Interactions: a tap on either half, a hold, a swipe across and a swipe down on the item; a tap or a drag on the
///   item bars, as a ``PageIndicator``'s; the X button; VoiceOver's escape and the item's Next and Previous actions.
///   Nothing moves in the kit's own motion: the item and the story change at once, and the app's content changes as it
///   draws it.
///
/// VoiceOver reads the top bar first, the item bars as a ``PageIndicator``, "Page, 2 of 3", adjustable to change items,
/// then the name and the time as one element, then the X button; then the item, the app's drawing of it read as one
/// element, with Next and Previous among its actions, in place of the taps; then the footer. The halves a finger taps
/// are left out, VoiceOver's escape closes the viewer from anywhere, and nothing moves on while VoiceOver runs, so it
/// has time to read. The name wraps at every text size, and the bars start at the leading edge, so they mirror in
/// right-to-left languages, as the halves do. Its padding and spacing come from ``MediaViewerTokens``, as a
/// ``MediaViewer``'s bars do.
///
/// It writes to the log under "ui.story-viewer": at notice each story it shows, by its index among the stories, and how
/// a person closed it, the X button, a swipe, VoiceOver's escape or moving on past the last item; at info each move a
/// person makes, on to the next item or back, with how (a tap or VoiceOver), and each swipe to another story, with its
/// way; at debug each item it shows, by its index and the story's count, and each time it tells the app it's paused or
/// plays on. Its item bars and its face write their own. Never a name, an identifier or a date.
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
    ///   - position: The item showing, which taps, swipes and VoiceOver move, and the app moves as an item plays to
    ///     its end.
    ///   - progress: How far the item showing has played, from 0 to 1: its bar fills to it.
    ///   - onPauseChange: Called with true while nothing should move on, as a finger holds the item or VoiceOver runs,
    ///     and with false once it may play on.
    ///   - onDismiss: Closes the viewer, once a person taps its X button, swipes down, uses VoiceOver's escape or moves
    ///     on past the last item.
    ///   - content: The app's drawing of an item of a story.
    ///   - footer: What goes under a story's items, such as the app's reply field.
    public init(
        _ stories: [Story],
        position: Binding<Story.Position>,
        progress: Double,
        onPauseChange: @escaping (Bool) -> Void,
        onDismiss: @escaping () -> Void,
        @ViewBuilder content: @escaping (Story, Story.Item) -> Content,
        @ViewBuilder footer: @escaping (Story) -> Footer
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
    @Environment(\.accessibilityVoiceOverEnabled) private var isVoiceOverRunning
    @Environment(\.layoutDirection) private var layoutDirection
    @EnvironmentLog private var log
    /// When the finger on the item went down, which says a tap from a hold once it lifts.
    @State private var touchStart: Date?
    /// Whether a finger is down on the item: it turns false whenever a touch ends, also where the system took it and
    /// `onEnded` never runs.
    @GestureState private var touchIsDown = false

    /// Whether nothing should move on: while a finger is down on the item or VoiceOver runs.
    private var isPaused: Bool {
        StoryViewerLook.isPaused(isHeld: touchIsDown, isVoiceOverRunning: isVoiceOverRunning)
    }

    /// The bars, the item and the footer.
    public var body: some View {
        let metrics = MediaViewerMetrics(theme.components.mediaViewer, in: theme)
        let events = StoryViewerEvents(log: log)
        let shown = StoryViewerLook.shown(position.wrappedValue, in: stories)
        VStack(spacing: 0) {
            if let shown {
                let story = stories[shown.storyIndex]
                let item = story.items[shown.itemIndex]
                StoryViewerTopBar(
                    story: story,
                    item: item,
                    page: pageBinding(shown),
                    count: shown.count,
                    progress: progress,
                    metrics: metrics
                ) {
                    close(.closeButton, events: events)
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
                        .padding(metrics.padding)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .surface(.bar, extendingInto: .bottom)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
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
    ///   - position: The item showing, which taps, swipes and VoiceOver move, and the app moves as an item plays to
    ///     its end.
    ///   - progress: How far the item showing has played, from 0 to 1: its bar fills to it.
    ///   - onPauseChange: Called with true while nothing should move on, as a finger holds the item or VoiceOver runs,
    ///     and with false once it may play on.
    ///   - onDismiss: Closes the viewer, once a person taps its X button, swipes down, uses VoiceOver's escape or moves
    ///     on past the last item.
    ///   - content: The app's drawing of an item of a story.
    public init(
        _ stories: [Story],
        position: Binding<Story.Position>,
        progress: Double,
        onPauseChange: @escaping (Bool) -> Void,
        onDismiss: @escaping () -> Void,
        @ViewBuilder content: @escaping (Story, Story.Item) -> Content
    ) {
        self.init(
            stories,
            position: position,
            progress: progress,
            onPauseChange: onPauseChange,
            onDismiss: onDismiss,
            content: content
        ) { _ in
            EmptyView()
        }
    }
}

/// The viewer's top bar: the item bars, then the person's face, name and when the item was posted, and the X button.
private struct StoryViewerTopBar: View {
    let story: Story
    let item: Story.Item
    /// The item showing, which the bars move.
    let page: Binding<Int>
    /// How many items the story has.
    let count: Int
    /// How far the item showing has played.
    let progress: Double
    let metrics: MediaViewerMetrics
    let close: () -> Void

    @Environment(\.resolvedTheme) private var theme

    var body: some View {
        VStack(alignment: .leading, spacing: metrics.spacing) {
            PageIndicator(count: count, selection: page, style: .segments(progress: progress))
            HStack(spacing: metrics.spacing) {
                Avatar(story.name, colorSeed: story.id, size: .small)
                    .photo(story.photo)
                    // The name beside it says who it is.
                    .environment(\.avatarsNamedAround, true)
                VStack(alignment: .leading, spacing: theme.spacing.xxSmall) {
                    Text(verbatim: story.name)
                        .textRole(.headline)
                        .fixedSize(horizontal: false, vertical: true)
                    TimestampText(item.date, style: .relative)
                        .textRole(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .viewAccessibility(StoryViewerLook.headerAccessibility)
                IconButton(Text(KitWords.close), systemImage: "xmark", action: close)
            }
        }
        .padding(metrics.padding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .surface(.bar, extendingInto: .top)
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
    StoryViewer(stories, position: $position, progress: 0.4) { _ in
    } onDismiss: {
    } content: { _, item in
        Text(verbatim: item.id)
    } footer: { _ in
        Text(verbatim: "Reply")
    }
}
