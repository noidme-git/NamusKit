import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI

/// The marks after a person's name: each kind of check once, in the order given, then one status, which gives way
/// on a narrow line, its words first, then its symbol, and is read whole by VoiceOver whatever shows.
@MainActor
struct NameMarksTests {
    static let topRated = Highlight(Text(verbatim: "Top rated"), systemImage: "star.fill")

    @Test("Each kind shows once, where it first comes, by its identifier, whatever its words")
    func shownOnce() {
        let first = VerificationKind.custom(id: "x", title: Text(verbatim: "Licence checked"), systemImage: "car")
        let again = VerificationKind.custom(id: "x", title: Text(verbatim: "Other words"), systemImage: "bus")
        let shown = NameMarksLook.shown([.phone, .identity, .phone, first, again])
        #expect(shown == [.phone, .identity, first])
        #expect(NameMarksLook.shown([]).isEmpty)
    }

    @Test("The forms, widest first: the whole highlight, then its symbol where it has one, then the checks alone")
    func forms() {
        #expect(NameMarksLook.forms(highlight: nil) == [.whole])
        #expect(NameMarksLook.forms(highlight: Self.topRated) == [.whole, .symbol, .checks])
        #expect(NameMarksLook.forms(highlight: Highlight(Text(verbatim: "Top rated"))) == [.whole, .checks])
    }

    @Test("VoiceOver reads the checks' words, then the status, as one part; nothing where there's neither")
    func reading() {
        let both = NameMarksLook.accessibility([.phone, .identity], highlight: Self.topRated)
        #expect(both.element == .ignoringParts)
        #expect(AccessibilityWords(both).label == "Phone verified, Identity verified, Top rated")
        #expect(NameMarksLook.accessibility([], highlight: nil) == .hidden)
        #expect(AccessibilityWords(NameMarksLook.accessibility([], highlight: Self.topRated)).label == "Top rated")
        #expect(AccessibilityWords(NameMarksLook.accessibility([.seller], highlight: nil)).label == "Verified seller")
    }

    @Test("Drawn, the marks apply their one reading, and none of a badge's own")
    func drawnReading() {
        let applied = AppliedAccessibilityReading.values(in: NameMarks([.phone, .phone], highlight: Self.topRated))
        #expect(applied.contains(NameMarksLook.accessibility([.phone], highlight: Self.topRated)))
        // With no highlight there's one form to draw, so each badge drawn is one shown.
        let checks = AppliedAccessibilityReading.values(in: NameMarks([.phone, .email, .phone]))
        #expect(checks.count { $0 == VerificationKind.phone.badgeAccessibility } == 1, "the phone's badge once")
        #expect(checks.count { $0 == VerificationKind.email.badgeAccessibility } == 1)
        #expect(AppliedAccessibilityReading.values(in: NameMarks([])).isEmpty, "nothing to show draws nothing")
    }

    @Test("A highlight without its words draws only its symbol, and nothing where it has none")
    func symbolOnly() throws {
        let probe = Highlight(ComponentDirection.probe(ComponentDirection.red), systemImage: "star.fill")
        let whole = HighlightLabel(highlight: probe)
        let symbol = HighlightLabel(highlight: probe, showsTitle: false)
        let red = ComponentDirection.red
        #expect(try ComponentDirection.centre(of: red, in: whole, family: .solid, direction: .leftToRight) != nil)
        #expect(try ComponentDirection.centre(of: red, in: symbol, family: .solid, direction: .leftToRight) == nil)
        let drawnSymbol = try ComponentDirection.draw(symbol, in: .solid, direction: .leftToRight)
        #expect(drawnSymbol.ink > 0, "the symbol draws")
        let bare = HighlightLabel(highlight: Highlight(Text(verbatim: "Top rated")), showsTitle: false)
        #expect(try ComponentDirection.draw(bare, in: .solid, direction: .leftToRight).ink == 0)
    }
}
