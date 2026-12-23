import NamusKitCore
import SwiftUI

/// The viewer's top bar: the item bars, then the person's face, name and when the item was posted, and the X button;
/// with nothing to show, the X button alone.
struct StoryViewerTopBar: View {
    /// What the bar says of the item showing.
    struct Showing {
        let story: Story
        let item: Story.Item
        /// The item showing, which the bars move.
        let page: Binding<Int>
        /// How many items the story has.
        let count: Int
    }

    /// The item showing; nil where there's none, which leaves the X button alone.
    let showing: Showing?
    let metrics: MediaViewerMetrics
    /// Whether the item showing plays on by itself now.
    let plays: Bool
    let close: () -> Void
    /// Moves on from the item that played to its end, by its key, where it's still the one showing.
    let playedOut: (StoryViewerLook.ItemKey) -> Void

    @Environment(\.resolvedTheme) private var theme

    var body: some View {
        VStack(alignment: .leading, spacing: metrics.spacing) {
            if let showing {
                StoryViewerBars(showing: showing, plays: plays, playedOut: playedOut)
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

/// The item bars, the current one filling as the item plays on the view's clock: the one view that changes as it plays,
/// so the item and the footer aren't drawn again for each frame of the fill. Its identity stays as the items change, so
/// VoiceOver keeps its place on the bars as they're adjusted.
struct StoryViewerBars: View {
    let showing: StoryViewerTopBar.Showing
    /// Whether the item showing plays on by itself now.
    let plays: Bool
    /// Moves on from the item that played to its end, by its key, where it's still the one showing.
    let playedOut: (StoryViewerLook.ItemKey) -> Void

    @Environment(\.viewClock) private var clock
    /// How far the item showing has played.
    @State private var played = StoryViewerLook.Played()

    var body: some View {
        let item = StoryViewerLook.ItemKey(story: showing.story.id, item: showing.item.id)
        let duration = showing.item.duration
        let playing = StoryViewerLook.playing(item, duration: duration, plays: plays)
        PageIndicator(
            count: showing.count,
            selection: showing.page,
            style: .segments(progress: StoryViewerLook.share(played: played.time(of: item), of: duration))
        )
        .task(id: playing) {
            guard let duration = playing.duration else { return }
            let ended = await StoryViewerLook.play(
                from: played.time(of: item),
                for: duration,
                stopwatch: clock.stopwatch()
            ) { time in
                withAnimation(StoryViewerLook.fillAnimation) {
                    played = StoryViewerLook.Played(item: item, time: time)
                }
            }
            if ended {
                played = StoryViewerLook.Played(item: item, time: duration, hasEnded: true)
            }
        }
        .onChange(of: item) {
            // Another item shows, whoever moved there: its time and its bar start afresh.
            played = StoryViewerLook.Played()
        }
        .onChange(of: played.hasEnded) { _, hasEnded in
            // Here, not in the wait, so the move starts from the stories and the position as they are now, and once;
            // by the item that ended, so bars the viewer left as it moved on, fading out, move nothing.
            if hasEnded, let ended = played.item {
                playedOut(ended)
            }
        }
    }
}
