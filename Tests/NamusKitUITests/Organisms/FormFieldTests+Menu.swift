import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

/// A form field that chooses from a menu: its words for VoiceOver, its placeholder until something is chosen, what a
/// choice writes, and its layout in both directions and at the largest text size.
@MainActor
struct FormFieldMenuTests {
    private static let reasons = [
        FormField.Option(id: "late", title: Text(verbatim: "Arrived late")),
        FormField.Option(id: "damaged", title: Text(verbatim: "Arrived damaged")),
        FormField.Option(id: "wrong", title: Text(verbatim: "Wrong item"))
    ]

    @Test("VoiceOver reads the label, required where it is, then the choice or the placeholder, and the error after")
    func words() {
        let empty = AccessibilityWords(FormFieldLook.menuAccessibility(
            label: Text(verbatim: "Reason"),
            isRequired: true,
            shown: Text(verbatim: "Select a reason"),
            error: ValidationMessage(String("Choose a reason"), reason: .missing)
        ))
        #expect(empty.label == "Reason, required")
        #expect(empty.value == "Select a reason")
        #expect(empty.hint == "Choose a reason")
        #expect(empty.inputLabels == ["Reason"])
        let chosen = AccessibilityWords(FormFieldLook.menuAccessibility(
            label: Text(verbatim: "Reason"),
            isRequired: false,
            shown: Text(verbatim: "Wrong item"),
            error: nil
        ))
        #expect(chosen.label == "Reason")
        #expect(chosen.value == "Wrong item")
        #expect(chosen.hint == nil)
    }

    @Test("The button shows the chosen option's words, or the placeholder in the secondary role until one is chosen")
    func shown() {
        #expect(FormFieldLook.chosen("wrong", in: Self.reasons) == Text(verbatim: "Wrong item"))
        #expect(FormFieldLook.chosen(nil, in: Self.reasons) == nil)
        #expect(FormFieldLook.chosen("gone", in: Self.reasons) == nil, "an option the menu no longer holds")
        #expect(FormFieldLook.menuRole(isChosen: false) == .secondary)
        #expect(FormFieldLook.menuRole(isChosen: true) == .body)
    }

    @Test("A choice sets the selection and is written at info by its place, never its words; the same one again isn't")
    func choose() {
        let log = ComponentLog()
        let selection = HeldValue<String?>(nil)
        let events = FormFieldEvents(log: log.log)
        FormFieldLook.choose("damaged", selection: selection.binding, options: Self.reasons, events: events)
        #expect(selection.value == "damaged")
        FormFieldLook.choose("damaged", selection: selection.binding, options: Self.reasons, events: events)
        FormFieldLook.choose("wrong", selection: selection.binding, options: Self.reasons, events: events)
        #expect(selection.value == "wrong")
        #expect(log.written == [
            LogCoverageTests.Written(.info, "chosen index=1"),
            LogCoverageTests.Written(.info, "chosen index=2")
        ])
        #expect(log.sink.entries.allSatisfy { $0.category == FormFieldEvents.category })
    }

    @Test("As drawn, the button carries the field's words and the label is skipped, read with it")
    func drawn() {
        let field = FormField(
            Text(verbatim: "Reason"),
            selection: .constant(nil),
            options: Self.reasons,
            placeholder: Text(verbatim: "Select a reason"),
            isRequired: true
        )
        .frame(width: 340)
        let applied = AppliedAccessibilityReading.values(in: field)
        let button = FormFieldLook.menuAccessibility(
            label: Text(verbatim: "Reason"),
            isRequired: true,
            shown: Text(verbatim: "Select a reason"),
            error: nil
        )
        #expect(applied.filter { $0 == button }.count == 1)
        #expect(applied.contains(.hidden), "the label, read with the button")
    }

    @Test("It opens the system's menu of the options, a picker with the chosen one checked")
    func systemMenu() throws {
        let file = try #require(
            try KitSources.files(withExtension: "swift").first { $0.path == "Organisms/Forms/FormField+Menu.swift" }
        )
        let code = KitSources.code(of: file.text)
        #expect(code.contains("Menu {"))
        #expect(code.contains("Picker("))
    }

    @Test(
        "The label and the choice lead: on the left left to right, on the right right to left",
        arguments: ComponentDirection.directions
    )
    func rightToLeft(direction: LayoutDirection) throws {
        let field = FormField(
            ComponentDirection.probe(ComponentDirection.red),
            selection: .constant(nil),
            options: Self.reasons,
            placeholder: Text(verbatim: "Select a reason")
        )
        .frame(width: 340)
        try ComponentDirection.expect(
            ComponentDirection.red,
            isLeading: true,
            in: field,
            family: .solid,
            direction: direction
        )
    }

    @Test("At the largest text size the label, the choice, the help and the error wrap inside the field")
    func largestText() throws {
        let field = FormField(
            Text(verbatim: "Why are you sending it back"),
            selection: .constant("damaged"),
            options: Self.reasons,
            placeholder: Text(verbatim: "Select a reason"),
            help: Text(verbatim: "We'll pick it up from where it was delivered"),
            error: ValidationMessage(String("Choose a reason"), reason: .missing),
            isRequired: true
        )
        .environment(\.dynamicTypeSize, .accessibility5)
        try ComponentDirection.expectDraws(field, width: 340, height: 900, family: .solid, direction: .leftToRight)
    }
}
