import NamusKitCore
import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI

@MainActor
struct RatingPickerTests {
    @Test("A tap on a star sets it; a tap on the star already chosen clears the rating")
    func tapping() {
        #expect(RatingPickerLook.ratingAfterTap(on: 4, current: 2) == 4)
        #expect(RatingPickerLook.ratingAfterTap(on: 2, current: 2) == 0)
        #expect(RatingPickerLook.ratingAfterTap(on: 1, current: 0) == 1)
    }

    @Test("A rating outside the stars shows as the nearest end")
    func clamping() {
        #expect(RatingPickerLook.clamped(-2, maximum: 5) == 0)
        #expect(RatingPickerLook.clamped(9, maximum: 5) == 5)
        #expect(RatingPickerLook.clamped(3, maximum: 5) == 3)
    }

    @Test("VoiceOver hears \"Rating, 3 of 5\" or \"No rating\", adjustable, and Voice Control answers to its name")
    func words() {
        let rated = RatingPickerLook.accessibility(title: RatingPickerLook.defaultTitle, rating: 3, maximum: 5)
        #expect(rated.englishLabel == "Rating")
        #expect(rated.englishValue == "3 of 5")
        #expect(rated.element == .ignoringParts)
        #expect(rated.adjustment != nil)
        #expect(rated.activation?.value(as: RatingPickerLook.Action.self) == .activate)
        #expect(rated.inputLabels.map(\.english) == ["Rating"])
        let unrated = RatingPickerLook.accessibility(title: RatingPickerLook.defaultTitle, rating: 0, maximum: 5)
        #expect(unrated.englishValue == "No rating")
    }

    @Test("A picker given a title reads it in place of \"Rating\", and Voice Control answers to it")
    func titled() {
        let picker = RatingPicker(String("Delivery"), selection: .constant(2))
        let applied = AppliedAccessibilityReading.values(in: picker)
        let element = applied.first { $0.adjustment != nil }
        #expect(element?.label.words?.spokenEnglish == "Delivery")
        #expect(element?.inputLabels.first?.spokenEnglish == "Delivery")
    }

    @Test("A swipe moves the rating a star, and the swipe's action is a step, never a double tap")
    func adjustableActions() throws {
        let accessibility = RatingPickerLook.accessibility(title: RatingPickerLook.defaultTitle, rating: 3, maximum: 5)
        let adjustment = try #require(accessibility.adjustment)
        #expect(adjustment.increment.value(as: RatingPickerLook.Action.self) == .step(.increment))
        #expect(adjustment.decrement.value(as: RatingPickerLook.Action.self) == .step(.decrement))
    }

    @Test("A rating given writes it with how it was given; a cleared one writes that; one that stays writes nothing")
    func rateLogs() {
        let sink = InMemoryLogSink()
        let events = RatingPickerEvents(log: Log(category: "app", sink: sink, minimumLevel: .debug))
        events.personRated(4, from: 2, source: .drag)
        events.personRated(4, from: 4, source: .tap)
        events.personRated(0, from: 4, source: .keyboard)
        #expect(sink.entries.map(\.message) == ["rated value=4 source=drag", "cleared source=keyboard"])
        #expect(sink.entries.allSatisfy { $0.level == .info && $0.category == "ui.rating-picker" })
    }

    /// The haptic played on every change of the bound rating, so a saved rating loading buzzed as if a person rated.
    @Test("The haptic counts only the ratings a person moves to, never one the app sets or one already shown")
    func hapticFollowsThePerson() {
        let rating = HeldValue(0)
        var moves = PositionMoves()
        // The app loads a saved rating: the binding changes, and nothing a person did moves the haptic.
        rating.value = 4
        #expect(moves.count == 0)
        // A person taps the second star: the rating moves, and the haptic with it.
        moves.move(rating.binding, to: 2)
        #expect(rating.value == 2)
        #expect(moves.count == 1)
        // A drag sets each star as it passes; as it ends on the star it shows, nothing more plays.
        moves.move(rating.binding, to: 3)
        moves.move(rating.binding, to: 3)
        #expect(rating.value == 3)
        #expect(moves.count == 2)
    }

    /// The old test compared the ring's shape with the one line that returns it, so nothing showed the ring drew.
    @Test("With keyboard focus the picker draws the theme's focus ring; without it, none")
    func focusRing() throws {
        func ringPixels(isFocused: Bool) throws -> Int {
            let view = RatingPicker(selection: .constant(2))
                .forcingAccessibility(isFocused ? .keyboardFocus : [])
                .padding(4)
                .theme(.solid)
                .environment(\.colorScheme, .light)
            let pixels = try #require(OffscreenDrawing.image(of: view, scale: 2).flatMap(Pixels.init))
            let ring = FocusRingLook.color(in: Theme.solid.palette(for: .light), borders: Theme.solid.borders)
            return pixels.count(of: ring, inColumns: 0..<pixels.width)
        }
        // The stars are warning's amber, so any pixel in the ring's colour is the ring's.
        #expect(Theme.solid.borders.focusTone != RatingPickerTokens().resolvedTone)
        #expect(try ringPixels(isFocused: true) > 0)
        #expect(try ringPixels(isFocused: false) == 0)
    }

    /// The stars were as wide as their symbols, about 32 points with their spacing, so a tap often took the next.
    @Test("Each star takes taps over at least the minimum width, and the row over the minimum area")
    func starWidth() throws {
        let picker = RatingPicker(selection: .constant(3)).theme(.solid)
        let image = try #require(OffscreenDrawing.image(of: picker, scale: 1))
        #expect(CGFloat(image.width) >= HitArea.minimumSize * 5)
        let applied = AppliedAccessibilityReading.values(in: RatingPicker(selection: .constant(3)))
        // The area goes on the row the gestures are attached to, not on the element around it, where it took none.
        #expect(applied.contains(PositionInputLook.target))
        #expect(applied.filter { $0.adjustment != nil }.allSatisfy { $0.minimumHitSide == nil })
    }

    @Test(
        "The chosen stars fill from the leading edge: the left, or the right right to left, in every theme",
        arguments: Theme.Family.allCases
    )
    func mirrors(family: Theme.Family) throws {
        for direction in [LayoutDirection.leftToRight, .rightToLeft] {
            let fill = family.theme.palette(for: .light).warning.text
            let view = RatingPicker(selection: .constant(1))
                .theme(family.theme)
                .environment(\.colorScheme, .light)
                .environment(\.layoutDirection, direction)
                .environment(\._accessibilityReduceTransparency, true)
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

    @Test("Its tokens change the theme's for it alone, and the log names it when a part of the app overrides it")
    func tokens() {
        let base = RatingPickerTokens(spacing: 2, symbolSize: .display)
        let merged = base.overridden(by: RatingPickerTokens(tone: .accent))
        #expect(merged == RatingPickerTokens(spacing: 2, symbolSize: .display, tone: .accent))
        #expect(RatingPickerTokens().resolvedTone == .warning)
        #expect(RatingPickerTokens().resolvedSymbolSize == .input)
        let components = Theme.Components(ratingPicker: RatingPickerTokens(tone: .accent))
        #expect(components.overriddenNames == ["ratingPicker"])
    }
}
