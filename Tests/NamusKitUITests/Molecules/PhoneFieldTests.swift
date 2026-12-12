import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

@MainActor
struct PhoneFieldTests {
    static let india = CallingCode(region: Locale.Region("IN"), number: 91)
    static let english = Locale(identifier: "en_IN")

    @Test("A calling code's flag is its region's two letters as regional indicators; a region without two has none")
    func flag() {
        #expect(Self.india.flag == "🇮🇳")
        #expect(CallingCode(region: Locale.Region("us"), number: 1).flag == "🇺🇸")
        #expect(CallingCode(region: Locale.Region("001"), number: 0).flag == nil)
    }

    @Test("The code reads as a plus and its digits, never grouped, in the locale's own digits")
    func digits() {
        #expect(Self.india.digits(in: Self.english) == "+91")
        #expect(CallingCode(region: Locale.Region("AI"), number: 1264).digits(in: Self.english) == "+1264")
        #expect(Self.india.digits(in: Locale(identifier: "hi_IN@numbers=deva")) == "+९१")
    }

    @Test("The code is drawn inside a left-to-right isolate, so the plus leads its digits in a right-to-left layout")
    func shownLeftToRight() {
        #expect(Self.india.shown(in: Self.english) == "\u{2066}+91\u{2069}")
        #expect(Self.india.shown(in: Locale(identifier: "ar_EG")).hasPrefix("\u{2066}+"))
    }

    @Test("The typed number reads left to right, against the code: on the left, or the right in a right-to-left layout")
    func numberAlignment() {
        #expect(PhoneFieldLook.numberAlignment(in: .leftToRight) == .leading)
        #expect(PhoneFieldLook.numberAlignment(in: .rightToLeft) == .trailing)
    }

    @Test("VoiceOver reads the code as the region's name then the code, in the reader's language")
    func spokenCode() {
        #expect(CallingCodeSpokenStyle(locale: Self.english).format(Self.india) == "India, +91")
        #expect(CallingCodeSpokenStyle(locale: Locale(identifier: "hi_IN")).format(Self.india).hasPrefix("भारत, "))
        let world = CallingCode(region: Locale.Region("ZZ"), number: 0)
        #expect(CallingCodeSpokenStyle(locale: Self.english).format(world).hasSuffix(", +0"))
        #expect(!CallingCodeSpokenStyle(locale: Self.english).format(Self.india).contains("\u{2066}"))
    }

    @Test("The code button reads Country code, India, +91, and the number Phone number; Voice Control takes both")
    func words() {
        let code = AccessibilityWords(PhoneFieldLook.codeAccessibility(Self.india))
        #expect(code.label == "Country code")
        #expect(code.value == "India, +91")
        #expect(code.inputLabels == ["Country code"])
        let number = AccessibilityWords(PhoneFieldLook.numberAccessibility)
        #expect(number.label == nil, "the system reads the field by its own label")
        #expect(number.inputLabels == ["Phone number"])
    }

    @Test("As drawn, the code button takes taps over the minimum with the focus ring, and the number keeps its name")
    func drawn() {
        let field = PhoneField(code: Self.india, number: .constant("98765 43210")) {}.frame(width: 340)
        let applied = AppliedAccessibilityReading.values(in: field)
        #expect(applied.contains(PhoneFieldLook.codeAccessibility(Self.india)))
        #expect(applied.contains(PhoneFieldLook.numberAccessibility))
        #expect(applied.contains(ButtonChromeLook.labelAccessibility))
    }

    @Test("A tap on the code is written at info, never the code or the number, and asks the screen for the list")
    func codeTapped() {
        let log = ComponentLog()
        var asked = 0
        PhoneFieldLook.chooseCode({ asked += 1 }, events: PhoneFieldEvents(log: log.log))
        #expect(asked == 1)
        #expect(log.written == [LogCoverageTests.Written(.info, "codeTapped")])
    }

    @Test("Its focus and validity are written under its own category, through the fields' events")
    func fieldEvents() {
        let log = ComponentLog()
        let events = FieldEvents(log: log.log, category: PhoneFieldEvents.category)
        events.focusChanged(isFocused: true)
        events.validityChanged(from: false, to: true)
        events.validityChanged(from: true, to: false)
        #expect(log.sink.entries.allSatisfy { $0.category == PhoneFieldEvents.category })
        #expect(log.written == [
            LogCoverageTests.Written(.debug, "focusChanged isFocused=true"),
            LogCoverageTests.Written(.warning, "invalid"),
            LogCoverageTests.Written(.debug, "valid")
        ])
    }

    @Test(
        "The code leads the number: on the left left to right, the right right to left, in every theme",
        arguments: Theme.Family.allCases, ComponentDirection.directions
    )
    func rightToLeft(family: Theme.Family, direction: LayoutDirection) throws {
        let field = PhoneField(code: Self.india, number: .constant("")) {}.frame(width: 300)
        let accent = family.theme.palette(for: .light)[.accent].text
        try ComponentDirection.expect(accent, isLeading: true, in: field, family: family, direction: direction)
    }

    @Test("Its tokens set the code's tone and the space after it, over the theme's")
    func tokens() {
        let theme = ResolvedTheme(theme: .solid, settings: .standard)
        #expect(PhoneFieldTokens().resolvedTone == .accent)
        #expect(PhoneFieldTokens().spacing(in: theme) == theme.spacing.small)
        let custom = PhoneFieldTokens().overridden(by: PhoneFieldTokens(codeTone: .success))
        #expect(custom.resolvedTone == .success)
        #expect(Theme.Components().names(differingFrom: Theme.Components(phoneField: custom)) == ["phoneField"])
    }
}
