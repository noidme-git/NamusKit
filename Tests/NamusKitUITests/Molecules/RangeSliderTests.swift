import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

@MainActor
struct RangeSliderTests {
    static let price = FloatingPointFormatStyle<Double>.Currency(code: "INR")

    @Test("Values snap to the step within the bounds, and a value that isn't a number counts as the lowest")
    func snapping() {
        let scale = SliderScale(bounds: 0...10_000, step: 100)
        #expect(scale.snapped(1_049) == 1_000)
        #expect(scale.snapped(1_051) == 1_100)
        #expect(scale.snapped(-5) == 0)
        #expect(scale.snapped(12_000) == 10_000)
        #expect(scale.snapped(.nan) == 0)
        #expect(scale.share(of: 2_500) == 0.25)
        #expect(scale.value(atShare: 0.5) == 5_000)
        #expect(scale.value(atShare: 2) == 10_000)
        #expect(scale.value(1_000, movedBy: 3) == 1_300)
        #expect(SliderScale(bounds: 0...100, step: 0).value(10, movedBy: 1) == 11, "without a step, a hundredth")
        #expect(SliderScale(bounds: 0...100, step: -1).step == 0)
    }

    /// Steps counted from the lower bound never landed on an upper bound they don't divide: the slider stopped short of
    /// 12,449 at 12,400, and moving the lower thumb wrote 12,400 over the app's upper end.
    @Test("The upper bound is a stop where the steps don't land on it: a drag, a step and the lower thumb keep it")
    func upperBoundOffTheSteps() {
        let scale = SliderScale(bounds: 0...12_449, step: 100)
        #expect(scale.snapped(12_449) == 12_449)
        #expect(scale.snapped(12_430) == 12_449, "nearer the bound than the last whole step")
        #expect(scale.snapped(12_420) == 12_400)
        #expect(scale.value(atShare: 1) == 12_449)
        #expect(scale.value(12_400, movedBy: 1) == 12_449)
        #expect(scale.value(12_449, movedBy: -1) == 12_400, "one step down from the bound is the last whole step")
        #expect(scale.value(12_449, movedBy: -2) == 12_300)
        let range = HeldValue(0.0...12_449.0)
        RangeSliderSelection.range(range.binding).set(.lower, to: 2_000, in: scale)
        #expect(range.value == 2_000...12_449, "the lower thumb leaves the app's upper end where it was")
    }

    @Test("Steps of a binary fraction reach the upper bound exactly, with no second stop a hair below it")
    func fractionalSteps() {
        let scale = SliderScale(bounds: 0...0.9, step: 0.3)
        #expect(scale.snapped(0.9) == 0.9)
        #expect(scale.value(0.6, movedBy: 1) == 0.9)
        #expect(scale.value(0.9, movedBy: -1) == 0.6)
        #expect(scale.value(0.9, movedBy: 1) == 0.9, "a step past the bound stays at it")
    }

    @Test("The log's bands are the quarter of the range a value is in, never the value", arguments: [
        (0.0, 1), (2_499.0, 1), (2_500.0, 2), (7_600.0, 4), (10_000.0, 4)
    ])
    func bands(value: Double, band: Int) {
        #expect(SliderScale(bounds: 0...10_000, step: 100).band(of: value) == band)
    }

    @Test("A range's thumbs never pass each other, and a single value moves on its own")
    func thumbsStayApart() {
        let scale = SliderScale(bounds: 0...10_000, step: 100)
        let range = HeldValue(1_000.0...5_000.0)
        let selection = RangeSliderSelection.range(range.binding)
        selection.set(.lower, to: 7_000, in: scale)
        #expect(range.value == 5_000...5_000)
        selection.set(.upper, to: 2_000, in: scale)
        #expect(range.value == 5_000...5_000)
        selection.set(.upper, to: 9_050, in: scale)
        #expect(range.value == 5_000...9_100)
        let single = HeldValue(25.0)
        RangeSliderSelection.single(single.binding).set(.value, to: 140, in: SliderScale(bounds: 1...100, step: 1))
        #expect(single.value == 100)
        #expect(RangeSliderSelection.range(range.binding).thumbs == [.lower, .upper])
        #expect(RangeSliderSelection.single(single.binding).thumbs == [.value])
    }

    @Test("Touching thumbs, even both at a bound, part the way a drag goes: towards the lower bound the lower thumb")
    func touchingThumbsPart() {
        let scale = SliderScale(bounds: 0...10_000, step: 100)
        let range = HeldValue(10_000.0...10_000.0)
        let selection = RangeSliderSelection.range(range.binding)
        // Touching: the upper thumb, drawn over the lower, is the one grabbed.
        #expect(selection.thumb(forDragOf: .upper, movedBy: -0.1, in: scale) == .lower)
        #expect(selection.thumb(forDragOf: .upper, movedBy: 0.1, in: scale) == .upper)
        #expect(selection.thumb(forDragOf: .upper, movedBy: 0, in: scale) == nil, "no direction yet")
        #expect(selection.drag(nil, grabbed: .upper, movedBy: 0, in: scale) == nil)
        let drag = selection.drag(nil, grabbed: .upper, movedBy: -0.25, in: scale)
        #expect(drag == SliderDrag(grabbed: .upper, thumb: .lower, startShare: 1))
        if let drag {
            selection.set(drag.thumb, to: scale.value(atShare: drag.startShare - 0.25), in: scale)
        }
        #expect(range.value == 7_500...10_000, "the lower thumb left the upper bound")
        // The same drag goes on moving the thumb it picked, though the thumbs no longer touch.
        #expect(selection.drag(drag, grabbed: .upper, movedBy: -0.3, in: scale) == drag)
        // Apart, or at the lower bound with a drag upwards, a drag moves the thumb it went down on.
        #expect(selection.thumb(forDragOf: .lower, movedBy: 0.1, in: scale) == .lower)
        let atLowest = RangeSliderSelection.range(HeldValue(0.0...0.0).binding)
        #expect(atLowest.thumb(forDragOf: .upper, movedBy: 0.1, in: scale) == .upper)
        let single = HeldValue(50.0)
        #expect(RangeSliderSelection.single(single.binding).thumb(forDragOf: .value, movedBy: 0, in: scale) == .value)
    }

    @Test("A drag the system cancelled ends: it writes where the thumb settled, and the next drag starts from there")
    func cancelledDrag() throws {
        let log = ComponentLog()
        let range = HeldValue(2_000.0...8_000.0)
        let scale = SliderScale(bounds: 0...10_000, step: 100)
        let selection = RangeSliderSelection.range(range.binding)
        let cancelled = try #require(selection.drag(nil, grabbed: .upper, movedBy: -0.2, in: scale))
        #expect(cancelled.startShare == 0.8)
        selection.set(cancelled.thumb, to: scale.value(atShare: cancelled.startShare - 0.2), in: scale)
        selection.end(cancelled, isCancelled: true, in: scale, events: RangeSliderEvents(log: log.log))
        #expect(log.written == [
            LogCoverageTests.Written(.debug, "cancelled thumb=upper"),
            LogCoverageTests.Written(.info, "adjusted thumb=upper source=drag"),
            LogCoverageTests.Written(.debug, "settled lowerBand=1 upperBand=3")
        ])
        // Kept, the cancelled drag would measure the next one from where it began, and the thumb would jump there.
        #expect(selection.drag(cancelled, grabbed: .upper, movedBy: 0.1, in: scale) == cancelled)
        // Forgotten, as the slider does once it ends, the next drag starts from where the thumb is now.
        let next = try #require(selection.drag(nil, grabbed: .upper, movedBy: 0.1, in: scale))
        #expect(next.startShare == 0.6)
    }

    @Test("A drag let go of writes where the thumb settled, without a cancellation")
    func releasedDrag() throws {
        let log = ComponentLog()
        let single = HeldValue(40.0)
        let scale = SliderScale(bounds: 0...100, step: 1)
        let selection = RangeSliderSelection.single(single.binding)
        let drag = try #require(selection.drag(nil, grabbed: .value, movedBy: 0.1, in: scale))
        selection.set(drag.thumb, to: scale.value(atShare: drag.startShare + 0.05), in: scale)
        selection.end(drag, isCancelled: false, in: scale, events: RangeSliderEvents(log: log.log))
        #expect(log.written == [
            LogCoverageTests.Written(.info, "adjusted thumb=value source=drag"),
            LogCoverageTests.Written(.debug, "settled band=2")
        ])
    }

    @Test(
        "A drag moves a thumb by the share of the track it covers, towards the upper bound along the reading direction",
        arguments: ComponentDirection.directions
    )
    func dragShare(direction: LayoutDirection) {
        let towardsUpper: CGFloat = direction == .rightToLeft ? -50 : 50
        #expect(SliderScale.shareMoved(by: towardsUpper, along: 200, in: direction) == 0.25)
        #expect(SliderScale.shareMoved(by: -towardsUpper, along: 200, in: direction) == -0.25)
        #expect(SliderScale.shareMoved(by: 50, along: 0, in: direction) == 0, "a track with no length moves nothing")
    }

    @Test("VoiceOver reads each thumb by the title and which end it is, with its value in the app's format")
    func words() {
        let lower = AccessibilityWords(RangeSliderLook.thumbAccessibility(
            .lower, title: Text(verbatim: "Price"), value: 1_000, format: Self.price
        ))
        let formatted = Self.price.locale(Locale(identifier: "en_IN")).format(1_000)
        #expect(lower.label == "Price, minimum")
        #expect(lower.value == formatted)
        #expect(lower.inputLabels == ["Price, minimum"])
        let upper = AccessibilityWords(RangeSliderLook.thumbAccessibility(
            .upper, title: Text(verbatim: "Price"), value: 5_000, format: Self.price
        ))
        #expect(upper.label == "Price, maximum")
        #expect(upper.inputLabels == ["Price, maximum"])
        let single = AccessibilityWords(RangeSliderLook.thumbAccessibility(
            .value, title: Text(verbatim: "Distance"), value: 25, format: .number
        ))
        #expect(single.label == "Distance")
        #expect(single.value == "25")
    }

    /// A facet with no step fired the haptic on every frame of a drag.
    @Test("A value's change plays the selection haptic only on a scale with steps, never as a part of another control")
    func selectionHaptic() {
        #expect(RangeSliderLook.playsSelectionHaptic(on: SliderScale(bounds: 0...100, step: 1), isPart: false))
        #expect(!RangeSliderLook.playsSelectionHaptic(on: SliderScale(bounds: 0...100, step: 0), isPart: false))
        #expect(!RangeSliderLook.playsSelectionHaptic(on: SliderScale(bounds: 0...100, step: 1), isPart: true))
    }

    @Test("Each thumb is adjustable by a step up or down, and takes taps over the minimum area")
    func adjustable() throws {
        let thumb = RangeSliderLook.thumbAccessibility(.lower, title: Text(verbatim: "Age"), value: 25, format: .number)
        let adjustment = try #require(thumb.adjustment)
        #expect(adjustment.increment.value(as: StepDirection.self) == .increment)
        #expect(adjustment.decrement.value(as: StepDirection.self) == .decrement)
        #expect(thumb.minimumHitSide == HitArea.minimumSize)
        #expect(thumb.element == .ignoringParts)
    }

    @Test("A swipe or an arrow key moves a thumb one step and writes what moved and where it settled")
    func stepping() {
        let log = ComponentLog()
        let range = HeldValue(1_000.0...5_000.0)
        let scale = SliderScale(bounds: 0...10_000, step: 100)
        let events = RangeSliderEvents(log: log.log)
        let selection = RangeSliderSelection.range(range.binding)
        selection.step(.upper, by: 1, source: .accessibility, in: scale, events: events)
        #expect(range.value == 1_000...5_100)
        selection.step(.lower, by: -20, source: .keyboard, in: scale, events: events)
        #expect(range.value == 0...5_100)
        #expect(log.written == [
            LogCoverageTests.Written(.info, "adjusted thumb=upper source=accessibility"),
            LogCoverageTests.Written(.debug, "settled lowerBand=1 upperBand=3"),
            LogCoverageTests.Written(.info, "adjusted thumb=lower source=keyboard"),
            LogCoverageTests.Written(.debug, "settled lowerBand=1 upperBand=3")
        ])
    }

    @Test("As drawn, each thumb is its own adjustable element, and the values above the track are hidden")
    func drawn() {
        let slider = RangeSlider(
            Text(verbatim: "Price"),
            value: .constant(1_000.0...5_000.0),
            in: 0...10_000,
            step: 100,
            format: Self.price
        )
        .frame(width: 240)
        let applied = AppliedAccessibilityReading.values(in: slider)
        let words = applied.map(AccessibilityWords.init)
        #expect(words.contains { $0.label == "Price, minimum" })
        #expect(words.contains { $0.label == "Price, maximum" })
        #expect(applied.contains(.hidden))
    }

    @Test(
        "A thumb with the keyboard's focus draws the theme's ring; without it, none",
        arguments: Theme.Family.allCases
    )
    func focusRing(family: Theme.Family) throws {
        let palette = family.theme.palette(for: .light)
        let ring = FocusRingLook.color(in: palette, borders: family.theme.borders)
        func pixels(isFocused: Bool) throws -> Pixels {
            try ComponentDirection.draw(
                RangeSliderThumbFace(
                    isDragging: false,
                    isFocused: isFocused,
                    draggingScale: SliderMetrics.draggingScale
                ),
                in: family,
                direction: .leftToRight
            )
        }
        let focused = try pixels(isFocused: true)
        let unfocused = try pixels(isFocused: false)
        let ringed = focused.count(of: ring, inColumns: 0..<focused.width)
        #expect(ringed > unfocused.count(of: ring, inColumns: 0..<unfocused.width))
    }

    @Test(
        "The filled track starts at the leading end: the left left to right, the right right to left, in every theme",
        arguments: Theme.Family.allCases, ComponentDirection.directions
    )
    func rightToLeft(family: Theme.Family, direction: LayoutDirection) throws {
        let fill = TrackLook.fill(tone: .accent, isEnabled: true, in: family.theme.palette(for: .light))
        // Far enough apart that the fill shows clear of the thumbs: where the theme shows height, their shadows tint
        // the track next to them.
        let slider = RangeSlider(
            String("Price"),
            value: .constant(0...4_000),
            in: 0...10_000,
            step: 100,
            format: .number
        )
            .frame(width: 240)
        try ComponentDirection.expect(fill, isLeading: true, in: slider, family: family, direction: direction)
    }

    @Test(
        "A title in each script shows whole above the track on a narrow phone, at the default size and the largest",
        arguments: ScriptSample.all, ScriptRenderingTests.textSizes
    )
    func scripts(sample: ScriptSample, textSize: DynamicTypeSize) throws {
        try ComponentScripts.checkNarrowTitle(sample.title, textSize: textSize) { title in
            RangeSlider(title, value: .constant(1_000...5_000), in: 0...10_000, step: 100, format: .number)
        }
        try ComponentScripts.expectNativeDigits(
            RangeSlider(String(sample.label), value: .constant(17...77), in: 0...100, format: .number)
                .frame(width: ComponentScripts.narrowWidth),
            sample: sample,
            textSize: textSize
        )
    }

    @Test("Its tone, its values and its spacing come from its tokens, over the theme's")
    func tokens() {
        let theme = ResolvedTheme(theme: .solid, settings: .standard)
        let standard = RangeSliderMetrics(RangeSliderTokens(), in: theme)
        #expect(standard.tone == .accent)
        #expect(standard.showsValues)
        #expect(standard.spacing == theme.spacing.small)
        let custom = RangeSliderMetrics(RangeSliderTokens(tone: .success, showsValues: false), in: theme)
        #expect(custom.tone == .success)
        #expect(!custom.showsValues)
    }
}

/// What a slider writes where a tap or a step moved nothing.
extension RangeSliderTests {
    /// With a minimum distance of zero, a plain tap on a thumb ended as a drag, and wrote an adjustment at info.
    @Test("A tap on a thumb, or a drag back to where it began, writes no adjustment; a cancelled one only its cancel")
    func tapWritesNothing() throws {
        let log = ComponentLog()
        let scale = SliderScale(bounds: 0...100, step: 1)
        let selection = RangeSliderSelection.single(HeldValue(40.0).binding)
        let tap = try #require(selection.drag(nil, grabbed: .value, movedBy: 0, in: scale))
        selection.end(tap, isCancelled: false, in: scale, events: RangeSliderEvents(log: log.log))
        #expect(log.written.isEmpty)
        selection.end(tap, isCancelled: true, in: scale, events: RangeSliderEvents(log: log.log))
        #expect(log.written == [LogCoverageTests.Written(.debug, "cancelled thumb=value")])
    }

    @Test("A step at a bound, or against the other thumb, moves nothing and is written as refused at warning")
    func stepRefusedAtBound() {
        let log = ComponentLog()
        let events = RangeSliderEvents(log: log.log)
        let scale = SliderScale(bounds: 0...10_000, step: 100)
        let range = HeldValue(0.0...5_000.0)
        let selection = RangeSliderSelection.range(range.binding)
        selection.step(.lower, by: -1, source: .keyboard, in: scale, events: events)
        let touching = HeldValue(5_000.0...5_000.0)
        RangeSliderSelection.range(touching.binding)
            .step(.lower, by: 1, source: .accessibility, in: scale, events: events)
        let single = HeldValue(10_000.0)
        RangeSliderSelection.single(single.binding).step(.value, by: 1, source: .keyboard, in: scale, events: events)
        #expect(range.value == 0...5_000)
        #expect(touching.value == 5_000...5_000)
        #expect(single.value == 10_000)
        #expect(log.written == [
            LogCoverageTests.Written(.warning, "atMinimum thumb=lower"),
            LogCoverageTests.Written(.warning, "atMaximum thumb=lower"),
            LogCoverageTests.Written(.warning, "atMaximum thumb=value")
        ])
    }

    @Test("As a part of another control it shows no title or values, moves the part's steps, and says where it settled")
    func part() throws {
        let theme = ResolvedTheme(theme: .glass, settings: .standard)
        #expect(RangeSliderMetrics(RangeSliderTokens(), in: theme, isPart: false).showsValues)
        #expect(!RangeSliderMetrics(RangeSliderTokens(), in: theme, isPart: true).showsValues)
        #expect(!RangeSliderMetrics(RangeSliderTokens(showsValues: true), in: theme, isPart: true).showsValues)
        let value = HeldValue(10.0)
        var settled: [Double] = []
        let slider = RangeSlider(
            Text(verbatim: "Position"),
            value: value.binding,
            in: 0...60,
            step: 1,
            format: .number,
            part: RangeSliderPart(stepsPerMove: 5) { settled.append($0) }
        )
        let drawn = DrawnAccessibility(slider.frame(width: 240))
        try drawn.adjust(.increment)
        try drawn.adjust(.decrement)
        #expect(value.value == 10)
        #expect(settled == [15, 10])
        #expect(RangeSliderPart(stepsPerMove: 0) { _ in }.stepsPerMove == 1, "a move is at least a step")
    }
}

/// How much a dragged thumb grows: its tokens' scale, passed down to the thumb.
extension RangeSliderTests {
    /// How much a dragged thumb grows was the kit's own 1.15: no theme or part of an app could change it.
    @Test(
        "A dragged thumb grows by its tokens' scale, 1.15 without one, never shrinks, and the density doesn't touch it",
        arguments: Theme.Density.allCases
    )
    func draggingScale(density: Theme.Density) {
        func scale(_ tokens: RangeSliderTokens) -> CGFloat {
            var theme = Theme.solid
            theme.density = density
            return RangeSliderMetrics(tokens, in: ResolvedTheme(theme: theme, settings: .standard)).draggingScale
        }
        #expect(scale(RangeSliderTokens()) == 1.15)
        #expect(scale(RangeSliderTokens(draggingScale: 1.3)) == 1.3)
        #expect(scale(RangeSliderTokens(draggingScale: 1)) == 1)
        #expect(scale(RangeSliderTokens(draggingScale: 0.5)) == 1)
        #expect(scale(RangeSliderTokens(draggingScale: -2)) == 1)
        #expect(scale(RangeSliderTokens(draggingScale: .nan)) == 1)
        #expect(scale(RangeSliderTokens(draggingScale: .infinity)) == 1)
    }

    @Test("A dragged thumb is drawn as much larger as the scale its slider gives it")
    func drawnDraggingScale() throws {
        func inkWidth(_ draggingScale: CGFloat) throws -> Int {
            let face = RangeSliderThumbFace(isDragging: true, isFocused: false, draggingScale: draggingScale)
                .frame(width: 64, height: 64)
            let pixels = try ComponentDirection.draw(face, in: .solid, direction: .leftToRight)
            let columns = (0..<pixels.width).filter { column in
                (0..<pixels.height).contains { row in pixels.colour(column: column, row: row).alpha > 0 }
            }
            return (columns.last ?? 0) - (columns.first ?? 0)
        }
        let resting = try inkWidth(1)
        let grown = try inkWidth(1.5)
        // A 28-point thumb grown by half is 14 points, 28 pixels, wider; a shadow grows with it.
        #expect(grown - resting >= 24, "\(resting) to \(grown) pixels")
    }
}
