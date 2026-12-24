extension VerificationMark {
    /// What kind of detail an issuer checked: one most issuers check, or one of the issuer's own.
    ///
    /// It's coded by its kind's name, with a custom kind's own name beside it: `{"kind":"phone"}`, or
    /// `{"kind":"custom","name":"trade-licence"}`.
    public enum Kind: Sendable, Hashable, Codable {
        /// A phone number the person answered on.
        case phone
        /// An email address the person answered at.
        case email
        /// An identity document the issuer saw.
        case identity
        /// A business's registration, or its other papers.
        case business
        /// A photo the issuer matched to the person, such as their profile photo against one taken live.
        case photo
        /// A purchase the issuer saw the person make, such as of the thing they review.
        case purchase
        /// A kind the issuer names itself, by a name it keeps for it, such as "trade-licence": never shown.
        case custom(String)
    }
}

extension VerificationMark.Kind {
    /// The fields a kind is coded in.
    private enum CodingKeys: String, CodingKey {
        case kind
        case name
    }

    /// The names a kind is coded by.
    private enum Name: String, Codable {
        case phone
        case email
        case identity
        case business
        case photo
        case purchase
        case custom
    }

    /// Decodes a kind from its name and, for a custom kind, the issuer's own name for it.
    ///
    /// - Throws: `DecodingError` when the name is unknown, or a custom kind's own name is missing.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self = switch try container.decode(Name.self, forKey: .kind) {
        case .phone: .phone
        case .email: .email
        case .identity: .identity
        case .business: .business
        case .photo: .photo
        case .purchase: .purchase
        case .custom: .custom(try container.decode(String.self, forKey: .name))
        }
    }

    /// Encodes the kind's name and, for a custom kind, the issuer's own name for it.
    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .phone: try container.encode(Name.phone, forKey: .kind)
        case .email: try container.encode(Name.email, forKey: .kind)
        case .identity: try container.encode(Name.identity, forKey: .kind)
        case .business: try container.encode(Name.business, forKey: .kind)
        case .photo: try container.encode(Name.photo, forKey: .kind)
        case .purchase: try container.encode(Name.purchase, forKey: .kind)
        case .custom(let name):
            try container.encode(Name.custom, forKey: .kind)
            try container.encode(name, forKey: .name)
        }
    }
}
