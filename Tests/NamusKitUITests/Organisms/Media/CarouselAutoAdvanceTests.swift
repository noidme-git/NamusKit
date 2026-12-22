import NamusKitCore
import NamusKitTesting
import SwiftUI
import Testing
@testable import NamusKitUI

/// A carousel the app asks to move on by itself: each interval on the view's clock, with a button that pauses it, and
/// never while motion is reduced, VoiceOver or Switch Control runs, or a person has taken over.
@MainActor
struct CarouselAutoAdvanceTests {
    typealias Written = LogCoverageTests.Written

    /// A page of the carousels drawn here.
    struct Page: Identifiable {
        let id: String
    }

    static let pages = ["first", "second", "third"].map(Page.init)

    static func carousel(autoAdvance: Duration?, pages: [Page] = pages) -> some View {
        Carousel(String("Offers"), pages, selection: .constant(0), autoAdvance: autoAdvance) { page in
            Text(verbatim: page.id)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(width: 300, height: 200)
    }

    /// What VoiceOver hears of the button while the pages move on: "Pause".
    static let pauseButton = IconButton(
        title: Text(KitWords.pause),
        systemImage: "pause.fill",
        style: .borderless,
        role: nil
    ) {}.accessibility
    /// What VoiceOver hears of the button once they're stopped: "Play".
    static let playButton = IconButton(
        title: Text(KitWords.play),
        systemImage: "play.fill",
        style: .borderless,
        role: nil
    ) {}.accessibility

    static func advance(
        interval: Duration? = .seconds(5),
        count: Int = 3,
        stop: CarouselStop? = nil,
        reducesMotion: Bool = false,
        isAssistiveTechnologyRunning: Bool = false
    ) -> CarouselAdvance? {
        CarouselLook.advance(
            interval: interval,
            count: count,
            stop: stop,
            reducesMotion: reducesMotion,
            isAssistiveTechnologyRunning: isAssistiveTechnologyRunning
        )
    }

    @Test("It moves on only where asked, to another page; never under Reduce Motion, VoiceOver or Switch Control")
    func whenItMoves() {
        #expect(Self.advance() == .playing)
        #expect(Self.advance(interval: nil) == nil, "off by default")
        #expect(Self.advance(interval: .zero) == nil, "no time between pages is none")
        #expect(Self.advance(count: 1) == nil, "one page has nowhere to go")
        #expect(Self.advance(count: 0) == nil)
        #expect(Self.advance(stop: .paused) == .stopped(.paused))
        #expect(Self.advance(stop: .swiped) == .stopped(.swiped))
        #expect(Self.advance(stop: .indicator) == .stopped(.indicator))
        #expect(Self.advance(reducesMotion: true) == .still)
        #expect(Self.advance(isAssistiveTechnologyRunning: true) == .still)
        #expect(Self.advance(stop: .paused, reducesMotion: true) == .still, "a setting holds it first")
    }

    @Test("Its button shows Pause while it moves, Play once a person stopped it, and none while it never moves")
    func button() {
        #expect(CarouselLook.isPlaying(.playing) == true)
        #expect(CarouselLook.isPlaying(.stopped(.swiped)) == false)
        #expect(CarouselLook.isPlaying(.stopped(.paused)) == false)
        #expect(CarouselLook.isPlaying(.still) == nil)
        #expect(CarouselLook.isPlaying(nil) == nil)
    }

    @Test("It waits only while it moves on, at least half of it shows and its app is in front; each change restarts it")
    func timer() {
        func timer(_ advance: CarouselAdvance?, isShowing: Bool = true) -> CarouselTimer {
            CarouselLook.timer(page: 1, count: 3, interval: .seconds(5), advance: advance, isShowing: isShowing)
        }
        #expect(timer(.playing) == CarouselTimer(page: 1, count: 3, interval: .seconds(5)))
        #expect(timer(.playing, isShowing: false).interval == nil, "out of sight, it waits for nothing")
        #expect(CarouselLook.isShowing(isInView: true, scenePhase: .active))
        #expect(!CarouselLook.isShowing(isInView: false, scenePhase: .active), "less than half in its scroll view")
        #expect(!CarouselLook.isShowing(isInView: true, scenePhase: .background), "the app in the background")
        #expect(!CarouselLook.isShowing(isInView: true, scenePhase: .inactive), "behind the app switcher")
        #expect(timer(.stopped(.paused)).interval == nil)
        #expect(timer(.still).interval == nil)
        #expect(timer(nil).interval == nil)
    }

    @Test("It moves to the next page, and from the last back to the first")
    func nextPage() {
        #expect(CarouselLook.next(after: 0, count: 3) == 1)
        #expect(CarouselLook.next(after: 1, count: 3) == 2)
        #expect(CarouselLook.next(after: 2, count: 3) == 0, "it loops")
        #expect(CarouselLook.next(after: 7, count: 3) == 0, "from past the end, the first")
        #expect(CarouselLook.next(after: 0, count: 0) == 0)
    }

    @Test("It waits exactly its interval on the clock before moving; a wait cut short moves nothing")
    func waitsOnTheClock() async {
        let clock = ManualClock()
        let wait = Task { await CarouselLook.waitToAdvance(.seconds(5), stopwatch: Stopwatch(clock)) }
        await clock.waitForSleepers(count: 1)
        #expect(clock.nextDeadline == TestInstant(offset: .seconds(5)))
        clock.advance(by: .seconds(5))
        #expect(await wait.value)
        let cancelled = Task { await CarouselLook.waitToAdvance(.seconds(5), stopwatch: Stopwatch(clock)) }
        await clock.waitForSleepers(count: 1)
        cancelled.cancel()
        #expect(await !cancelled.value)
    }

    @Test("Pause stops it until Play, each written at info; the state it's in is written at debug as it changes")
    func pauseAndPlay() {
        let log = ComponentLog()
        let stop = HeldValue<CarouselStop?>(nil)
        let events = CarouselEvents(log: log.log)
        CarouselLook.togglePlaying(stop.binding, events: events)
        #expect(stop.value == .paused)
        CarouselLook.togglePlaying(stop.binding, events: events)
        #expect(stop.value == nil)
        #expect(log.written == [Written(.info, "paused"), Written(.info, "played")])
        #expect(log.sink.entries.allSatisfy { $0.category == CarouselEvents.category })
        events.autoAdvance(.playing)
        events.autoAdvance(.stopped(.paused))
        events.autoAdvance(.stopped(.indicator))
        events.autoAdvance(.still)
        #expect(log.written.suffix(4) == [
            Written(.debug, "autoAdvance isOn=true"),
            Written(.debug, "autoAdvance isOn=false reason=paused"),
            Written(.debug, "autoAdvance isOn=false reason=indicator"),
            Written(.debug, "autoAdvance isOn=false reason=settings")
        ], "never which setting")
    }

    @Test("A swipe or the indicator stops it for good, until Play: the first stop is the one kept")
    func personTakesOver() {
        let stop = HeldValue<CarouselStop?>(nil)
        CarouselLook.stop(.swiped, stop.binding)
        CarouselLook.stop(.indicator, stop.binding)
        #expect(stop.value == .swiped)
        CarouselLook.togglePlaying(stop.binding, events: CarouselEvents(log: .disabled))
        #expect(stop.value == nil, "Play moves it on again")
    }

    @Test("A page a person picks on the indicator stops it, and the carousel still goes to that page")
    func indicatorStops() {
        let selection = HeldValue(0)
        let stop = HeldValue<CarouselStop?>(nil)
        let indicator = CarouselLook.indicatorSelection(selection.binding, stop: stop.binding)
        #expect(indicator.wrappedValue == 0)
        selection.value = 1
        #expect(indicator.wrappedValue == 1, "the app's moves show, and stop nothing")
        #expect(stop.value == nil)
        indicator.wrappedValue = 2
        #expect(selection.value == 2)
        #expect(stop.value == .indicator)
    }

    @Test("Its button reads Pause, first among the carousel's parts; without auto-advance there's none")
    func pauseButtonReading() {
        let moving = AppliedAccessibilityReading.values(in: Self.carousel(autoAdvance: .seconds(5)))
        #expect(moving.contains(Self.pauseButton))
        #expect(moving.contains(CarouselLook.controlAccessibility), "read before the pages and the indicator")
        #expect(CarouselLook.controlAccessibility.sortPriority > 0)
        let still = AppliedAccessibilityReading.values(in: Self.carousel(autoAdvance: nil))
        #expect(!still.contains(Self.pauseButton) && !still.contains(Self.playButton))
        #expect(!still.contains(CarouselLook.controlAccessibility))
        let onePage = AppliedAccessibilityReading.values(
            in: Self.carousel(autoAdvance: .seconds(5), pages: [Self.pages[0]])
        )
        #expect(!onePage.contains(Self.pauseButton))
        // Under Reduce Motion it never moves, so there's nothing to pause.
        let reduced = AppliedAccessibilityReading.values(
            in: Self.carousel(autoAdvance: .seconds(5)).environment(\.forcedAccessibility, .reducesMotion)
        )
        #expect(!reduced.contains(Self.pauseButton) && !reduced.contains(Self.playButton))
    }

    @Test("Activating Pause stops it and shows Play, written as a person's pause")
    func activatingPause() async throws {
        let log = ComponentLog()
        let carousel = DrawnAccessibility(Self.carousel(autoAdvance: .seconds(5)).log(log.log))
        try carousel.activate { $0 == Self.pauseButton }
        // The pause changes the carousel's state, which a yield lets the next drawing show.
        for _ in 0..<20 where !carousel.applied.contains(Self.playButton) {
            await Task.yield()
            carousel.redraw()
        }
        #expect(carousel.applied.contains(Self.playButton))
        #expect(!carousel.applied.contains(Self.pauseButton))
        let written = log.sink.entries.filter { $0.category == CarouselEvents.category }.map { Written($0) }
        #expect(written.contains(Written(.info, "paused")))
        #expect(written.contains(Written(.debug, "autoAdvance isOn=false reason=paused")))
    }

    @Test("Shown, it writes that it moves on by itself, or why it doesn't; without auto-advance, nothing of it")
    func writtenAsShown() {
        func written(_ view: some View) -> [Written] {
            let log = ComponentLog()
            _ = Stage(view.log(log.log))
            return log.sink.entries.filter { $0.category == CarouselEvents.category }.map { Written($0) }
        }
        #expect(written(Self.carousel(autoAdvance: .seconds(5))) == [Written(.debug, "autoAdvance isOn=true")])
        #expect(written(Self.carousel(autoAdvance: .seconds(5)).environment(\.forcedAccessibility, .reducesMotion))
            == [Written(.debug, "autoAdvance isOn=false reason=settings")])
        #expect(written(Self.carousel(autoAdvance: nil)).isEmpty)
    }

    @Test(
        "Its button sits at the indicator's leading side, the indicator still centred, in every theme and direction",
        arguments: Theme.Family.allCases, ComponentDirection.directions
    )
    func buttonAtTheLeadingSide(family: Theme.Family, direction: LayoutDirection) throws {
        let moving = try ComponentDirection.draw(
            Self.carousel(autoAdvance: .seconds(5)),
            in: family,
            direction: direction
        )
        let still = try ComponentDirection.draw(Self.carousel(autoAdvance: nil), in: family, direction: direction)
        let changed = (0..<moving.width).filter { column in
            (0..<moving.height).contains { row in
                moving.colour(column: column, row: row) != still.colour(column: column, row: row)
            }
        }
        let first = try #require(changed.first, "\(family), \(direction): the button draws")
        let last = try #require(changed.last)
        // The carousel is 300 points wide inside an 8-point margin, at two pixels a point.
        let middle = Double(8 + 150) * 2
        let isLeft = Double(first + last) / 2 < middle
        #expect(isLeft == (direction == .leftToRight), "\(family), \(direction): \(first)...\(last)")
    }

    @Test(
        "At every text size it keeps inside a narrow screen, its button and its indicator",
        arguments: ScriptRenderingTests.textSizes
    )
    func largest(textSize: DynamicTypeSize) throws {
        try ComponentScripts.expectInside(
            Carousel(String("Offers"), Self.pages, selection: .constant(0), autoAdvance: .seconds(5)) { page in
                Text(verbatim: page.id)
                    .frame(maxWidth: .infinity, minHeight: 120)
            },
            textSize: textSize,
            width: ComponentScripts.narrowWidth
        )
    }
}
