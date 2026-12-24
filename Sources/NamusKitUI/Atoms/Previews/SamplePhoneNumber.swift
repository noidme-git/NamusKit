import Foundation

/// The phone numbers previews, the gallery's samples and the tests show, at any level: the range Ofcom keeps for
/// drama, +44 7700 900000 to +44 7700 900999, which is never given to a phone, so no number a sample shows is anyone's.
/// The one owner of a sample's number: a preview, a sample or a test asks it for one and writes no digits of its own.
///
/// ```swift
/// #Preview("Shared contact card") {
///     SharedContactCard("Asha", subtitle: Text(verbatim: SamplePhoneNumber.full), relation: .unknown) {
///     } onAction: { _ in
///     }
/// }
/// ```
package enum SamplePhoneNumber {
    /// The calling code the range is under: the United Kingdom's, 44.
    package static let callingCode = CallingCode(region: Locale.Region("GB"), number: 44)

    /// How many numbers the range holds: 1,000, ending 000 to 999.
    package static let count = 1_000

    /// The range's first number as a person types it after the calling code: "7700 900000".
    package static let national = national(0)

    /// The range's first number begun, too short for its calling code, as a field holds it before the number is
    /// whole: "7700 9".
    package static let partial = String(national.dropLast(5))

    /// The range's first number in full: "+44 7700 900000".
    package static let full = full(0)

    /// The range's first number's digits after the calling code, as a field that takes digits only holds them:
    /// "7700900000".
    package static let digits = national.filter(\.isNumber)

    /// The range's first number as a phone link: "tel:+447700900000".
    package static let link = "tel:+\(callingCode.number)" + digits

    /// The range's number that ends in `ending`, kept to 0 through 999, as a person types it after the calling code:
    /// "7700 900123" for 123.
    package static func national(_ ending: Int) -> String {
        "7700 900" + String(format: "%03d", min(max(ending, 0), count - 1))
    }

    /// The range's number that ends in `ending`, kept to 0 through 999, in full: "+44 7700 900123" for 123.
    package static func full(_ ending: Int) -> String {
        "+\(callingCode.number) " + national(ending)
    }
}
