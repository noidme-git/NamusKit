import SwiftUI
import Testing
@testable import NamusKitUI

/// What the form organisms share to write their parts' events: which problems are new, and which typed part was
/// edited once the focus leaves it.
@MainActor
struct FormPartsTests {
    @Test("A part's problem is written as it appears or changes, in the form's order; on the first look, every one")
    func newProblems() {
        let order: [AddressForm.Part] = [.recipientName, .city, .postalCode]
        let first: [AddressForm.Part: ValidationMessage.Reason] = [.postalCode: .format, .city: .missing]
        #expect(FormParts.newProblems(from: first, to: first, in: order) == [.city, .postalCode])
        let next: [AddressForm.Part: ValidationMessage.Reason] = [.postalCode: .tooShort, .recipientName: .missing]
        #expect(FormParts.newProblems(from: first, to: next, in: order) == [.recipientName, .postalCode])
        #expect(FormParts.newProblems(from: next, to: [:], in: order) == [])
    }

    @Test("A typed part counts as edited when the focus leaves it changed, not as each letter is typed")
    func editsSettle() {
        var address = AddressFormTests.address
        var edits = FormEdits<AddressForm.Part>()
        let text = { (part: AddressForm.Part) in AddressFormLook.text(of: part, in: address) }
        #expect(edits.focusMoved(to: .city, text: text) == nil)
        address.city = "Mysuru"
        #expect(edits.focusMoved(to: .postalCode, text: text) == .city)
        #expect(edits.focusMoved(to: nil, text: text) == nil, "the postal code wasn't changed")
        #expect(edits.focusMoved(to: .region, text: text) == nil)
        #expect(edits.focusMoved(to: nil, text: text) == nil, "a region is chosen, never typed")
    }
}
