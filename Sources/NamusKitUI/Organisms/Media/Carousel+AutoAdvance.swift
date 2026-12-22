import NamusKitCore
import SwiftUI

/// Whether a carousel's pages move on by themselves now, and why not where they don't.
enum CarouselAdvance: Hashable, Sendable {
    /// They move on, each interval.
    case playing
    /// A person stopped them, and they stay where the person left them until Play.
    case stopped(CarouselStop)
    /// A setting holds them still: Reduce Motion, or VoiceOver or Switch Control, which would lose its place as they
    /// move.
    case still
}

/// What stopped a carousel's pages from moving on by themselves: always a person.
enum CarouselStop: Hashable, Sendable, CaseIterable {
    /// The Pause button.
    case paused
    /// A swipe across the pages.
    case swiped
    /// A move on the indicator: a tap, a drag, the arrow keys or VoiceOver's swipe.
    case indicator
}

/// What a carousel's wait for its next page hangs on: a change of any starts the wait again.
struct CarouselTimer: Hashable {
    /// The page shown.
    let page: Int
    /// How many pages there are.
    let count: Int
    /// How long to wait; nil while the pages don't move on by themselves.
    let interval: Duration?
}

extension CarouselLook {
    /// Whether pages that move on by themselves each `interval`, where it's given and longer than nothing, among
    /// `count` pages, move on now: nil where they never do, without an interval or with fewer than two pages. A setting
    /// holds them still first, `reducesMotion` or `isAssistiveTechnologyRunning` (VoiceOver or Switch Control), so
    /// nothing a person did starts them then; then a person's `stop`; otherwise they move on.
    static func advance(
        interval: Duration?,
        count: Int,
        stop: CarouselStop?,
        reducesMotion: Bool,
        isAssistiveTechnologyRunning: Bool
    ) -> CarouselAdvance? {
        guard let interval, interval > .zero, count > 1 else { return nil }
        if reducesMotion || isAssistiveTechnologyRunning {
            return .still
        }
        return stop.map(CarouselAdvance.stopped) ?? .playing
    }

    /// The page after `page` among `count` pages: from the last, the first again.
    static func next(after page: Int, count: Int) -> Int {
        guard count > 0, page + 1 < count else { return 0 }
        return max(page + 1, 0)
    }

    /// Whether a carousel shows to the person, so its pages may move on: at least half of it in its scroll view,
    /// `isInView`, in the scene in front of them, at `scenePhase`; not in the background or behind the app switcher,
    /// nor outside any scene, which reads as the background.
    static func isShowing(isInView: Bool, scenePhase: ScenePhase) -> Bool {
        isInView && scenePhase == .active
    }

    /// The wait for the next page while the carousel shows `page` of `count` and moves on `advance`: `interval` while
    /// it moves on by itself and ``isShowing(isInView:scenePhase:)``, and none otherwise.
    static func timer(
        page: Int,
        count: Int,
        interval: Duration?,
        advance: CarouselAdvance?,
        isShowing: Bool
    ) -> CarouselTimer {
        CarouselTimer(page: page, count: count, interval: advance == .playing && isShowing ? interval : nil)
    }

    /// Waits `interval` on `stopwatch`: true once it has passed, false where the wait was cut short, as it is when
    /// the page, the pages or the carousel's state change first, or the carousel goes.
    static func waitToAdvance(_ interval: Duration, stopwatch: Stopwatch) async -> Bool {
        do {
            try await stopwatch.sleep(for: interval)
            return !Task.isCancelled
        } catch {
            return false
        }
    }

    /// What the Pause and Play button does: pauses pages that move on by themselves, or plays them again after any
    /// stop, and writes which at info.
    static func togglePlaying(_ stop: Binding<CarouselStop?>, events: CarouselEvents) {
        if stop.wrappedValue == nil {
            stop.wrappedValue = .paused
            events.paused()
        } else {
            stop.wrappedValue = nil
            events.played()
        }
    }

    /// Stops the pages for `reason`, where nothing stopped them yet: the first stop is the one kept.
    static func stop(_ reason: CarouselStop, _ stop: Binding<CarouselStop?>) {
        if stop.wrappedValue == nil {
            stop.wrappedValue = reason
        }
    }

    /// The selection the indicator moves: the carousel's own, where each page a person moves the indicator to stops
    /// the pages moving on by themselves first. The app's own moves never pass through it.
    static func indicatorSelection(_ selection: Binding<Int>, stop: Binding<CarouselStop?>) -> Binding<Int> {
        Binding {
            selection.wrappedValue
        } set: { page in
            Self.stop(.indicator, stop)
            selection.wrappedValue = page
        }
    }

    /// Whether the button shows the pages playing for `advance`: Pause while they move on, Play once a person stopped
    /// them, and no button where they never move, with no interval or while a setting holds them still.
    static func isPlaying(_ advance: CarouselAdvance?) -> Bool? {
        switch advance {
        case .playing: true
        case .stopped: false
        case .still, nil: nil
        }
    }

    /// What VoiceOver hears of the Pause and Play button, beyond its name: it's read first among the carousel's parts,
    /// before the pages that move.
    static let controlAccessibility = ViewAccessibility(sortPriority: 1)
}

/// The row under a carousel's pages: the indicator, and, where the pages move on by themselves, the button that pauses
/// and plays them, at the row's leading end, the indicator kept in the middle and clear of it.
///
/// - Made of: a ``PageIndicator``, and a play and pause button: an ``IconButton``.
/// - Used by: ``Carousel``.
struct CarouselIndicatorRow: View {
    let count: Int
    let selection: Binding<Int>
    let style: PageIndicator.Style
    /// Whether the pages move on by themselves now, which the button shows; no button where it's nil.
    let isPlaying: Bool?
    /// What the button does.
    let toggle: () -> Void

    var body: some View {
        if let isPlaying {
            CarouselRowLayout {
                PlayPauseButton(isPlaying: isPlaying, backdrop: .content, play: toggle, pause: toggle)
                    .viewAccessibility(CarouselLook.controlAccessibility)
                PageIndicator(count: count, selection: selection, style: style)
            }
        } else {
            PageIndicator(count: count, selection: selection, style: style)
        }
    }
}

/// Lays out a carousel's row of two views: the button at the leading end, and the indicator in the middle of the
/// width, given the width left once the button's is kept clear on each side, so it stays in the middle and never under
/// the button; as tall as the taller, both centred down the row. A right-to-left layout mirrors it, the button at the
/// right.
private struct CarouselRowLayout: Layout {
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard subviews.count == 2 else { return .zero }
        let button = subviews[0].sizeThatFits(.unspecified)
        let width = proposal.width.flatMap { $0.isFinite ? $0 : nil }
        let indicator = subviews[1].sizeThatFits(
            ProposedViewSize(width: width.map { Self.middleWidth(of: $0, button: button.width) }, height: nil)
        )
        return CGSize(
            width: width ?? indicator.width + 2 * button.width,
            height: max(button.height, indicator.height)
        )
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard subviews.count == 2 else { return }
        let button = subviews[0].sizeThatFits(.unspecified)
        subviews[0].place(
            at: CGPoint(x: bounds.minX, y: bounds.midY),
            anchor: .leading,
            proposal: ProposedViewSize(button)
        )
        subviews[1].place(
            at: CGPoint(x: bounds.midX, y: bounds.midY),
            anchor: .center,
            proposal: ProposedViewSize(width: Self.middleWidth(of: bounds.width, button: button.width), height: nil)
        )
    }

    /// The width left in the middle of `width` once a button `button` wide is kept clear on each side.
    private static func middleWidth(of width: CGFloat, button: CGFloat) -> CGFloat {
        max(width - 2 * button, 0)
    }
}
