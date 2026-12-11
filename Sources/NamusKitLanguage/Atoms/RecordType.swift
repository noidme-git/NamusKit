/// A record: named fields of declared types, such as a product's `id`, `title` and `price`.
///
/// Data files declare records for content; kits register the records their data providers and capabilities use into
/// Core's `Registry`, marking the fields that hold personal data.
///
/// Content of a record type is rebuilt field by field from this declaration: a field that isn't declared is dropped,
/// never carried along, so a server can't slip a value past the types.
public struct RecordType: Identifiable, Hashable, Sendable {
    /// One field of a record.
    public struct Field: Hashable, Sendable {
        /// The field's name.
        public let name: Identifier
        /// The field's type.
        public let type: ValueType
        /// Whether the field holds personal data, such as a name or a message's text.
        public let isSensitive: Bool

        /// A field.
        public init(_ name: Identifier, _ type: ValueType, isSensitive: Bool = false) {
            self.name = name
            self.type = type
            self.isSensitive = isSensitive
        }
    }

    /// The record's name, upper camel case, such as `Product`.
    public let name: String
    /// The fields, in the order they're declared.
    public let fields: [Field]

    /// The record's name, which identifies it in a registry.
    public var id: String { name }

    /// A record type. `name` must be upper camel case, 1 to 48 ASCII characters; the ``Vocabulary`` refuses others.
    public init(_ name: String, fields: [Field]) {
        self.name = name
        self.fields = fields
    }

    /// The field named `name`, or nil.
    public func field(named name: String) -> Field? {
        fields.first { $0.name.rawValue == name }
    }
}

/// An enumeration: a closed list of cases, each an identifier, such as `small`, `medium` and `large`.
///
/// A kit registers the enumerations its components' properties take, such as a button's styles, into Core's
/// `Registry`, and a literal or a formula given to such a property must be one of the cases.
public struct EnumerationType: Identifiable, Hashable, Sendable {
    /// The enumeration's name, upper camel case.
    public let name: String
    /// The cases, in order.
    public let cases: [Identifier]

    /// The enumeration's name, which identifies it in a registry.
    public var id: String { name }

    /// An enumeration type. `name` must be upper camel case; the ``Vocabulary`` refuses others.
    public init(_ name: String, cases: [Identifier]) {
        self.name = name
        self.cases = cases
    }
}

/// A typed parameter: of a capability, a data provider, a native screen or an endpoint.
public struct Parameter: Hashable, Sendable {
    /// The parameter's name.
    public let name: Identifier
    /// Its type. An optional type makes the parameter optional.
    public let type: ValueType
    /// Whether it may be given a sensitive value. Sensitive values given to it are never logged.
    public let isSensitive: Bool

    /// A parameter.
    public init(_ name: Identifier, _ type: ValueType, isSensitive: Bool = false) {
        self.name = name
        self.type = type
        self.isSensitive = isSensitive
    }
}
