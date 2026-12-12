import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

@MainActor
struct FormFieldTests {
    static let english = Locale(identifier: "en_IN")

    @Test("VoiceOver reads the input by its label, with required after it where it is, and the error as its hint")
    func words() {
        let plain = AccessibilityWords(FormFieldLook.inputAccessibility(
            label: Text(verbatim: "Email"),
            isRequired: false,
            error: nil
        ))
        #expect(plain.label == "Email")
        #expect(plain.hint == nil)
        let required = AccessibilityWords(FormFieldLook.inputAccessibility(
            label: Text(verbatim: "Name"),
            isRequired: true,
            error: ValidationMessage(String("Enter your name"), reason: .missing)
        ))
        #expect(required.label == "Name, required")
        #expect(required.hint == "Enter your name")
    }

    @Test("Voice Control answers to the label alone, without required")
    func voiceControl() {
        let words = AccessibilityWords(FormFieldLook.inputAccessibility(
            label: Text(verbatim: "Name"),
            isRequired: true,
            error: nil
        ))
        #expect(words.inputLabels == ["Name"])
    }

    @Test("The counter shows typed over the limit, and reads how many are left or how many too many")
    func counter() {
        #expect(String(localized: FormFieldLook.counter(count: 12, limit: 50)) == "12/50")
        #expect(AccessibilityWords(FormFieldLook.counterAccessibility(count: 12, limit: 50)).label
            == "38 characters left")
        #expect(AccessibilityWords(FormFieldLook.counterAccessibility(count: 52, limit: 50)).label
            == "2 characters over the limit")
    }

    @Test("Only a limit can be gone over, and only by more than it")
    func overLimit() {
        #expect(!FormFieldLook.isOverLimit(count: 50, limit: 50))
        #expect(FormFieldLook.isOverLimit(count: 51, limit: 50))
        #expect(!FormFieldLook.isOverLimit(count: 5_000, limit: nil))
    }

    @Test("Over the limit is written as the field shows up over it or goes over, within it only after it was over")
    func limitWritten() {
        let log = ComponentLog()
        let events = FormFieldEvents(log: log.log)
        events.limitChanged(from: false, to: false)
        events.limitChanged(from: true, to: true)
        events.limitChanged(from: true, to: false)
        events.limitChanged(from: false, to: true)
        #expect(log.written == [
            LogCoverageTests.Written(.warning, "overLimit"),
            LogCoverageTests.Written(.debug, "withinLimit"),
            LogCoverageTests.Written(.warning, "overLimit")
        ])
    }

    @Test("Show and hide moves the focus to the input it shows, keeping it where an input had it, and none otherwise")
    func focusAcrossReveal() {
        #expect(FormFieldLook.input(isRevealed: false) == .hidden)
        #expect(FormFieldLook.input(isRevealed: true) == .shown)
        #expect(FormFieldLook.focus(after: .hidden, isRevealed: true) == .shown)
        #expect(FormFieldLook.focus(after: .shown, isRevealed: false) == .hidden)
        #expect(FormFieldLook.focus(after: nil, isRevealed: true) == nil)
        #expect(FormFieldLook.focus(after: nil, isRevealed: false) == nil)
    }

    @Test("An error is announced as it appears or changes, never as the field shows up with it or as it goes")
    func announces() {
        #expect(FormFieldLook.announces(from: nil, to: .format))
        #expect(FormFieldLook.announces(from: .format, to: .missing))
        #expect(!FormFieldLook.announces(from: .format, to: .format), "shown with it, or unchanged")
        #expect(!FormFieldLook.announces(from: .format, to: nil))
        #expect(!FormFieldLook.announces(from: nil, to: nil))
    }

    @Test("An error the kit can read is spoken; one given as a Text moves VoiceOver to it instead")
    func announcement() {
        let heard = HeardAnnouncements()
        var moved = 0
        FormFieldLook.announce(
            ValidationMessage(String("Enter a valid email"), reason: .format),
            locale: Self.english,
            announcer: Announcer { heard.announce($0) }
        ) { moved += 1 }
        #expect(heard.words == ["Enter a valid email"])
        #expect(moved == 0)
        FormFieldLook.announce(
            ValidationMessage(Text(verbatim: "Enter a valid email"), reason: .format),
            locale: Self.english,
            announcer: Announcer { heard.announce($0) }
        ) { moved += 1 }
        #expect(heard.words == ["Enter a valid email"])
        #expect(moved == 1)
    }

    @Test("An error's reason is written at warning, a field valid again at debug, never the error's words")
    func validation() {
        let log = ComponentLog()
        let events = FieldEvents(log: log.log, category: FormFieldEvents.category)
        events.validationChanged(from: nil, to: nil)
        events.validationChanged(from: nil, to: .tooShort)
        events.validationChanged(from: .tooShort, to: nil)
        #expect(log.sink.entries.allSatisfy { $0.category == FormFieldEvents.category })
        #expect(log.written == [
            LogCoverageTests.Written(.warning, "invalid reason=tooShort"),
            LogCoverageTests.Written(.debug, "valid")
        ])
    }

    @Test("Show and hide is named by what it does, written at info with the state it turns to, and turns it")
    func reveal() {
        #expect(String(localized: FormFieldLook.revealName(isRevealed: false)) == "Show password")
        #expect(String(localized: FormFieldLook.revealName(isRevealed: true)) == "Hide password")
        #expect(FormFieldLook.revealSymbol(isRevealed: false) == "eye")
        let log = ComponentLog()
        let isRevealed = HeldValue(false)
        FormFieldLook.toggleReveal(isRevealed.binding, events: FormFieldEvents(log: log.log))
        #expect(isRevealed.value)
        FormFieldLook.toggleReveal(isRevealed.binding, events: FormFieldEvents(log: log.log))
        #expect(!isRevealed.value)
        #expect(log.written == [
            LogCoverageTests.Written(.info, "revealToggled isOn=true"),
            LogCoverageTests.Written(.info, "revealToggled isOn=false")
        ])
    }

    @Test("As drawn, the input carries its words, the label is skipped, and show and hide takes taps with its ring")
    func drawn() {
        let field = FormField(
            Text(verbatim: "Password"),
            text: .constant("secret"),
            limit: 20,
            isRequired: true,
            isSecure: true
        )
        .frame(width: 340)
        let applied = AppliedAccessibilityReading.values(in: field)
        let input = FormFieldLook.inputAccessibility(label: Text(verbatim: "Password"), isRequired: true, error: nil)
        #expect(applied.filter { $0 == input }.count == 1, "one input read: the one show and hide chose")
        func hidden(_ values: [ViewAccessibility]) -> Int {
            values.filter { $0 == .hidden }.count
        }
        let plain = AppliedAccessibilityReading.values(
            in: FormField(Text(verbatim: "Password"), text: .constant("secret"), limit: 20, isRequired: true)
                .frame(width: 340)
        )
        let reveal = AppliedAccessibilityReading.values(
            in: IconButton(
                title: Text(FormFieldLook.revealName(isRevealed: false)),
                systemImage: FormFieldLook.revealSymbol(isRevealed: false),
                style: .borderless,
                role: nil
            ) {}
        )
        #expect(hidden(plain) >= 1, "the label, read with the input")
        #expect(hidden(applied) == hidden(plain) + hidden(reveal) + 1, "and the input show and hide didn't choose")
        #expect(applied.contains(FormFieldLook.counterAccessibility(count: 6, limit: 20)))
        #expect(applied.contains(ButtonChromeLook.labelAccessibility), "show and hide")
        let names = applied.flatMap(\.inputLabels).compactMap(\.spokenEnglish)
        #expect(names.contains("Show password"))
    }

    @Test(
        "The label leads: on the left left to right, the right right to left, in every theme",
        arguments: Theme.Family.allCases, ComponentDirection.directions
    )
    func rightToLeft(family: Theme.Family, direction: LayoutDirection) throws {
        let field = FormField(ComponentDirection.probe(ComponentDirection.red), text: .constant(""), limit: 50)
            .frame(width: 300)
        try ComponentDirection.expect(
            ComponentDirection.red,
            isLeading: true,
            in: field,
            family: family,
            direction: direction
        )
    }

    @Test("Its tokens set the label's and help's roles and the space between, over the theme's")
    func tokens() {
        let theme = ResolvedTheme(theme: .solid, settings: .standard)
        let standard = FormFieldTokens()
        #expect(standard.resolvedLabelTextRole == .label)
        #expect(standard.resolvedHelpTextRole == .footnote)
        #expect(standard.spacing(in: theme) == theme.spacing.xSmall)
        let custom = standard.overridden(by: FormFieldTokens(helpTextRole: .secondary))
        #expect(custom.resolvedHelpTextRole == .secondary)
        #expect(custom.resolvedLabelTextRole == .label)
        #expect(Theme.Components().names(differingFrom: Theme.Components(formField: custom)) == ["formField"])
    }
}
