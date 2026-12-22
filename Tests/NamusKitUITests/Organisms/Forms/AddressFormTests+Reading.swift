import SwiftUI
import Testing
@testable import NamusKitUI

/// What VoiceOver hears of an address form's parts, and what the system fills them in with: each named by its label,
/// "required" where it is, with its error as the hint, as a form field is.
extension AddressFormTests {
    @Test("VoiceOver reads each typed part by its label, required where it is, with its error as the hint")
    func typedPartsRead() {
        let applied = AppliedAccessibilityReading.values(
            in: Host(fields: Self.everyKind(error: Self.missing)).frame(width: 360)
        )
        #expect(applied.contains(FormFieldLook.inputAccessibility(
            label: Text(verbatim: "Town or city"),
            isRequired: true,
            error: Self.missing
        )))
        #expect(applied.contains(FormFieldLook.inputAccessibility(
            label: Text(verbatim: "Landmark"),
            isRequired: false,
            error: nil
        )))
    }

    @Test("VoiceOver reads the phone number as a group named by its label, its code button inside; the chips as one")
    func chosenPartsRead() {
        let applied = AppliedAccessibilityReading.values(in: Host(fields: Self.everyKind()).frame(width: 360))
        #expect(applied.contains(LabelledInputLook.groupAccessibility(
            label: Text(verbatim: "Mobile number"),
            isRequired: true,
            error: nil
        )))
        #expect(applied.contains(PhoneFieldLook.codeAccessibility(Self.india)))
        #expect(applied.contains(ChipGroupLook.accessibility(title: Text(verbatim: "Save as"))))
    }

    @Test("A group's name is its label, with required after it where the part must be filled in, its error the hint")
    func groupName() {
        let wrong = ValidationMessage(String("Enter a 10-digit number"), reason: .format)
        let required = LabelledInputLook.groupAccessibility(
            label: Text(verbatim: "Mobile number"),
            isRequired: true,
            error: wrong
        )
        #expect(required.element == .container)
        #expect(AccessibilityWords(required).label == "Mobile number, required")
        #expect(AccessibilityWords(required).hint == "Enter a 10-digit number")
        let optional = LabelledInputLook.groupAccessibility(
            label: Text(verbatim: "Mobile number"),
            isRequired: false,
            error: nil
        )
        #expect(AccessibilityWords(optional).label == "Mobile number")
        #expect(AccessibilityWords(optional).hint == nil)
    }

    @Test("The phone number's error is its group's hint, as a typed part's is its field's")
    func phoneErrorRead() {
        let wrong = ValidationMessage(String("Enter a 10-digit number"), reason: .format)
        let fields: [Field] = [.phoneNumber(Text(verbatim: "Mobile number"), code: Self.india, error: wrong) {}]
        let applied = AppliedAccessibilityReading.values(in: Host(fields: fields).frame(width: 360))
        #expect(applied.contains(LabelledInputLook.groupAccessibility(
            label: Text(verbatim: "Mobile number"),
            isRequired: false,
            error: wrong
        )))
    }

    @Test("VoiceOver reads the region by its label, required where it is, its error the hint, the region its value")
    func regionRead() {
        let none = ValidationMessage(String("Choose a state"), reason: .missing)
        func applied(region: String, error: ValidationMessage?) -> [ViewAccessibility] {
            var address = Self.address
            address.region = region
            let fields: [Field] = [
                .region(
                    Text(verbatim: "State"),
                    options: Self.regions,
                    prompt: Text(verbatim: "Choose a state"),
                    isRequired: true,
                    error: error
                )
            ]
            return AppliedAccessibilityReading.values(in: Host(address, fields: fields).frame(width: 360))
        }
        let chosen = applied(region: "Kerala", error: nil)
        #expect(chosen.contains(FormFieldLook.inputAccessibility(
            label: Text(verbatim: "State"),
            isRequired: true,
            error: nil
        )))
        let value = AddressFormLook.regionAccessibility("Kerala", prompt: Text(verbatim: "Choose a state"))
        #expect(chosen.contains(value))
        #expect(AccessibilityWords(value).value == "Kerala")
        let unchosen = applied(region: "", error: none)
        let named = FormFieldLook.inputAccessibility(label: Text(verbatim: "State"), isRequired: true, error: none)
        #expect(unchosen.contains(named))
        #expect(AccessibilityWords(named).label == "State, required")
        #expect(AccessibilityWords(named).hint == "Choose a state")
        let prompted = AddressFormLook.regionAccessibility("", prompt: Text(verbatim: "Choose a state"))
        #expect(unchosen.contains(prompted))
        #expect(AccessibilityWords(prompted).value == "Choose a state", "the prompt, until a region is chosen")
    }

    @Test("The region's field shows the region chosen in the body's look, or the prompt in the quieter colour")
    func regionShown() {
        let prompt = Text(verbatim: "Choose a state")
        #expect(AddressFormLook.regionShown("Kerala", prompt: prompt) == Text(verbatim: "Kerala"))
        #expect(AddressFormLook.regionShown("", prompt: prompt) == prompt)
        #expect(AddressFormLook.regionLook(isChosen: true) == TextLook(.body, coloring: .primary))
        #expect(AddressFormLook.regionLook(isChosen: false) == TextLook(.body, coloring: .secondary))
    }

    #if os(iOS)
    @Test("The system fills the first two lines from a saved address, and no further line, which would repeat one")
    func lineContentTypes() {
        #expect(AddressFormLook.contentType(of: .line(0)) == .streetAddressLine1)
        #expect(AddressFormLook.contentType(of: .line(1)) == .streetAddressLine2)
        #expect(AddressFormLook.contentType(of: .line(2)) == nil)
        #expect(AddressFormLook.contentType(of: .line(3)) == nil)
        #expect(AddressFormLook.contentType(of: .city) == .addressCity)
    }
    #endif
}
