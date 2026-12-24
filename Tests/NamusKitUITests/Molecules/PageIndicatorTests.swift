import NamusKitCore
import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI

@MainActor
struct PageIndicatorTests {
    @Test("Up to its most, every page has a dot, none small")
    func allDots() {
        let window = PageWindow(count: 5, page: 2, maximum: 7)
        #expect(window.pages == 0...4)
        #expect(!window.pages.contains { window.isEdge($0) })
    }

    @Test("Past its most, the dots around the current page show, the ends small where more lie beyond")
    func windowed() {
        let middle = PageWindow(count: 12, page: 6, maximum: 7)
        #expect(middle.pages == 3...9)
        #expect(middle.isEdge(3) && middle.isEdge(9) && !middle.isEdge(6))
        let first = PageWindow(count: 12, page: 0, maximum: 7)
        #expect(first.pages == 0...6)
        #expect(!first.isEdge(0) && first.isEdge(6))
        let last = PageWindow(count: 12, page: 11, maximum: 7)
        #expect(last.pages == 5...11)
        #expect(last.isEdge(5) && !last.isEdge(11))
    }

    @Test("Its tokens never show fewer than three dots")
    func leastDots() {
        #expect(PageIndicatorTokens(maximumVisibleDots: 1).resolvedMaximumVisibleDots == 3)
        #expect(PageIndicatorTokens().resolvedMaximumVisibleDots == 7)
        #expect(PageIndicatorTokens().resolvedTone == .accent)
    }

    @Test("A segment is full before the current page, filled by its progress on it, and empty after")
    func segments() {
        #expect(PageIndicatorLook.share(of: 0, page: 2, progress: 0.4) == 1)
        #expect(PageIndicatorLook.share(of: 2, page: 2, progress: 0.4) == 0.4)
        #expect(PageIndicatorLook.share(of: 3, page: 2, progress: 0.4) == 0)
        #expect(PageIndicatorLook.share(of: 2, page: 2, progress: 7) == 1)
        #expect(PageIndicatorLook.share(of: 2, page: 2, progress: .nan) == 0)
    }

    @Test("VoiceOver hears \"Page, 2 of 6\", adjustable, and Voice Control answers to \"Page\"")
    func words() {
        let accessibility = PageIndicatorLook.accessibility(page: 1, count: 6)
        #expect(accessibility.englishLabel == "Page")
        #expect(accessibility.englishValue == "2 of 6")
        #expect(accessibility.adjustment?.increment.value(as: PageIndicatorLook.Action.self) == .step(.increment))
        #expect(accessibility.activation?.value(as: PageIndicatorLook.Action.self) == .activate)
        #expect(accessibility.inputLabels.map(\.english) == ["Page"])
        let applied = AppliedAccessibilityReading.values(in: PageIndicator(count: 6, selection: .constant(1)))
        #expect(applied.contains(accessibility))
    }

    @Test("A single page, or none, draws nothing and says nothing")
    func singlePage() {
        for count in [0, 1] {
            let view = PageIndicator(count: count, selection: .constant(0)).padding(1).theme(.solid)
            let image = OffscreenDrawing.image(of: view)
            #expect(image.flatMap(Pixels.init)?.hasVisiblePixels != true)
            let applied = AppliedAccessibilityReading.values(in: PageIndicator(count: count, selection: .constant(0)))
            #expect(applied.isEmpty)
        }
    }

    @Test("Going to a page writes how, then moves the selection")
    func goLogs() {
        let sink = InMemoryLogSink()
        let events = PageIndicatorEvents(log: Log(category: "app", sink: sink, minimumLevel: .debug))
        let page = HeldValue(0)
        var moves = PositionMoves()
        PageIndicator.go(page.binding, to: 2, source: .accessibility, events: events, moves: &moves)
        #expect(page.value == 2)
        #expect(sink.entries.map(\.message) == ["adjusted page=2 source=accessibility"])
        #expect(sink.entries.map(\.level) == [.info])
    }

    /// The haptic played on every change of the bound page, so swiping the pager or segments playing on buzzed on
    /// every page, which the system's page control never does.
    @Test("The haptic counts only the pages a person moves to, never the pages the app moves to")
    func hapticFollowsThePerson() {
        let events = PageIndicatorEvents(log: .disabled)
        let page = HeldValue(0)
        var moves = PositionMoves()
        // The pager swipes, or the segments play on: the app moves the page, and the haptic stays still.
        page.value = 1
        page.value = 2
        #expect(moves.count == 0)
        PageIndicator.go(page.binding, to: 3, source: .tap, events: events, moves: &moves)
        #expect(moves.count == 1)
        // A scrub moved the page as it passed each dot; ending where it shows plays nothing more.
        moves.move(page.binding, to: 4)
        PageIndicator.go(page.binding, to: 4, source: .scrub, events: events, moves: &moves)
        #expect(moves.count == 2)
    }

    /// The old test compared the ring's shape with the one line that returns it, so nothing showed the ring drew.
    @Test("With keyboard focus the indicator draws the theme's focus ring around its dots; without it, none")
    func focusRing() throws {
        func ringPixels(isFocused: Bool) throws -> Int {
            let view = PageIndicator(count: 5, selection: .constant(1))
                .forcingAccessibility(isFocused ? .keyboardFocus : [])
                .padding(4)
                .theme(.solid)
                .environment(\.colorScheme, .light)
            let pixels = try #require(OffscreenDrawing.image(of: view, scale: 2).flatMap(Pixels.init))
            let ring = FocusRingLook.color(in: Theme.solid.palette(for: .light), borders: Theme.solid.borders)
            return pixels.count(of: ring, inColumns: 0..<pixels.width)
        }
        // The current page's dot is in the accent too, so the ring shows as pixels the dots alone don't draw.
        #expect(try ringPixels(isFocused: true) > ringPixels(isFocused: false))
    }

    /// A dot is smaller than a fingertip, so a tap steps toward the side it lands on, as the system's page control
    /// does.
    @Test("A tap beside the current page steps one page toward it; a tap on it does nothing")
    func tapping() {
        #expect(PageIndicatorLook.pageAfterTap(on: 9, current: 6) == 7)
        #expect(PageIndicatorLook.pageAfterTap(on: 0, current: 6) == 5)
        #expect(PageIndicatorLook.pageAfterTap(on: 6, current: 6) == 6)
    }

    @Test("Touches map onto the dots shown, or onto every bar")
    func shownPages() {
        #expect(PageIndicatorLook.shownPages(count: 12, page: 6, style: .dots, maximum: 7) == 3...9)
        #expect(PageIndicatorLook.shownPages(count: 5, page: 4, style: .dots, maximum: 7) == 0...4)
        #expect(PageIndicatorLook.shownPages(count: 12, page: 6, style: .segments(progress: 0.5), maximum: 7) == 0...11)
    }

    @Test("The row takes taps over the minimum area, on the view its gestures are attached to")
    func hitArea() {
        let applied = AppliedAccessibilityReading.values(in: PageIndicator(count: 5, selection: .constant(1)))
        #expect(applied.contains(PositionInputLook.target))
        #expect(applied.filter { $0.adjustment != nil }.allSatisfy { $0.minimumHitSide == nil })
    }

    @Test(
        "The first page's dot is at the leading edge: the left, or the right right to left, in every theme",
        arguments: Theme.Family.allCases
    )
    func mirrors(family: Theme.Family) throws {
        for direction in [LayoutDirection.leftToRight, .rightToLeft] {
            let fill = family.theme.palette(for: .light).accent.text
            let view = PageIndicator(count: 5, selection: .constant(0))
                .theme(family.theme)
                .environment(\.colorScheme, .light)
                .environment(\.layoutDirection, direction)
            let image = try #require(OffscreenDrawing.image(of: view))
            let pixels = try #require(Pixels(image))
            let third = pixels.width / 3
            let left = pixels.count(of: fill, inColumns: 0..<third)
            let right = pixels.count(of: fill, inColumns: (pixels.width - third)..<pixels.width)
            if direction == .leftToRight {
                #expect(left > 0 && right == 0, "\(family)")
            } else {
                #expect(right > 0 && left == 0, "\(family)")
            }
        }
    }

    @Test(
        "With segments, the first page's bar fills at the leading edge: the left, or the right right to left",
        arguments: Theme.Family.allCases
    )
    func segmentsMirror(family: Theme.Family) throws {
        // The first page played through: its bar alone is filled, in the tone's text colour.
        let indicator = PageIndicator(count: 4, selection: .constant(0), style: .segments(progress: 1))
            .frame(width: 160)
        let fill = family.theme.palette(for: .light).accent.text
        for direction in ComponentDirection.directions {
            try ComponentDirection.expect(fill, isLeading: true, in: indicator, family: family, direction: direction)
        }
    }
}
