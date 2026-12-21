/// A postal address, to show on a card or to edit in a form.
///
/// Every part is optional in practice: the app chooses which parts its forms ask for and leaves the rest empty, and
/// the views skip empty parts. The parts are `String`s rather than `Text`s because people type them, and a form edits
/// them in place. The kit does no geocoding and checks no postal codes; the app passes its own rules in. The country
/// code says which country's conventions the address follows, so the views can order its lines that way and a form
/// can pick its postal-code rule.
///
/// ```swift
/// PostalAddress(
///     id: "home",
///     label: "Home",
///     recipientName: recipient,
///     lines: ["Flat 4B", "2nd Cross Road"],
///     landmark: "Near the post office",
///     city: "Bengaluru",
///     region: "Karnataka",
///     postalCode: "560001",
///     countryCode: "IN",
///     instructions: "Leave it with the guard",
///     isDefault: true
/// )
/// ```
public struct PostalAddress: Sendable, Hashable, Identifiable {
    /// The address's identifier. The kit's logs write it only redacted.
    public var id: String
    /// What the person calls the address, such as "Home" or "Work".
    public var label: String
    /// Who receives deliveries there.
    public var recipientName: String
    /// The number to call on delivery.
    public var phoneNumber: String
    /// The street lines, such as the house and the street, in order.
    public var lines: [String]
    /// The area or neighbourhood within the city.
    public var locality: String
    /// A well-known place nearby that helps find the address.
    public var landmark: String
    /// The city, town or village.
    public var city: String
    /// The state, province or region.
    public var region: String
    /// The postal code: a PIN code, a ZIP code, a postcode.
    public var postalCode: String
    /// The country, as an upper-case ISO 3166-1 alpha-2 code such as "IN" or "US"; empty when the app doesn't say.
    /// A code given in lower case is kept in upper case, so "in" and "IN" are the same country.
    public var countryCode: String {
        get { upperCaseCountryCode }
        set { upperCaseCountryCode = newValue.uppercased() }
    }
    /// What the person asks of whoever delivers there, such as which gate to use or whom to leave it with, kept as
    /// they typed it, over as many lines as they wrote; empty for none. The kit's logs never write it.
    public var instructions: String
    /// Whether the person chose it as the address to use unless they pick another.
    public var isDefault: Bool

    private var upperCaseCountryCode: String

    /// Creates an address; every part is empty unless given.
    ///
    /// - Parameters:
    ///   - id: The address's identifier.
    ///   - label: What the person calls the address.
    ///   - recipientName: Who receives deliveries there.
    ///   - phoneNumber: The number to call on delivery.
    ///   - lines: The street lines, in order.
    ///   - locality: The area within the city.
    ///   - landmark: A well-known place nearby.
    ///   - city: The city, town or village.
    ///   - region: The state, province or region.
    ///   - postalCode: The postal code.
    ///   - countryCode: The country, as an ISO 3166-1 alpha-2 code; kept in upper case.
    ///   - instructions: What the person asks of whoever delivers there, as they typed it.
    ///   - isDefault: Whether it's the address to use unless the person picks another; false by default.
    public init(
        id: String,
        label: String = "",
        recipientName: String = "",
        phoneNumber: String = "",
        lines: [String] = [],
        locality: String = "",
        landmark: String = "",
        city: String = "",
        region: String = "",
        postalCode: String = "",
        countryCode: String = "",
        instructions: String = "",
        isDefault: Bool = false
    ) {
        self.id = id
        self.label = label
        self.recipientName = recipientName
        self.phoneNumber = phoneNumber
        self.lines = lines
        self.locality = locality
        self.landmark = landmark
        self.city = city
        self.region = region
        self.postalCode = postalCode
        self.upperCaseCountryCode = countryCode.uppercased()
        self.instructions = instructions
        self.isDefault = isDefault
    }
}
