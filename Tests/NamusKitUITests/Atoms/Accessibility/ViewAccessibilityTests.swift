import CoreGraphics
import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI

struct ViewAccessibilityTests {
    @Test("A view keeps its own label, is read as drawn, and takes taps only where it draws, unless it says otherwise")
    func defaults() {
        let accessibility = ViewAccessibility()
        #expect(accessibility.label == .own)
        #expect(accessibility.element == .asDrawn)
        #expect(accessibility.value == nil)
        #expect(accessibility.hint == nil)
        #expect(accessibility.traits == [])
        #expect(!accessibility.isHidden)
        #expect(!accessibility.isControl)
    }

    @Test("Decoration is skipped by VoiceOver, and takes no taps of its own")
    func hidden() {
        #expect(ViewAccessibility.hidden.isHidden)
        #expect(!ViewAccessibility.hidden.isControl)
    }

    @Test("A control the system reads keeps its own label and traits, and takes taps over Apple's minimum area")
    func control() {
        #expect(ViewAccessibility.control.label == .own)
        #expect(ViewAccessibility.control.traits == [])
        #expect(!ViewAccessibility.control.isHidden)
        #expect(ViewAccessibility.control.minimumHitSide == HitArea.minimumSize)
    }

    @Test("A part of a control is skipped by VoiceOver, which reads the control, and takes taps over the minimum area")
    func controlPart() {
        #expect(ViewAccessibility.controlPart.isHidden)
        #expect(ViewAccessibility.controlPart.minimumHitSide == HitArea.minimumSize)
    }

    @Test("A toggle is read as a toggle, selected while it's on, by the label it's given")
    func toggle() {
        #expect(ViewAccessibility.toggle(isOn: false).traits == .isToggle)
        #expect(ViewAccessibility.toggle(isOn: true).traits == [.isToggle, .isSelected])
        #expect(ViewAccessibility.toggle(isOn: true).label == .own)
        #expect(ViewAccessibility.toggle(isOn: true, label: .configuration).label == .configuration)
        #expect(!ViewAccessibility.toggle(isOn: false).isHidden)
    }

    @Test("Only words given in place of the view's own are a label's words")
    func labelWords() {
        let words = ViewAccessibility.Words.given(Text(verbatim: "Ada"))
        #expect(ViewAccessibility.Label.words(words).words == words)
        #expect(ViewAccessibility.Label.own.words == nil)
        #expect(ViewAccessibility.Label.configuration.words == nil)
    }

    @Test("Characters read as they are, a length of time and a number in the reader's locale")
    func words() {
        let india = Locale(identifier: "en_IN")
        #expect(ViewAccessibility.Words.characters("12345").string(in: india) == "12345")
        let style = Duration.UnitsFormatStyle(allowedUnits: [.minutes, .seconds], width: .wide)
        let length = ViewAccessibility.Words.formatted(Duration.seconds(272), format: style)
        #expect(length.string(in: india) == "4 minutes, 32 seconds")
        let percent = FloatingPointFormatStyle<Double>.Percent().precision(.fractionLength(0))
        let share = ViewAccessibility.Words.formatted(0.67, format: percent)
        let german = Locale(identifier: "de_DE")
        #expect(share.string(in: india) == "67%")
        #expect(share.string(in: german) == 0.67.formatted(percent.locale(german)))
        #expect(share.string(in: german) != share.string(in: india))
        #expect(ViewAccessibility.Words.given(Text(verbatim: "Ada")).string(in: india) == nil)
    }

    @Test("Formatted words are equal only with the same value written by the same style")
    func formattedEquality() {
        let style = Duration.UnitsFormatStyle(allowedUnits: [.minutes, .seconds], width: .wide)
        let words = ViewAccessibility.Words.formatted(Duration.seconds(272), format: style)
        #expect(words == .formatted(Duration.seconds(272), format: style))
        #expect(words != .formatted(Duration.seconds(273), format: style))
        let seconds = Duration.UnitsFormatStyle(allowedUnits: [.seconds], width: .wide)
        #expect(words != .formatted(Duration.seconds(272), format: seconds))
    }

    @Test("A reading is one element read by its words; two are equal only with the same words, traits and large view")
    func reading() {
        let sent = ViewAccessibility.reading(.characters("1"))
        #expect(sent.element == .ignoringParts && sent.label == .words(.characters("1")))
        #expect(sent == .reading(.characters("1")))
        #expect(sent != .reading(.characters("2")))
        #expect(sent != .reading(.characters("1"), traits: .updatesFrequently))
        var large = sent
        large.showsLargeContentViewer = true
        #expect(sent != large)
        #expect(!ViewAccessibility.hidden.showsLargeContentViewer)
    }

    @Test("A view reports each value it applies, inner views first, and a view that applies none reports nothing")
    @MainActor
    func reported() {
        let named = ViewAccessibility.reading(.given(Text(verbatim: "Ada")), traits: .isImage)
        let view = Text(verbatim: "Ada")
            .viewAccessibility(named)
            .viewAccessibility(.control)
        #expect(AppliedAccessibilityReading.values(in: view) == [named, .control])
        #expect(AppliedAccessibilityReading.values(in: Text(verbatim: "Ada")).isEmpty)
    }

    @Test("A control's tap area grows a small control to the minimum about its centre, and keeps a large one's")
    func hitArea() {
        let shape = MinimumHitAreaShape(minimum: HitArea.minimumSize)
        let small = shape.path(in: CGRect(x: 0, y: 0, width: 12, height: 20))
        #expect(small.boundingRect.width == HitArea.minimumSize)
        #expect(small.boundingRect.height == HitArea.minimumSize)
        #expect(small.boundingRect.midX == 6)
        #expect(small.boundingRect.midY == 10)
        let large = CGRect(x: 0, y: 0, width: 200, height: 60)
        #expect(shape.path(in: large).boundingRect == large)
    }

    @Test("By default a view keeps its own activation and offers no actions by name")
    func noActions() {
        let accessibility = ViewAccessibility()
        #expect(accessibility.activation == nil)
        #expect(accessibility.actions.isEmpty)
        #expect(ViewAccessibility.hidden.actions.isEmpty)
        #expect(ViewAccessibility.control.activation == nil)
    }

    @Test("An action is the view's own value, read back as its type, and never as another type")
    func actionValue() {
        let corner = ViewAccessibility.ActionValue(ScreenCorner.topLeading)
        #expect(corner.value(as: ScreenCorner.self) == .topLeading)
        #expect(corner.value(as: ActionSource.self) == nil)
        #expect(ViewAccessibility.ActionValue(ActionSource.gesture).value(as: ActionSource.self) == .gesture)
    }

    @Test("Actions are equal, and hash alike, only as equal values of one type")
    func actionEquality() {
        let topLeading = ViewAccessibility.ActionValue(ScreenCorner.topLeading)
        #expect(topLeading == ViewAccessibility.ActionValue(ScreenCorner.topLeading))
        #expect(topLeading != ViewAccessibility.ActionValue(ScreenCorner.bottomLeading))
        #expect(ViewAccessibility.ActionValue(1) != ViewAccessibility.ActionValue("1"))
        #expect(topLeading.hashValue == ViewAccessibility.ActionValue(ScreenCorner.topLeading).hashValue)
        #expect(Set([topLeading, topLeading, .init(ScreenCorner.topTrailing)]).count == 2)
    }

    @Test("Values compare by what a person can do: the activation, and each named action's name and action")
    func actionsCompare() {
        func offering(_ name: String, runs corner: ScreenCorner) -> ViewAccessibility {
            ViewAccessibility(actions: [.init(.given(Text(verbatim: name)), runs: corner)])
        }
        #expect(offering("Move", runs: .topLeading) == offering("Move", runs: .topLeading))
        #expect(offering("Move", runs: .topLeading) != offering("Move", runs: .topTrailing))
        #expect(offering("Move", runs: .topLeading) != offering("Go", runs: .topLeading))
        #expect(ViewAccessibility(activation: .init(ActionSource.accessibilityAction)) != ViewAccessibility())
    }

    /// The modifier makes an element with one call whatever its kind, so a view whose element changes kind, as a
    /// selectable row's does when its list starts selecting, keeps its identity and its state.
    @Test("Every kind of element but the drawn parts is made by SwiftUI's own element, with its child behaviour")
    func elementChildren() {
        #expect(ViewAccessibility.Element.asDrawn.children == nil)
        for element in [ViewAccessibility.Element.combined, .ignoringParts, .container] {
            #expect(element.children != nil, "\(element)")
        }
    }

    @Test("A view reports the actions it offers, as it applies them")
    @MainActor
    func reportsActions() {
        let name = ViewAccessibility.Words.kit(CornerSnap.actionName(.topLeading, layoutDirection: .leftToRight))
        let moves = ViewAccessibility(
            actions: [.init(name, runs: ScreenCorner.topLeading)],
            minimumHitSide: HitArea.minimumSize
        )
        let view = Text(verbatim: "You").viewAccessibility(moves) { (_: ScreenCorner) in }
        #expect(AppliedAccessibilityReading.values(in: view) == [moves])
    }

    @Test("An escape action, as VoiceOver's two-finger scrub runs, is the view's own; by default a view has none")
    @MainActor
    func escape() throws {
        #expect(ViewAccessibility().escape == nil)
        let closes = ViewAccessibility(escape: .init(ActionSource.accessibilityAction))
        #expect(closes != ViewAccessibility())
        var escaped: [ActionSource] = []
        let drawn = DrawnAccessibility(Text(verbatim: "Photo").viewAccessibility(closes) { escaped.append($0) })
        try drawn.escape()
        #expect(escaped == [.accessibilityAction])
        #expect(drawn.applied == [closes])
    }
}
