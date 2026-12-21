import NamusKitCore
import SwiftUI
@testable import NamusKitUI

extension LogCoverageTests {
    /// An address form over the address `address` holds, with its own focus, as a form template holds one.
    private struct AddressFormDrive: View {
        let address: Binding<PostalAddress>
        let fields: [AddressForm.Field]
        @FocusState private var focus: AddressForm.Part?

        var body: some View {
            AddressForm(address: address, fields: fields, focus: $focus)
        }
    }

    /// Draws an ``AddressForm`` whose words, address and calling code's chooser are the app's text, its city in
    /// error, then turns its default on as a person would, and returns what it writes.
    static func driveAddressForm(_ log: Log) -> [Written] {
        let address = HeldValue(PostalAddress(
            id: appText,
            label: appText,
            recipientName: appText,
            phoneNumber: appText,
            lines: [appText],
            city: appText,
            region: appText,
            postalCode: appText,
            instructions: appText
        ))
        let words = Text(verbatim: appText)
        let fields: [AddressForm.Field] = [
            .recipientName(words, isRequired: true),
            .phoneNumber(words, code: CallingCode(region: Locale.Region("IN"), number: 91)) {},
            .line(0, words),
            .city(words, error: ValidationMessage(String(appText), reason: .missing)),
            .region(words, options: [appText], prompt: words),
            .postalCode(words),
            .instructions(words),
            .label(words, options: [appText]),
            .isDefault(words)
        ]
        func form() -> some View {
            AddressFormDrive(address: address.binding, fields: fields).frame(width: 360).log(log)
        }
        let stage = Stage(form())
        address.value.isDefault = true
        stage.show(form())
        return [
            Written(.notice, "shown parts=9"),
            Written(.warning, "validationFailed part=city reason=missing"),
            Written(.debug, "edited part=isDefault")
        ]
    }
}
