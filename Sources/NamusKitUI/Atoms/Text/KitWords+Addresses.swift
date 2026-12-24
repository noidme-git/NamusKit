import SwiftUI

/// The kit's words for the parts of a postal address that more than one of its views names: "Postal code", as a
/// delivery check's field and an address form's say it. Declared here once, so it keeps one entry in the kit's
/// catalogue.
extension KitWords {
    /// "Postal code": the name of a field where a postal code is typed, where the app gives no name of its own.
    static var postalCode: LocalizedStringResource {
        LocalizedStringResource(
            "Postal code",
            bundle: #bundle,
            comment: """
                The name of a field where the person types a postal code, such as a PIN code: above a field on a \
                product's page that checks whether and when it can be delivered there, and above the postal code in \
                a form of an address's parts.
                """
        )
    }
}
