/// The type of a value: of state, a parameter, a field of content, a formula's result or a component's property.
///
/// Written in definitions as `integer`, `Product`, `list<Product>`, `money?` and the like. There's deliberately no
/// type for a node, a formula, an action, a URL or a string key, so no value from the network can ever be used as one.
public indirect enum ValueType: Hashable, Sendable, CustomStringConvertible {
    /// `true` or `false`.
    case bool
    /// A whole number. Integers beyond 2⁵³ travel as strings.
    case integer
    /// A double.
    case number
    /// An exact decimal, written as a string such as `"499.00"`: at most 18 digits, 8 after the point. Money never
    /// goes through a double.
    case decimal
    /// Text from content or state, at most 4,096 characters with no control characters, shown as it is.
    case string
    /// An identifier from content: 1 to 128 characters with no control characters, spaces or bidi overrides.
    case id
    /// A moment, written as RFC 3339 with an offset.
    case date
    /// A length of time, written as ISO 8601's `PnD` or `PTnHnMnS`.
    case duration
    /// An amount of money in one currency: `{"amount": "499.00", "currency": "EUR"}`.
    case money
    /// An image on one of the manifest's image hosts: `{"url": "https://…", "label": "…"}`. Formulas can read its
    /// label, never its URL.
    case image
    /// Words for a person to read: localised words, untranslated words, or a formula of type `string` shown as it
    /// is. Only components' properties have it; content and state never do.
    case text
    /// A record or an enumeration, declared in a data file or by a data provider, named in upper camel case.
    case named(String)
    /// A list of values of one type.
    case list(ValueType)
    /// A value that may be missing, or null.
    case optional(ValueType)

    /// The type written as text, or nil when the text isn't in the grammar: a built-in name or an upper camel case
    /// name, optionally inside `list<…>`, optionally followed by `?`. `text` can't be written: only Swift gives it.
    public init?(parsing text: String) {
        var body = Substring(text)
        let isOptional = body.hasSuffix("?")
        if isOptional { body = body.dropLast() }
        var isList = false
        if body.hasPrefix("list<") && body.hasSuffix(">") {
            isList = true
            body = body.dropFirst(5).dropLast()
        }
        guard let base = Self.base(named: body) else { return nil }
        let element = isList ? ValueType.list(base) : base
        self = isOptional ? .optional(element) : element
    }

    /// The type as it's written, such as `list<Product>?`.
    public var description: String {
        switch self {
        case .named(let name): name
        case .list(let element): "list<\(element)>"
        case .optional(let wrapped): "\(wrapped)?"
        default: Self.builtInNames.first { $0.value == self }?.key ?? "text"
        }
    }

    /// The type without its optionality.
    public var unwrapped: ValueType {
        if case .optional(let wrapped) = self { return wrapped.unwrapped }
        return self
    }

    /// Whether a value of this type may be missing.
    public var isOptional: Bool {
        if case .optional = self { return true }
        return false
    }

    /// The built-in types by the names definitions write them with.
    static let builtInNames: [String: ValueType] = [
        "bool": .bool, "integer": .integer, "number": .number, "decimal": .decimal, "string": .string, "id": .id,
        "date": .date, "duration": .duration, "money": .money, "image": .image
    ]

    /// A type that isn't a list or optional: a built-in name or a declared one.
    private static func base(named name: Substring) -> ValueType? {
        if let builtIn = builtInNames[String(name)] { return builtIn }
        guard ASCII.isUpperCamelCase(Array(name.utf8), maximum: Identifier.maximumLength) else { return nil }
        return .named(String(name))
    }

    /// The JSON Schema pattern of the written form; the parser holds it to the closed list of built-in names.
    static let pattern = "^(list<)?([a-z][A-Za-z]*|[A-Z][A-Za-z0-9]{0,47})(>)?\\??$"
}
