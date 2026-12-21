import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

/// An address form draws the parts of a postal address the app lists, each in the app's words: what's typed in
/// fields, the phone number with the app's calling code, the region from the app's list, the label from the app's
/// words, and whether it's the default.
@MainActor
struct AddressFormTests {
    /// An address form with its own focus, as a form template holds one.
    struct Host: View {
        let fields: [AddressForm.Field]
        @State var address: PostalAddress
        @FocusState private var focus: AddressForm.Part?

        init(_ address: PostalAddress = AddressFormTests.address, fields: [AddressForm.Field]) {
            self.fields = fields
            _address = State(initialValue: address)
        }

        var body: some View {
            AddressForm(address: $address, fields: fields, focus: $focus)
        }
    }

    static let address = PostalAddress(
        id: "home",
        label: "Home",
        recipientName: "Recipient",
        phoneNumber: "98765 43210",
        lines: ["Flat 4B", "Second Cross Road"],
        locality: "Indiranagar",
        landmark: "Near the park",
        city: "Bengaluru",
        region: "Karnataka",
        postalCode: "560038",
        countryCode: "IN",
        instructions: "Ring twice",
        isDefault: false
    )

    static let india = CallingCode(region: Locale.Region("IN"), number: 91)
    static let regions = ["Karnataka", "Kerala", "Tamil Nadu"]
    static let missing = ValidationMessage(String("Enter a city"), reason: .missing)

    /// One field of each kind, in the app's words.
    static func everyKind(error: ValidationMessage? = nil) -> [AddressForm.Field] {
        [
            .recipientName(Text(verbatim: "Full name"), isRequired: true),
            .phoneNumber(Text(verbatim: "Mobile number"), code: india, isRequired: true) {},
            .line(0, Text(verbatim: "Flat, house, building")),
            .line(1, Text(verbatim: "Area, street")),
            .locality(Text(verbatim: "Locality")),
            .landmark(Text(verbatim: "Landmark")),
            .city(Text(verbatim: "Town or city"), isRequired: true, error: error),
            .region(Text(verbatim: "State"), options: regions, prompt: Text(verbatim: "Choose a state")),
            .postalCode(Text(verbatim: "PIN code"), isRequired: true),
            .instructions(Text(verbatim: "Delivery instructions"), limit: 120),
            .label(Text(verbatim: "Save as"), options: ["Home", "Work"]),
            .isDefault(Text(verbatim: "Make this my default address"))
        ]
    }

    @Test("Each part people type in reads and writes its own part of the address, and no other")
    func typedParts() {
        let expected: [(AddressForm.Part, String)] = [
            (.recipientName, "Recipient"), (.phoneNumber, "98765 43210"), (.line(0), "Flat 4B"),
            (.line(1), "Second Cross Road"), (.line(2), ""), (.locality, "Indiranagar"), (.landmark, "Near the park"),
            (.city, "Bengaluru"), (.postalCode, "560038"), (.instructions, "Ring twice")
        ]
        for (part, text) in expected {
            #expect(AddressFormLook.text(of: part, in: Self.address) == text, "\(part)")
        }
        #expect(AddressFormLook.text(of: .region, in: Self.address) == nil, "chosen, not typed")
        #expect(AddressFormLook.text(of: .label, in: Self.address) == nil)
        #expect(AddressFormLook.text(of: .isDefault, in: Self.address) == nil)

        var city = Self.address
        city.city = "Mysuru"
        #expect(AddressFormLook.setting(.city, to: "Mysuru", in: Self.address) == city)
        var name = Self.address
        name.recipientName = "Asha"
        #expect(AddressFormLook.setting(.recipientName, to: "Asha", in: Self.address) == name)
        var phone = Self.address
        phone.phoneNumber = "90000"
        #expect(AddressFormLook.setting(.phoneNumber, to: "90000", in: Self.address) == phone)
        var code = Self.address
        code.postalCode = "570001"
        #expect(AddressFormLook.setting(.postalCode, to: "570001", in: Self.address) == code)
        var notes = Self.address
        notes.instructions = "Leave it at the gate"
        #expect(AddressFormLook.setting(.instructions, to: "Leave it at the gate", in: Self.address) == notes)
        #expect(AddressFormLook.setting(.region, to: "Goa", in: Self.address) == Self.address, "not typed")
    }

    @Test("Typing a later line fills the lines before it; clearing the last lines drops them; a middle line stays")
    func lines() {
        func lines(_ lines: [String], setting index: Int, to text: String) -> [String] {
            var address = Self.address
            address.lines = lines
            return AddressFormLook.setting(.line(index), to: text, in: address).lines
        }
        #expect(lines(["Flat 4B"], setting: 2, to: "Block C") == ["Flat 4B", "", "Block C"])
        #expect(lines(["Flat 4B", "", "Block C"], setting: 2, to: "") == ["Flat 4B"])
        #expect(lines(["Flat 4B", "Road"], setting: 1, to: "") == ["Flat 4B"])
        #expect(lines(["Flat 4B", "Road"], setting: 0, to: "") == ["", "Road"])
        #expect(lines([], setting: 0, to: "") == [])
        #expect(lines([], setting: -1, to: "Flat") == [], "no line before the first")
    }

    @Test("The region picker offers the app's list, with the region saved first where the list lacks it")
    func regionOptions() {
        #expect(AddressFormLook.regionOptions(Self.regions, current: "Kerala") == Self.regions)
        #expect(AddressFormLook.regionOptions(Self.regions, current: "") == Self.regions)
        #expect(AddressFormLook.regionOptions(Self.regions, current: "Goa") == ["Goa"] + Self.regions)
        #expect(AddressFormLook.regionOptions(["Kerala", "Kerala"], current: "") == ["Kerala"], "each once")
    }

    @Test("The label's chips are the app's words, each once, stored as given; the chosen one tapped again clears it")
    func labelChips() {
        let options = AddressFormLook.labelOptions(["Home", "Work", "Home"])
        #expect(options.map(\.id) == ["Home", "Work"])
        #expect(options.map(\.title) == [Text(verbatim: "Home"), Text(verbatim: "Work")])
        let address = HeldValue(Self.address)
        let selection = AddressFormLook.labelSelection(of: address.binding)
        #expect(selection.wrappedValue == "Home")
        selection.wrappedValue = "Work"
        #expect(address.value.label == "Work")
        selection.wrappedValue = nil
        #expect(address.value.label.isEmpty)
        #expect(selection.wrappedValue == nil, "no chip chosen for no label")
    }

    @Test("A part listed twice is drawn once, where it first comes")
    func partsOnce() {
        let fields = AddressFormLook.unique([
            .city(Text(verbatim: "City")),
            .postalCode(Text(verbatim: "PIN code")),
            .city(Text(verbatim: "Town"))
        ])
        #expect(fields.map(\.part) == [.city, .postalCode])
        #expect(fields.first?.label == Text(verbatim: "City"))
    }

    @Test("Its events: shown with how many parts, a problem by its part and reason, an edit by its part")
    func events() {
        let log = ComponentLog()
        let events = FormPartEvents(log: log.log, category: AddressFormEvents.category)
        events.shown(partCount: 12)
        events.validationFailed(part: AddressFormLook.logName(of: .line(0)), reason: .missing)
        events.edited(part: AddressFormLook.logName(of: .postalCode))
        #expect(log.written == [
            LogCoverageTests.Written(.notice, "shown parts=12"),
            LogCoverageTests.Written(.warning, "validationFailed part=line1 reason=missing"),
            LogCoverageTests.Written(.debug, "edited part=postalCode")
        ])
        #expect(log.sink.entries.allSatisfy { $0.category == "ui.address-form" })
    }

    @Test("Drawn, it writes that it shows and each part in error, under its own category, never what was typed")
    func drawnLogs() {
        let log = ComponentLog()
        let appText = LogCoverageTests.appText
        let address = PostalAddress(
            id: appText,
            label: appText,
            recipientName: appText,
            phoneNumber: appText,
            lines: [appText],
            city: appText,
            region: appText,
            postalCode: appText,
            instructions: appText
        )
        _ = Stage(Host(address, fields: Self.everyKind(error: Self.missing)).frame(width: 360).log(log.log))
        let own = log.sink.entries.filter { $0.category == AddressFormEvents.category }
        #expect(own.map(LogCoverageTests.Written.init) == [
            LogCoverageTests.Written(.notice, "shown parts=12"),
            LogCoverageTests.Written(.warning, "validationFailed part=city reason=missing")
        ])
        #expect(log.sink.entries.allSatisfy { !$0.message.contains(appText) })
    }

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
            isRequired: true
        )))
        #expect(applied.contains(PhoneFieldLook.codeAccessibility(Self.india)))
        #expect(applied.contains(ChipGroupLook.accessibility(title: Text(verbatim: "Save as"))))
    }

    @Test("A group's name is its label, with required after it where the part must be filled in")
    func groupName() {
        let required = LabelledInputLook.groupAccessibility(label: Text(verbatim: "Mobile number"), isRequired: true)
        #expect(required.element == .container)
        #expect(AccessibilityWords(required).label == "Mobile number, required")
        let optional = LabelledInputLook.groupAccessibility(label: Text(verbatim: "Mobile number"), isRequired: false)
        #expect(AccessibilityWords(optional).label == "Mobile number")
    }

    @Test(
        "Each label starts at the leading edge, in every theme and direction",
        arguments: Theme.Family.allCases, ComponentDirection.directions
    )
    func rightToLeft(family: Theme.Family, direction: LayoutDirection) throws {
        let typed = Host(fields: [.city(ComponentDirection.probe(ComponentDirection.red))]).frame(width: 300)
        try ComponentDirection.expect(
            ComponentDirection.red,
            isLeading: true,
            in: typed,
            family: family,
            direction: direction
        )
        let chosen = Host(fields: [
            .region(
                ComponentDirection.probe(ComponentDirection.blue),
                options: Self.regions,
                prompt: Text(verbatim: "-")
            )
        ])
        .frame(width: 300)
        try ComponentDirection.expect(
            ComponentDirection.blue,
            isLeading: true,
            in: chosen,
            family: family,
            direction: direction
        )
    }

    @Test(
        "Every kind of part draws inside a narrow phone, at the largest text size too",
        arguments: ScriptRenderingTests.textSizes
    )
    func largestText(textSize: DynamicTypeSize) throws {
        try ComponentScripts.expectInside(
            Host(fields: Self.everyKind(error: Self.missing)),
            textSize: textSize,
            width: ComponentScripts.narrowWidth
        )
    }

    @Test(
        "A label in each script shows whole, wrapping at the largest sizes",
        arguments: ScriptSample.all, ScriptRenderingTests.textSizes
    )
    func scripts(sample: ScriptSample, textSize: DynamicTypeSize) throws {
        try ComponentScripts.checkNarrowTitle(sample.title, textSize: textSize) { label in
            Host(fields: [.city(label)])
        }
        try ComponentScripts.checkNarrowTitle(sample.title, textSize: textSize) { label in
            Host(fields: [.phoneNumber(label, code: Self.india) {}])
        }
    }
}
