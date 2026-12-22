import NamusKitCore
import SwiftUI

/// Which page of several shows: a dot for each page, or a bar for each page that fills as the page plays, such as the
/// updates someone posted or a profile's photos.
///
/// ```swift
/// @State private var page = 0
///
/// PageIndicator(count: photos.count, selection: $page)
/// PageIndicator(count: updates.count, selection: $update, style: .segments(progress: playback))
/// ```
///
/// A tap beside the current page steps one page toward the tap, as the system's page control does, since a dot is
/// smaller than a fingertip; a drag across the row scrubs to the page under the finger, among the dots shown as the
/// drag began, so the row never moves under a finger that hasn't. A drag that goes up or down first scrolls the screen
/// and leaves the page alone. With dots, the current
/// page's dot is filled in its tone and the others are rings, so the page shows by shape as well as colour; past seven
/// pages (``PageIndicatorTokens/maximumVisibleDots``) only the dots around the current page show, and the ones at the
/// ends are smaller, saying there's more. With segments, the pages before the current one are full, the current one
/// fills to `progress`, the share of it the app has played, and the ones after are empty. A single page, or none,
/// draws nothing. Each page a person moves the indicator to plays the theme's selection haptic; a page the app moves
/// to, as people swipe the pages themselves or segments play on, plays none, as with the system's page control. The
/// selection is the page's index, from 0; one outside the pages shows as the nearest end.
///
/// VoiceOver reads it as one adjustable element, "Page, 2 of 6", and a swipe up or down goes to the next or the page
/// before; a double tap does nothing. Voice Control answers to "Page". A hardware keyboard and Full Keyboard Access
/// reach it, showing the theme's focus ring, and the arrow keys move it, mirrored in right-to-left languages, where the
/// first page is on the right; the row takes taps over at least ``HitArea/minimumSize`` in each direction.
///
/// It writes to the log under "ui.page-indicator": at debug, each change of page, by a person or by the app; at info,
/// each page a person goes to, with how (a tap, a scrub, VoiceOver, the keyboard). It writes page indexes,
/// never what's on them.
///
/// Don't use it as the only way between pages: let people swipe the pages themselves too. Don't use it for the steps
/// of a task: that's ``StepProgress``.
///
/// - Made of: an ``IndicatorDot`` for each page shown, or a filled track for each page, in a row the theme spaces.
/// - Used by: ``Carousel``, ``OnboardingTemplate``, ``StoryViewer``'s item bars, and an app's photo pagers and
///   onboarding pages.
public struct PageIndicator: View {
    /// How the pages are drawn.
    public enum Style: Sendable, Hashable {
        /// A dot for each page, the current one filled.
        case dots
        /// A bar for each page: the ones before the current one full, the current one filled by `progress`, from 0
        /// to 1, and the rest empty.
        case segments(progress: Double)
    }

    private let count: Int
    private let selection: Binding<Int>
    private let style: Style

    /// Creates a page indicator.
    ///
    /// - Parameters:
    ///   - count: How many pages there are; one or none draws nothing.
    ///   - selection: The current page's index, from 0.
    ///   - style: Dots, the default, or segments that fill as each page plays.
    public init(count: Int, selection: Binding<Int>, style: Style = .dots) {
        self.count = max(count, 0)
        self.selection = selection
        self.style = style
    }

    @Environment(\.resolvedTheme) private var theme
    @Environment(\.isEnabled) private var isEnabled
    @EnvironmentLog private var log
    @State private var moves = PositionMoves()

    /// The page shown as current: the selection, kept within the pages.
    private var page: Int {
        PageIndicatorLook.clamped(selection.wrappedValue, count: count)
    }

    /// The indicator, or nothing for a single page.
    public var body: some View {
        if count > 1 {
            let tokens = theme.components.pageIndicator
            let window = PageWindow(count: count, page: page, maximum: tokens.resolvedMaximumVisibleDots)
            HStack(spacing: tokens.spacing(in: theme)) {
                switch style {
                case .dots:
                    ForEach(window.pages, id: \.self) { index in
                        IndicatorDot(
                            isActive: index == page,
                            tone: tokens.resolvedTone,
                            size: window.isEdge(index) ? .small : tokens.dotSize ?? .regular
                        )
                    }
                case .segments(let progress):
                    ForEach(0..<count, id: \.self) { index in
                        FilledTrack(
                            filled: 0...PageIndicatorLook.share(of: index, page: page, progress: progress),
                            tone: tokens.resolvedTone
                        )
                    }
                }
            }
            .padding(.vertical, theme.spacing.xSmall)
            .takesPositionTouches(
                PageIndicatorLook.shownPages(
                    count: count,
                    page: page,
                    style: style,
                    maximum: tokens.resolvedMaximumVisibleDots
                ),
                current: page,
                tapped: tapped,
                scrubbed: scrubbed,
                ended: scrubEnded
            )
            .steppedByArrowKeys(isEnabled: isEnabled, in: PageIndicatorLook.focusShape(in: theme)) { direction in
                step(direction, source: .keyboard)
            }
            .viewAccessibility(PageIndicatorLook.accessibility(page: page, count: count)) { (action: Action) in
                if case .step(let direction) = action {
                    step(direction, source: .accessibility)
                }
            }
            .haptic(.selection, trigger: moves)
            .animation(theme.motion.animation(.quick), value: page)
            .onChange(of: page) { _, page in
                PageIndicatorEvents(log: log).changed(to: page)
            }
        }
    }

    /// What an accessibility action asks of the indicator.
    private typealias Action = PageIndicatorLook.Action

    /// A tap over the page at `tapped`: one page toward it, or nothing on the current page.
    private func tapped(_ tapped: Int) {
        let next = PageIndicatorLook.pageAfterTap(on: tapped, current: page)
        guard next != page else { return }
        Self.go(selection, to: next, source: .tap, events: PageIndicatorEvents(log: log), moves: &moves)
    }

    /// A drag across the row passed over the page at `page`: the indicator follows the finger.
    private func scrubbed(_ page: Int) {
        moves.move(selection, to: page)
    }

    /// A drag across the row ended: the page it ended on is the one the person went to, unless it's where they began.
    private func scrubEnded(_ scrub: PositionScrub.Ended) {
        guard scrub.to != scrub.from else { return }
        Self.go(selection, to: scrub.to, source: .scrub, events: PageIndicatorEvents(log: log), moves: &moves)
    }

    /// Goes a page in `direction`, from VoiceOver or the keyboard.
    private func step(_ direction: StepDirection, source: PageIndicatorEvents.Source) {
        guard isEnabled else { return }
        let next = PositionInput.stepped(page, direction, in: 0...(count - 1))
        guard next != page else { return }
        Self.go(selection, to: next, source: source, events: PageIndicatorEvents(log: log), moves: &moves)
    }

    /// What a person going to a page does: writes the page and how they went to it to `events`, then sets
    /// `selection` to it, counting a move in `moves` for the haptic where that changes it.
    static func go(
        _ selection: Binding<Int>,
        to page: Int,
        source: PageIndicatorEvents.Source,
        events: PageIndicatorEvents,
        moves: inout PositionMoves
    ) {
        events.went(to: page, source: source)
        moves.move(selection, to: page)
    }
}

/// The pages a page indicator shows dots for: all of them, or, past its most, a run of them around the current page,
/// the dots at its ends smaller where more pages lie beyond.
struct PageWindow: Equatable {
    /// The pages shown, by index.
    let pages: ClosedRange<Int>
    /// How many pages there are.
    let count: Int

    /// The window of `count` pages, at most `maximum` of them, around `page`: centred on it where it can be, and
    /// against the first or last page near them.
    init(count: Int, page: Int, maximum: Int) {
        self.count = max(count, 1)
        let shown = min(self.count, max(maximum, 1))
        let page = min(max(page, 0), self.count - 1)
        let start = min(max(page - shown / 2, 0), self.count - shown)
        pages = start...(start + shown - 1)
    }

    /// Whether `index` is at an end of the window with more pages beyond it, so its dot is drawn small.
    func isEdge(_ index: Int) -> Bool {
        let hasMoreBefore = index == pages.lowerBound && pages.lowerBound > 0
        let hasMoreAfter = index == pages.upperBound && pages.upperBound < count - 1
        return hasMoreBefore || hasMoreAfter
    }
}

/// A page indicator's rules and what VoiceOver hears of it: pure value code, which writes nothing to the log.
enum PageIndicatorLook {
    /// What an accessibility action asks of a page indicator.
    enum Action: Hashable, Sendable {
        /// A swipe up or down: the next page or the one before.
        case step(StepDirection)
        /// A double tap: nothing.
        case activate
    }

    /// The shape the focus ring follows around the control: the theme's small controls'.
    static func focusShape(in theme: ResolvedTheme) -> SurfaceShape {
        theme.corners.smallControl
    }

    /// The pages a row in `style` shows while `page` of `count` is current, first at the leading edge: the dots'
    /// window, at most `maximum` of them, or every bar.
    static func shownPages(count: Int, page: Int, style: PageIndicator.Style, maximum: Int) -> ClosedRange<Int> {
        switch style {
        case .dots: PageWindow(count: count, page: page, maximum: maximum).pages
        case .segments: 0...max(count - 1, 0)
        }
    }

    /// The page a tap over the page at `tapped` goes to while `current` shows: one page toward it, as the system's page
    /// control steps, or `current` for a tap on it.
    static func pageAfterTap(on tapped: Int, current: Int) -> Int {
        if tapped > current { return current + 1 }
        if tapped < current { return current - 1 }
        return current
    }

    /// `page` kept within `count` pages; 0 with none.
    static func clamped(_ page: Int, count: Int) -> Int {
        min(max(page, 0), max(count - 1, 0))
    }

    /// How full the bar of page `index` is while `page` is current and has played `progress`: full before it, the
    /// progress for it, from 0 to 1, and empty after it.
    static func share(of index: Int, page: Int, progress: Double) -> Double {
        if index < page { return 1 }
        if index > page { return 0 }
        return progress.shownFraction ?? 0
    }

    /// "Page": what VoiceOver calls a page indicator, and the name Voice Control answers to.
    static var label: ViewAccessibility.Words {
        .kit(LocalizedStringResource(
            "page-indicator.name",
            defaultValue: "Page",
            bundle: #bundle,
            comment: "VoiceOver's name for the dots that show which page of several shows; its value is 2 of 6."
        ))
    }

    /// What VoiceOver hears of an indicator at `page` of `count`: one adjustable element, "Page", then "2 of 6"; a
    /// swipe moves it, and a double tap does nothing. The row inside it takes the taps, over at least the minimum area
    /// (``PositionInputLook/target``).
    static func accessibility(page: Int, count: Int) -> ViewAccessibility {
        ViewAccessibility(
            element: .ignoringParts,
            label: .words(label),
            value: .kit(PositionWords.ofTotal(page + 1, count)),
            activation: ViewAccessibility.ActionValue(Action.activate),
            adjustment: ViewAccessibility.Adjustment(
                increment: Action.step(.increment),
                decrement: Action.step(.decrement)
            ),
            inputLabels: [label]
        )
    }
}

/// What a page indicator writes to the log, under "ui.page-indicator": each change of page, and each page a person
/// goes to, with how. Page indexes only, never what's on them.
struct PageIndicatorEvents {
    /// How a person went to a page.
    enum Source: String, CaseIterable {
        /// A tap beside the current page, which steps one page toward it.
        case tap
        /// A drag across the row.
        case scrub
        /// A swipe in VoiceOver.
        case accessibility
        /// An arrow key.
        case keyboard
    }

    private let log: Log

    /// The category its entries carry.
    static let category = "ui.page-indicator"

    /// Events written to `log`, under the page indicator's category.
    init(log: Log) {
        self.log = log.component(Self.category)
    }

    /// The current page changed to `page`, by a person or by the app.
    func changed(to page: Int) {
        log.debug("pageChanged page=\(page)")
    }

    /// A person went to `page`: a tap stepping to it, a scrub ending on it, or a step.
    func went(to page: Int, source: Source) {
        switch source {
        case .tap: log.info("dotTapped page=\(page)")
        case .scrub: log.info("scrubbed page=\(page)")
        case .accessibility, .keyboard: log.info("adjusted page=\(page) source=\(name: source)")
        }
    }
}

#Preview("Page indicator") {
    ThemesPreview {
        PageIndicator(count: 5, selection: .constant(1))
        PageIndicator(count: 12, selection: .constant(6))
        PageIndicator(count: 4, selection: .constant(1), style: .segments(progress: 0.4))
            .frame(width: 200)
        PageIndicator(count: 1, selection: .constant(0))
    }
}
