import Foundation
@testable import NamusKitUI
import Testing

/// The samples' phone numbers stay in the range Ofcom keeps for drama, so no number a preview, a sample or a test
/// shows reaches a phone.
@Suite("Sample phone numbers")
struct SamplePhoneNumberTests {
    @Test("The first number is the range's first, typed after its code, begun, as digits, in full and as a link")
    func first() {
        #expect(SamplePhoneNumber.callingCode == CallingCode(region: Locale.Region("GB"), number: 44))
        #expect(SamplePhoneNumber.national == "7700 900000")
        #expect(SamplePhoneNumber.partial == "7700 9")
        #expect(SamplePhoneNumber.full == "+44 7700 900000")
        #expect(SamplePhoneNumber.digits == "7700900000")
        #expect(SamplePhoneNumber.link == "tel:+447700900000")
    }

    @Test("A number by its ending stays inside the range, an ending outside it kept to the range's ends")
    func endings() {
        #expect(SamplePhoneNumber.national(7) == "7700 900007")
        #expect(SamplePhoneNumber.full(123) == "+44 7700 900123")
        #expect(SamplePhoneNumber.full(999) == "+44 7700 900999")
        #expect(SamplePhoneNumber.full(1_000) == "+44 7700 900999")
        #expect(SamplePhoneNumber.full(-1) == "+44 7700 900000")
    }
}
