import NamusKitCore
import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI

/// A form field given a value in place of text: a number, an amount of money or a measure, typed on the number pad,
/// with its symbol or unit beside the digits, read by its label and the unit's name, and writing what it drops.
@MainActor
struct FormFieldValueTests {
    static let indianEnglish = Locale(identifier: "en_IN")

    /// An asking price in rupees, read in Indian English.
    static func askingPrice(
        error: ValidationMessage? = nil,
        heard: HeardAnnouncements = HeardAnnouncements()
    ) -> some View {
        FormField(
            Text(verbatim: "Asking price"),
            value: .constant(2_225_000),
            format: .currency(code: "INR"),
            error: error,
            isRequired: true
        )
        .environment(\.locale, Self.indianEnglish)
        .environment(\.announcer, Announcer { heard.announce($0) })
        .frame(width: 340)
    }

    @Test("A value field reads its label, the unit's name, and required; Voice Control answers to the label")
    func reading() {
        let applied = AppliedAccessibilityReading.values(in: Self.askingPrice())
        let expected = FormFieldLook.inputAccessibility(
            label: Text(verbatim: "Asking price"),
            isRequired: true,
            error: nil,
            unit: Text(verbatim: "Indian rupees")
        )
        #expect(applied.contains(expected))
        let words = AccessibilityWords(expected)
        #expect(words.label == "Asking price, Indian rupees, required")
        #expect(words.inputLabels == ["Asking price"])
        #expect(applied.contains(.hidden), "the label and the symbol, read with the input")
    }

    @Test("A field with no unit reads its label alone, as a typed field does")
    func readingWithoutUnit() {
        let plain = FormFieldLook.inputAccessibility(label: Text(verbatim: "Floors"), isRequired: false, error: nil)
        #expect(FormFieldLook.inputAccessibility(
            label: Text(verbatim: "Floors"),
            isRequired: false,
            error: nil,
            unit: nil
        ) == plain)
        let applied = AppliedAccessibilityReading.values(
            in: FormField(Text(verbatim: "Floors"), value: .constant(3)).frame(width: 340)
        )
        #expect(applied.contains(plain))
    }

    @Test("A value field shown with an error reads it once, through the frame")
    func errorOnce() {
        let heard = HeardAnnouncements()
        let error = ValidationMessage(String("Enter at least 2,000"), reason: .tooShort)
        let stage = Stage(Self.askingPrice(heard: heard))
        stage.show(Self.askingPrice(error: error, heard: heard))
        stage.show(Self.askingPrice(error: error, heard: heard))
        #expect(heard.words == ["Enter at least 2,000"])
    }

    @Test("What's typed that a value field can't take is dropped and written at debug, never what or how much")
    func trimmedWritten() {
        let log = ComponentLog()
        let events = FormFieldEvents(log: log.log)
        let entry = NumberEntry(format: .number, fractionDigits: nil)
        let english = Locale(identifier: "en_US")
        let taken = FormFieldLook.typed("12a", entry: entry, locale: english, events: events)
        #expect(taken.text == "12")
        _ = FormFieldLook.typed("12", entry: entry, locale: english, events: events)
        #expect(log.written == [Written(.debug, "trimmed")])
        #expect(log.sink.entries.allSatisfy { $0.category == FormFieldEvents.category })
    }

    @Test(
        "The unit sits after the digits: on the right left to right, on the left right to left",
        arguments: ComponentDirection.directions
    )
    func rightToLeft(direction: LayoutDirection) throws {
        let palette = Theme.Family.solid.theme.palette(for: .light)
        let danger = try #require(TextLook(.danger).color(in: palette))
        // The app's own unit, drawn in solid squares, so its colour shows whole at any size.
        let field = FormField(
            Text(verbatim: "Area"),
            value: .constant(1_200),
            format: .unit(symbol: "■■■")
        )
        .componentTokens(\.formField, FormFieldTokens(affixTextRole: .danger))
        .environment(\.locale, Locale(identifier: "en_US"))
        .frame(width: 340)
        try ComponentDirection.expect(danger, isLeading: false, in: field, family: .solid, direction: direction)
    }

    @Test("At the largest text size the label, the digits, the unit and the error stay inside the field")
    func largestText() throws {
        let field = FormField(
            Text(verbatim: "What you'd like for it, at the least"),
            value: .constant(2_225_000),
            format: .currency(code: "INR"),
            help: Text(verbatim: "Buyers see it on your ad"),
            error: ValidationMessage(String("Enter an amount"), reason: .missing),
            isRequired: true
        )
        .environment(\.locale, Self.indianEnglish)
        .environment(\.dynamicTypeSize, .accessibility5)
        try ComponentDirection.expectDraws(field, width: 340, height: 900, family: .solid, direction: .leftToRight)
    }
}
