extension PostalAddress {
    /// A part of a postal address people fill in: what an ``AddressForm`` asks for, and what a form's focus moves
    /// between and scrolls to.
    ///
    /// A form of the address alone keeps its focus as a part. A form of more, such as a checkout with a delivery and a
    /// billing address and an email, keeps its own fields and wraps the parts in them:
    ///
    /// ```swift
    /// enum CheckoutField: Hashable {
    ///     case delivery(PostalAddress.Part)
    ///     case billing(PostalAddress.Part)
    ///     case email
    /// }
    /// ```
    public enum Part: Sendable, Hashable {
        /// Who receives deliveries there.
        case recipientName
        /// The number to call on delivery.
        case phoneNumber
        /// A street line, by its place among the lines from 0.
        case line(Int)
        /// The area within the city.
        case locality
        /// A well-known place nearby.
        case landmark
        /// The city, town or village.
        case city
        /// The state, province or region, chosen from the app's list.
        case region
        /// The postal code.
        case postalCode
        /// What the person asks of whoever delivers there.
        case instructions
        /// What the person calls the address, chosen from the app's words.
        case label
        /// Whether it's the address to use unless the person picks another.
        case isDefault
    }
}
