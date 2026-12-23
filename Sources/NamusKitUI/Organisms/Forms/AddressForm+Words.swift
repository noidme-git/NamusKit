import SwiftUI

/// The address form's own words: the kit's names for the standard parts of an address, shown above each part the app
/// gives no label of its own. The postal code's and the phone number's are the words the kit's other views name those
/// fields by, ``KitWords/postalCode`` and ``PhoneField``'s number, so each keeps one entry in the catalogue.
extension AddressFormLook {
    /// "Full name": above the name of who receives deliveries at the address.
    static var fullNameWords: LocalizedStringResource {
        LocalizedStringResource(
            "Full name",
            bundle: #bundle,
            comment: """
                The name of a field in a form of an address's parts: the full name of who receives deliveries there.
                """
        )
    }

    /// "Address line 1": above the street line at `index`, counted from 0 and shown from 1, in the locale's digits.
    static func lineLabel(_ index: Int) -> Text {
        Text(
            "Address line \(index + 1, format: .number)",
            bundle: #bundle,
            comment: """
                The name of a street line in a form of an address's parts, with its place among the lines: Address \
                line 1, such as the house or building, Address line 2, such as the street. The number is a place, not \
                a count.
                """
        )
    }

    /// "Locality": above the area or neighbourhood within the city.
    static var localityWords: LocalizedStringResource {
        LocalizedStringResource(
            "Locality",
            bundle: #bundle,
            comment: "The name of a field in a form of an address's parts: the area or neighbourhood within the city."
        )
    }

    /// "Landmark": above a well-known place nearby that helps find the address.
    static var landmarkWords: LocalizedStringResource {
        LocalizedStringResource(
            "Landmark",
            bundle: #bundle,
            comment: """
                The name of a field in a form of an address's parts: a well-known place nearby that helps find the \
                address, such as a temple, a school or a shop.
                """
        )
    }

    /// "City": above the city, town or village.
    static var cityWords: LocalizedStringResource {
        LocalizedStringResource(
            "City",
            bundle: #bundle,
            comment: "The name of a field in a form of an address's parts: the city, town or village."
        )
    }

    /// "Region": above the state, province or region, chosen from the app's list.
    static var regionWords: LocalizedStringResource {
        LocalizedStringResource(
            "Region",
            bundle: #bundle,
            comment: """
                The name of a field in a form of an address's parts, where the person chooses the state, province or \
                region from a list.
                """
        )
    }

    /// "Delivery instructions": above what the person asks of whoever delivers there.
    static var instructionsWords: LocalizedStringResource {
        LocalizedStringResource(
            "Delivery instructions",
            bundle: #bundle,
            comment: """
                The name of a field in a form of an address's parts, where the person writes what they ask of whoever \
                delivers there, such as which gate to use.
                """
        )
    }
}
