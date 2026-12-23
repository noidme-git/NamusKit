import SwiftUI
import Testing
@testable import NamusKitUI

struct EdgeSwipeActionTests {
    private static let threshold = EdgeSwipeMetrics.threshold

    /// The drag after each of `translations`, from the start.
    private static func drag(
        _ translations: [CGSize],
        edge: HorizontalEdge = .leading,
        layoutDirection: LayoutDirection = .leftToRight
    ) -> EdgeSwipeDrag {
        translations.reduce(EdgeSwipeDrag()) { drag, translation in
            drag.changed(translation: translation, edge: edge, layoutDirection: layoutDirection, threshold: threshold)
        }
    }

    @Test("A drag that starts up or down is the scroll view's: the item never moves, even if it turns sideways later")
    func verticalDragsScroll() {
        let drag = Self.drag([CGSize(width: 3, height: 12), CGSize(width: 120, height: 14)])
        #expect(drag.phase == .ignored)
        #expect(drag.offset(edge: .leading) == 0)
        #expect(!drag.isArmed)
    }

    @Test("A sideways drag away from the edge moves the item with the finger, and arms past the threshold")
    func sidewaysDrag() {
        let started = Self.drag([CGSize(width: 30, height: 4)])
        #expect(started.phase == .dragging)
        #expect(started.offset(edge: .leading) == 30)
        #expect(started.progress(threshold: Self.threshold) == Double(30 / Self.threshold))
        let armed = Self.drag([CGSize(width: 30, height: 4), CGSize(width: Self.threshold + 40, height: 6)])
        #expect(armed.isArmed)
        #expect(armed.progress(threshold: Self.threshold) == 1)
        // Past the threshold the item follows only a quarter of the finger.
        #expect(armed.offset(edge: .leading) == Self.threshold + 40 * EdgeSwipeMetrics.resistance)
        let backAgain = Self.drag([CGSize(width: 30, height: 0), CGSize(width: Self.threshold + 4, height: 0),
                                   CGSize(width: 10, height: 0)])
        #expect(backAgain.phase == .dragging)
    }

    @Test("A drag toward the edge does nothing")
    func wrongWay() {
        let drag = Self.drag([CGSize(width: -40, height: 0), CGSize(width: -200, height: 0)])
        #expect(drag.offset(edge: .leading) == 0)
        #expect(!drag.isArmed)
    }

    @Test("A trailing swipe moves the item toward the leading edge")
    func trailingEdge() {
        let drag = Self.drag([CGSize(width: -30, height: 0)], edge: .trailing)
        #expect(drag.offset(edge: .trailing) == -30)
        #expect(Self.drag([CGSize(width: 30, height: 0)], edge: .trailing).offset(edge: .trailing) == 0)
    }

    /// Measured with a hosting view: a drag rightward reports a positive translation in right-to-left layouts too,
    /// while `offset(x:)` moves toward the trailing edge, which is the left there. `GestureDirectionRenderingTests`
    /// draws the offset each way; the drag's sign still wants a check on a device in a right-to-left language.
    @Test("In right-to-left languages the swipe mirrors: a leading swipe is a drag to the left")
    func rightToLeft() {
        let leftward = Self.drag([CGSize(width: -30, height: 0)], layoutDirection: .rightToLeft)
        #expect(leftward.offset(edge: .leading) == 30, "toward the trailing edge, on the left")
        let rightward = Self.drag([CGSize(width: 30, height: 0)], layoutDirection: .rightToLeft)
        #expect(rightward.offset(edge: .leading) == 0)
        let trailing = Self.drag([CGSize(width: 30, height: 0)], edge: .trailing, layoutDirection: .rightToLeft)
        #expect(trailing.offset(edge: .trailing) == -30)
    }

    @Test("The symbol fades in as it's uncovered, and grows to full size, or only fades where motion is reduced")
    func symbol() {
        #expect(EdgeSwipeLook.symbolOpacity(progress: 0) == 0)
        #expect(EdgeSwipeLook.symbolOpacity(progress: 0.5) == 0.5)
        #expect(EdgeSwipeLook.symbolOpacity(progress: 3) == 1)
        #expect(EdgeSwipeLook.symbolScale(progress: 0, motion: .standard) == EdgeSwipeLook.minimumSymbolScale)
        #expect(EdgeSwipeLook.symbolScale(progress: 1, motion: .standard) == 1)
        for progress in [0.0, 0.5, 1.0] {
            #expect(EdgeSwipeLook.symbolScale(progress: progress, motion: .reduced) == 1)
        }
    }

    @Test("The swipe is a quarter of a tap area from starting, and one and a half tap areas from acting")
    func distances() {
        #expect(HitArea.dragDistance == HitArea.minimumSize / 4)
        #expect(EdgeSwipeMetrics.threshold > HitArea.minimumSize)
    }

    @Test("An app may set its own threshold, never so short that a swipe acts before it starts", arguments: [
        (nil, EdgeSwipeMetrics.threshold), (100, 100), (1, HitArea.dragDistance),
        (-20, HitArea.dragDistance), (.infinity, EdgeSwipeMetrics.threshold),
        (.nan, EdgeSwipeMetrics.threshold)
    ] as [(CGFloat?, CGFloat)])
    func resolvedThreshold(given: CGFloat?, used: CGFloat) {
        #expect(EdgeSwipeMetrics.resolvedThreshold(given) == used)
    }

    @Test("A longer threshold arms later, and the view follows the finger further before it resists")
    func ownThreshold() {
        let drag = Self.drag([CGSize(width: Self.threshold + 10, height: 0)])
        #expect(drag.isArmed)
        let longer = [CGSize(width: Self.threshold + 10, height: 0)].reduce(EdgeSwipeDrag()) { drag, translation in
            drag.changed(translation: translation, edge: .leading, layoutDirection: .leftToRight, threshold: 120)
        }
        #expect(!longer.isArmed)
        #expect(longer.offset(edge: .leading, threshold: 120) == Self.threshold + 10)
    }

    @Test("A swipe partway or past its threshold is drawn as it would be mid-drag, for the previews and samples")
    func shownStates() {
        #expect(EdgeSwipeDrag(distance: 0, threshold: Self.threshold) == EdgeSwipeDrag())
        let partway = EdgeSwipeDrag(distance: Self.threshold / 2, threshold: Self.threshold)
        #expect(partway.phase == .dragging)
        #expect(partway.offset(edge: .leading) == Self.threshold / 2)
        let armed = EdgeSwipeDrag(distance: Self.threshold + 12, threshold: Self.threshold)
        #expect(armed.isArmed)
        #expect(armed == Self.drag([CGSize(width: Self.threshold + 12, height: 0)]))
        #expect(EdgeSwipeDrag(distance: -5, threshold: Self.threshold) == EdgeSwipeDrag())
    }

    @Test("VoiceOver, Voice Control and the keyboard offer the action by its name, never while disabled")
    func accessibility() {
        let reply = Text(verbatim: "Reply")
        let accessibility = EdgeSwipeLook.accessibility(label: reply, isEnabled: true)
        #expect(accessibility.actions.map(\.name) == [.given(reply)])
        #expect(accessibility.activation == nil, "the item's own activation")
        #expect(accessibility.label == .own, "the item keeps its own label")
        #expect(accessibility.element == .asDrawn)
        #expect(accessibility.value == nil)
        #expect(accessibility.traits.isEmpty)
        #expect(!accessibility.isHidden)
        #expect(!accessibility.isControl, "the item takes taps as it did")
        #expect(EdgeSwipeLook.accessibility(label: reply, isEnabled: false).actions.isEmpty)
        #expect(EdgeSwipeLook.accessibility(label: nil, isEnabled: true) == ViewAccessibility(), "named by the view")
    }

    @Test("The named action tells the action it came from assistive technologies, so the app can log its source")
    func namedActionSource() {
        let accessibility = EdgeSwipeLook.accessibility(label: Text(verbatim: "Reply"), isEnabled: true)
        #expect(accessibility.actions.map { $0.action.value(as: ActionSource.self) } == [.accessibilityAction])
    }
}
