import NamusKitCore
import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI

/// What the form organisms share to write their parts' events and join a larger form: which problems are new, which
/// typed part was edited once the focus leaves it, and which of their parts the form's focus is on.
@MainActor
struct FormPartsTests {
    /// A checkout's fields: a delivery and a billing address, each wrapping its parts, and an email.
    enum CheckoutField: Hashable {
        case delivery(PostalAddress.Part)
        case billing(PostalAddress.Part)
        case email
    }

    /// A checkout's form: two address forms and an email, all in one focus, as one form template holds them.
    struct Checkout: View {
        let delivery: [AddressForm<CheckoutField>.Field]
        let billing: [AddressForm<CheckoutField>.Field]
        @State private var deliveryAddress = AddressFormTests.address
        @State private var billingAddress = PostalAddress(id: "billing")
        @State private var email = ""
        @FocusState private var focus: CheckoutField?

        var body: some View {
            VStack {
                AddressForm(address: $deliveryAddress, fields: delivery, focus: $focus, equals: CheckoutField.delivery)
                AddressForm(address: $billingAddress, fields: billing, focus: $focus, equals: CheckoutField.billing)
                FormField(Text(verbatim: "Email"), text: $email)
                    .formField(CheckoutField.email, focus: $focus)
            }
        }
    }

    @Test("A part's problem is written as it appears or changes, in the form's order; on the first look, every one")
    func newProblems() {
        let order: [PostalAddress.Part] = [.recipientName, .city, .postalCode]
        let first: [PostalAddress.Part: ValidationMessage.Reason] = [.postalCode: .format, .city: .missing]
        #expect(FormParts.newProblems(from: first, to: first, in: order) == [.city, .postalCode])
        let next: [PostalAddress.Part: ValidationMessage.Reason] = [.postalCode: .tooShort, .recipientName: .missing]
        #expect(FormParts.newProblems(from: first, to: next, in: order) == [.recipientName, .postalCode])
        #expect(FormParts.newProblems(from: next, to: [:], in: order) == [])
    }

    @Test("A typed part counts as edited when the focus leaves it changed, not as each letter is typed")
    func editsSettle() {
        var address = AddressFormTests.address
        var edits = FormEdits<PostalAddress.Part>()
        let text = { (part: PostalAddress.Part) in AddressFormLook.text(of: part, in: address) }
        #expect(edits.focusMoved(to: .city, text: text) == nil)
        address.city = "Mysuru"
        #expect(edits.focusMoved(to: .postalCode, text: text) == .city)
        #expect(edits.focusMoved(to: nil, text: text) == nil, "the postal code wasn't changed")
        #expect(edits.focusMoved(to: .region, text: text) == nil)
        #expect(edits.focusMoved(to: nil, text: text) == nil, "a region is chosen, never typed")
    }

    @Test("A form's focus is on the part it wraps, and on none of its parts while it's on a field outside the form")
    func focusedPart() {
        let parts: [PostalAddress.Part] = [.recipientName, .city]
        let delivery = CheckoutField.delivery
        #expect(FormParts.part(focusedAt: CheckoutField.delivery(.city), in: parts, focusValue: delivery) == .city)
        #expect(FormParts.part(focusedAt: CheckoutField.billing(.city), in: parts, focusValue: delivery) == nil)
        #expect(FormParts.part(focusedAt: CheckoutField.email, in: parts, focusValue: delivery) == nil)
        #expect(FormParts.part(focusedAt: CheckoutField?.none, in: parts, focusValue: delivery) == nil)
        #expect(FormParts.part(focusedAt: PostalAddress.Part.city, in: parts) { $0 } == .city, "a form of the parts")
    }

    @Test("Each field's problem by its part, the first where a part is given twice; a fine field has none")
    func problems() {
        let missing = ValidationMessage(String("Enter a city"), reason: .missing)
        let short = ValidationMessage(String("Too short"), reason: .tooShort)
        let fields: [AddressFormTests.Field] = [
            .city(Text(verbatim: "City"), error: missing),
            .postalCode(Text(verbatim: "PIN code")),
            .city(Text(verbatim: "Town"), error: short)
        ]
        #expect(FormParts.problems(of: fields) == [.city: .missing])
    }

    /// An app keeps one list of an address's fields, its words and required marks, for a screen of saved addresses,
    /// whose focus is the address's parts, and for a checkout, whose focus wraps them.
    @Test("One list of fields serves a form of any focus, an address form's and a review composer's alike")
    func fieldsServeEveryFocus() {
        #expect(AddressForm<PostalAddress.Part>.Field.self == AddressForm<CheckoutField>.Field.self)
        #expect(ReviewComposer<ReviewDraft.Part>.Field.self == ReviewComposer<CheckoutField>.Field.self)
    }

    @Test("Two address forms in one form's focus draw and write apart, each part under its own form")
    func twoAddressForms() {
        let log = ComponentLog()
        let missing = ValidationMessage(String("Enter a city"), reason: .missing)
        let short = ValidationMessage(String("Enter a 6-digit PIN code"), reason: .tooShort)
        let checkout = Checkout(
            delivery: [.city(Text(verbatim: "Town or city"), isRequired: true, error: missing)],
            billing: [
                .city(Text(verbatim: "Town or city")),
                .postalCode(Text(verbatim: "PIN code"), isRequired: true, error: short)
            ]
        )
        _ = Stage(checkout.frame(width: 360).log(log.log))
        // Each form writes its own entries; which form's come first is SwiftUI's to choose.
        let own = log.sink.entries.filter { $0.category == AddressFormEvents.category }
        #expect(own.map(\.message).sorted() == [
            "shown parts=1",
            "shown parts=2",
            "validationFailed part=city reason=missing",
            "validationFailed part=postalCode reason=tooShort"
        ])
        let applied = AppliedAccessibilityReading.values(in: checkout.frame(width: 360))
        let city = Text(verbatim: "Town or city")
        let delivery = FormFieldLook.inputAccessibility(label: city, isRequired: true, error: missing)
        let billing = FormFieldLook.inputAccessibility(label: city, isRequired: false, error: nil)
        #expect(applied.contains(delivery), "the delivery address's city")
        #expect(applied.contains(billing), "the billing address's city")
    }
}
