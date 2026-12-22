import SwiftUI

extension AddressForm {
    /// One part the form asks for, with its label in the app's words and, where people fill it in, whether it must be
    /// filled in and what's wrong with it.
    ///
    /// It holds the app's ``ValidationMessage`` and its action to choose a code, so it isn't `Sendable`: make the
    /// fields where the form is drawn, on the main actor.
    public struct Field {
        /// The part of the address it edits.
        public let part: PostalAddress.Part
        /// What the part is, in the app's words, above it.
        let label: Text
        /// Whether the part must be filled in: its label is marked, and VoiceOver says "required".
        let isRequired: Bool
        /// What's wrong with what's there, under it; nil while it's fine.
        let error: ValidationMessage?
        /// How it's filled in.
        let input: AddressFormInput

        /// Who receives deliveries there: a name, typed.
        ///
        /// - Parameters:
        ///   - label: What the part is, such as "Full name".
        ///   - isRequired: Whether it must be filled in; false by default.
        ///   - error: What's wrong with it; nil while it's fine.
        public static func recipientName(
            _ label: Text,
            isRequired: Bool = false,
            error: ValidationMessage? = nil
        ) -> Field {
            typed(.recipientName, label, isRequired: isRequired, error: error)
        }

        /// The number to call on delivery, after the app's calling code, which a tap asks the app to change.
        ///
        /// - Parameters:
        ///   - label: What the part is, such as "Mobile number".
        ///   - code: The calling code chosen, from the app's list.
        ///   - isRequired: Whether it must be filled in; false by default.
        ///   - error: What's wrong with the number; nil while it's fine. The field's edge shows it too.
        ///   - onChooseCode: What a tap on the code does: show the app's list of codes.
        public static func phoneNumber(
            _ label: Text,
            code: CallingCode,
            isRequired: Bool = false,
            error: ValidationMessage? = nil,
            onChooseCode: @escaping () -> Void
        ) -> Field {
            Field(
                part: .phoneNumber,
                label: label,
                isRequired: isRequired,
                error: error,
                input: .phone(code: code, onChooseCode: onChooseCode)
            )
        }

        /// A street line, typed: the first, 0, such as the house, then the next, such as the street.
        ///
        /// - Parameters:
        ///   - index: The line's place among the lines, from 0.
        ///   - label: What the line holds, such as "Flat, house, building".
        ///   - isRequired: Whether it must be filled in; false by default.
        ///   - error: What's wrong with it; nil while it's fine.
        public static func line(
            _ index: Int,
            _ label: Text,
            isRequired: Bool = false,
            error: ValidationMessage? = nil
        ) -> Field {
            typed(.line(index), label, isRequired: isRequired, error: error)
        }

        /// The area within the city, typed.
        ///
        /// - Parameters:
        ///   - label: What the part is, such as "Locality".
        ///   - isRequired: Whether it must be filled in; false by default.
        ///   - error: What's wrong with it; nil while it's fine.
        public static func locality(_ label: Text, isRequired: Bool = false, error: ValidationMessage? = nil) -> Field {
            typed(.locality, label, isRequired: isRequired, error: error)
        }

        /// A well-known place nearby that helps find the address, typed.
        ///
        /// - Parameters:
        ///   - label: What the part is, such as "Landmark".
        ///   - isRequired: Whether it must be filled in; false by default.
        ///   - error: What's wrong with it; nil while it's fine.
        public static func landmark(_ label: Text, isRequired: Bool = false, error: ValidationMessage? = nil) -> Field {
            typed(.landmark, label, isRequired: isRequired, error: error)
        }

        /// The city, town or village, typed.
        ///
        /// - Parameters:
        ///   - label: What the part is, such as "Town or city".
        ///   - isRequired: Whether it must be filled in; false by default.
        ///   - error: What's wrong with it; nil while it's fine.
        public static func city(_ label: Text, isRequired: Bool = false, error: ValidationMessage? = nil) -> Field {
            typed(.city, label, isRequired: isRequired, error: error)
        }

        /// The state, province or region, chosen from the app's list.
        ///
        /// - Parameters:
        ///   - label: What the part is, such as "State".
        ///   - options: The regions people choose from, in order, as the address keeps them. A region the address
        ///     holds that the list lacks is offered first, so nothing saved is lost.
        ///   - prompt: What shows while none is chosen, such as "Choose a state"; choosing it clears the region.
        ///   - isRequired: Whether one must be chosen; false by default.
        ///   - error: What's wrong with the choice; nil while it's fine.
        public static func region(
            _ label: Text,
            options: [String],
            prompt: Text,
            isRequired: Bool = false,
            error: ValidationMessage? = nil
        ) -> Field {
            Field(
                part: .region,
                label: label,
                isRequired: isRequired,
                error: error,
                input: .region(options: options, prompt: prompt)
            )
        }

        /// The postal code, typed. The kit checks no format: pass the app's check as the error.
        ///
        /// - Parameters:
        ///   - label: What the part is, such as "PIN code" or "ZIP code".
        ///   - isRequired: Whether it must be filled in; false by default.
        ///   - error: What's wrong with it; nil while it's fine.
        public static func postalCode(
            _ label: Text,
            isRequired: Bool = false,
            error: ValidationMessage? = nil
        ) -> Field {
            typed(.postalCode, label, isRequired: isRequired, error: error)
        }

        /// What the person asks of whoever delivers there, typed over as many lines as they write.
        ///
        /// - Parameters:
        ///   - label: What the part is, such as "Delivery instructions".
        ///   - limit: The most characters it takes, shown as a counter; none by default.
        ///   - error: What's wrong with it; nil while it's fine.
        public static func instructions(_ label: Text, limit: Int? = nil, error: ValidationMessage? = nil) -> Field {
            typed(.instructions, label, isRequired: false, error: error, axis: .vertical, limit: limit)
        }

        /// What the person calls the address, chosen from the app's words, kept in the address as given. Tapping the
        /// chosen one clears it.
        ///
        /// - Parameters:
        ///   - title: What's chosen, such as "Save as".
        ///   - options: The app's words for addresses, such as its words for home and work, each once.
        public static func label(_ title: Text, options: [String]) -> Field {
            Field(part: .label, label: title, isRequired: false, error: nil, input: .labels(options))
        }

        /// Whether it's the address to use unless the person picks another, as a switch.
        ///
        /// - Parameter title: What the switch says, such as "Use as my default address".
        public static func isDefault(_ title: Text) -> Field {
            Field(part: .isDefault, label: title, isRequired: false, error: nil, input: .toggle)
        }

        /// A part people type in, along `axis`, with at most `limit` characters where there is one.
        private static func typed(
            _ part: PostalAddress.Part,
            _ label: Text,
            isRequired: Bool,
            error: ValidationMessage?,
            axis: Axis = .horizontal,
            limit: Int? = nil
        ) -> Field {
            let input = AddressFormInput.typed(axis: axis, limit: limit)
            return Field(part: part, label: label, isRequired: isRequired, error: error, input: input)
        }
    }
}

extension AddressForm.Field: FormPartField {}
