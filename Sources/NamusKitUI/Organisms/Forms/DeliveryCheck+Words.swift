import SwiftUI

extension DeliveryCheckLook {
    /// "Postal code": the field's name, and what it shows while empty, where the app gives no label.
    static var postalCodeWords: LocalizedStringResource {
        LocalizedStringResource(
            "Postal code",
            bundle: #bundle,
            comment: """
                The name of a field on a product's page where the person types the postal code, such as a PIN code, \
                of where they want it delivered, to check whether and when it can be.
                """
        )
    }

    /// "Check", keyed as the delivery check's: the English alone is also a noun elsewhere.
    static var checkWords: LocalizedStringResource {
        LocalizedStringResource(
            "delivery-check.check",
            defaultValue: "Check",
            bundle: #bundle,
            comment: "The button beside a postal code field that checks whether a product can be delivered there."
        )
    }

    /// "Change", keyed as the delivery check's: the English alone is also a noun, as in money given back.
    static var changeWords: LocalizedStringResource {
        LocalizedStringResource(
            "delivery-check.change",
            defaultValue: "Change",
            bundle: #bundle,
            comment: """
                The button beside the postal code a product's delivery was checked for, which lets the person type \
                another one.
                """
        )
    }

    /// "Enter a valid postal code": under the field, where the app's rule refuses what was typed.
    static var invalidWords: LocalizedStringResource {
        LocalizedStringResource(
            "Enter a valid postal code",
            bundle: #bundle,
            comment: """
                An error under a postal code field, and VoiceOver's announcement of it, where what the person typed \
                isn't a postal code, such as too few digits.
                """
        )
    }

    /// "Couldn't check delivery. Try again.": under the field, where the app's check failed.
    static var failedWords: LocalizedStringResource {
        LocalizedStringResource(
            "Couldn't check delivery. Try again.",
            bundle: #bundle,
            comment: """
                An error under a postal code field, and VoiceOver's announcement of it, where checking whether the \
                product can be delivered failed, as when the network is down.
                """
        )
    }

    /// "Delivery available": announced where the product can be delivered to the code checked.
    static var availableWords: LocalizedStringResource {
        LocalizedStringResource(
            "Delivery available",
            bundle: #bundle,
            comment: """
                VoiceOver's announcement after checking a postal code, where the product can be delivered there; the \
                arrival, the fee and whether payment on delivery is taken show under the field.
                """
        )
    }

    /// "Delivery not available here": announced where the product can't be delivered to the code checked.
    static var unavailableWords: LocalizedStringResource {
        LocalizedStringResource(
            "Delivery not available here",
            bundle: #bundle,
            comment: """
                VoiceOver's announcement after checking a postal code, where the product can't be delivered there.
                """
        )
    }

    /// "Arrives": the name of the estimate's arrival.
    static var arrivesWords: LocalizedStringResource {
        LocalizedStringResource(
            "Arrives",
            bundle: #bundle,
            comment: "A label beside the days a product would arrive on, after checking a postal code."
        )
    }

    /// "Delivery fee": the name of what delivery costs.
    static var feeWords: LocalizedStringResource {
        LocalizedStringResource(
            "Delivery fee",
            bundle: #bundle,
            comment: "A label beside what delivering a product costs, or Free, after checking a postal code."
        )
    }

    /// "Pay on delivery": the name of whether the person can pay when it's delivered.
    static var payOnDeliveryWords: LocalizedStringResource {
        LocalizedStringResource(
            "Pay on delivery",
            bundle: #bundle,
            comment: """
                A label beside whether the person can pay when the product is delivered, such as cash on delivery, \
                after checking a postal code: Available or Unavailable.
                """
        )
    }

    /// "Available": payment on delivery is taken.
    static var availableValue: LocalizedStringResource {
        LocalizedStringResource(
            "Available",
            bundle: #bundle,
            comment: "Beside Pay on delivery, after checking a postal code: the person can pay when it's delivered."
        )
    }

    /// "Deliver to 560001": the postal code checked, shown with Change. VoiceOver reads the code a character at a
    /// time, as a code is read, never as a number.
    static func deliverTo(_ code: String) -> Text {
        Text(
            "Deliver to \(Text(verbatim: code).speechSpellsOutCharacters())",
            bundle: #bundle,
            comment: "The postal code a product's delivery was checked for, beside a Change button: Deliver to 560001."
        )
    }
}
