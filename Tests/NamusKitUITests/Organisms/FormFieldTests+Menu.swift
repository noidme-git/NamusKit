import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

/// A form field that chooses from a menu: its words for VoiceOver, its placeholder until something is chosen, what a
/// choice writes, and its layout in both directions and at the largest text size.
@MainActor
struct FormFieldMenuTests {
    private static let reasons = [
        FilterFacet.Option(id: "late", title: Text(verbatim: "Arrived late")),
        FilterFacet.Option(id: "damaged", title: Text(verbatim: "Arrived damaged")),
        FilterFacet.Option(id: "wrong", title: Text(verbatim: "Wrong item"))
    ]
    private static let withDisabled = [
        FilterFacet.Option(id: "late", title: Text(verbatim: "Arrived late")),
        FilterFacet.Option(id: "gone", title: Text(verbatim: "No longer sold"), isEnabled: false)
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

    @Test("A disabled option can't be chosen from a menu, and nothing is written")
    func disabledRefused() {
        let log = ComponentLog()
        let selection = HeldValue<String?>(nil)
        FormFieldLook.choose(
            "gone",
            selection: selection.binding,
            options: Self.withDisabled,
            events: FormFieldEvents(log: log.log)
        )
        #expect(selection.value == nil)
        #expect(log.written.isEmpty)
    }

    @Test("A chosen option the app has since disabled still shows, and can be changed for another")
    func disabledChosenStays() {
        #expect(FormFieldLook.chosen("gone", in: Self.withDisabled) == Text(verbatim: "No longer sold"))
        let log = ComponentLog()
        let selection = HeldValue<String?>("gone")
        FormFieldLook.choose(
            "late",
            selection: selection.binding,
            options: Self.withDisabled,
            events: FormFieldEvents(log: log.log)
        )
        #expect(selection.value == "late")
        #expect(log.written == [LogCoverageTests.Written(.info, "chosen index=0")])
    }

    @Test("Choosing nothing clears the choice, and writes nothing")
    func clear() {
        let log = ComponentLog()
        let selection = HeldValue<String?>("late")
        FormFieldLook.choose(
            nil,
            selection: selection.binding,
            options: Self.reasons,
            events: FormFieldEvents(log: log.log)
        )
        #expect(selection.value == nil)
        #expect(log.written.isEmpty)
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

    @Test(
        "Disabled, the choice or placeholder and the chevron take the theme's disabled colour; enabled, their own",
        arguments: Theme.Family.allCases
    )
    func disabledColours(family: Theme.Family) {
        let palette = family.theme.palette(for: .light)
        let disabled = SurfaceContent.disabled.text(in: palette)
        for isChosen in [true, false] {
            #expect(FormFieldLook.menuTextColour(isChosen: isChosen, content: .disabled, in: palette) == disabled)
        }
        #expect(FormFieldLook.menuTextColour(isChosen: true, content: .standard, in: palette) == palette.primaryText)
        #expect(FormFieldLook.menuTextColour(isChosen: false, content: .standard, in: palette) == palette.secondaryText)
        #expect(FormFieldLook.menuSymbolColour(content: .disabled, in: palette) == disabled)
        #expect(FormFieldLook.menuSymbolColour(content: .standard, in: palette) == palette.icon)
    }

    #if os(macOS)
    /// The button's label, as the menu button shows it, drawn settled in a window: the Mac's off-screen drawing leaves
    /// out what sits on a field's surface. The field's edge is drawn in the marks' colour too, so the chevron shows as
    /// the marks' colour the enabled label has and the disabled one hasn't.
    @Test("Drawn disabled, the choice and its chevron show in the disabled colour, so it doesn't look like it opens")
    func disabledLooksDisabled() throws {
        let palette = Theme.Family.solid.theme.palette(for: .light)
        let disabledColour = SurfaceContent.disabled.text(in: palette)
        func drawn(isEnabled: Bool) throws -> Pixels {
            let label = FormFieldMenuLabel(shown: Text(verbatim: "Wrong item"), isChosen: true, isInvalid: false)
                .disabled(!isEnabled)
                .frame(width: 340)
            return try ComponentDirection.drawSettled(label, in: .solid, direction: .leftToRight)
        }
        func ink(_ colour: SRGBColor, in pixels: Pixels) -> Int {
            pixels.count(of: colour, inColumns: 0..<pixels.width)
        }
        let enabled = try drawn(isEnabled: true)
        let disabled = try drawn(isEnabled: false)
        #expect(ink(palette.primaryText, in: enabled) > 0, "the choice, in the body's colour")
        #expect(ink(palette.primaryText, in: disabled) == 0, "no word in the body's colour")
        #expect(ink(disabledColour, in: disabled) > ink(disabledColour, in: enabled), "the words, disabled")
        #expect(ink(palette.icon, in: enabled) > ink(palette.icon, in: disabled), "the chevron, not the marks' colour")
    }
    #endif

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
