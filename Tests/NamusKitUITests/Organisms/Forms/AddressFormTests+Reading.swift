import NamusKitUITesting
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

    /// The app gave every label, so a form of an address's standard parts needed words of its own in every language.
    @Test("A standard part the app gives no label shows the kit's word for it, and is read by it; the app's word wins")
    func builtInLabels() {
        let fields: [Field] = [
            .recipientName(isRequired: true),
            .phoneNumber(code: Self.india) {},
            .line(0),
            .line(1),
            .locality(),
            .landmark(),
            .city(),
            .region(options: Self.regions, prompt: Text(verbatim: "Choose a state")),
            .postalCode(),
            .instructions()
        ]
        #expect(fields.map(\.label.spokenWords) == [
            "Full name", "Phone number", "Address line 1", "Address line 2", "Locality", "Landmark", "City", "Region",
            "Postal code", "Delivery instructions"
        ])
        let read = AppliedAccessibilityReading.values(in: Host(fields: fields).frame(width: 360))
            .compactMap { AccessibilityWords($0).label }
        for label in ["Full name, required", "Phone number", "Address line 2", "City", "Region", "Postal code"] {
            #expect(read.contains(label), "\(label)")
        }
        #expect(Field.city(Text(verbatim: "Town or city")).label.spokenWords == "Town or city")
        #expect(Field.line(2, Text(verbatim: "Floor")).label.spokenWords == "Floor")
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

    /// The region is the kit's menu field, so it reads, looks and marks an error as every menu field does.
    @Test("VoiceOver reads the region as a menu field: its label, required where it is, the region or the prompt")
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
        let menu = FormFieldLook.menuAccessibility(
            label: Text(verbatim: "State"),
            isRequired: true,
            shown: Text(verbatim: "Kerala"),
            error: nil
        )
        #expect(applied(region: "Kerala", error: nil).filter { $0 == menu }.count == 1, "one element, the field")
        #expect(AccessibilityWords(menu).value == "Kerala")
        let prompted = FormFieldLook.menuAccessibility(
            label: Text(verbatim: "State"),
            isRequired: true,
            shown: Text(verbatim: "Choose a state"),
            error: none
        )
        #expect(applied(region: "", error: none).filter { $0 == prompted }.count == 1)
        #expect(AccessibilityWords(prompted).label == "State, required")
        #expect(AccessibilityWords(prompted).value == "Choose a state", "the prompt, until a region is chosen")
        #expect(AccessibilityWords(prompted).hint == "Choose a state")
    }

    @Test("The region's menu lists the app's regions by name; none is chosen while the address has none")
    func regionMenu() {
        let options = AddressFormLook.regionOptions(Self.regions, current: "Goa")
        #expect(options.map(\.id) == ["Goa"] + Self.regions, "the saved region first, where the list lacks it")
        #expect(options.map(\.title) == (["Goa"] + Self.regions).map { Text(verbatim: $0) })
        var empty = Self.address
        empty.region = ""
        let address = HeldValue(empty)
        let selection = AddressFormLook.selection(address.binding.region)
        #expect(selection.wrappedValue == nil, "the field shows the prompt")
        selection.wrappedValue = "Kerala"
        #expect(address.value.region == "Kerala")
        #expect(FormFieldLook.chosen(selection.wrappedValue, in: options) == Text(verbatim: "Kerala"))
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
