/// A value given to an argument: a constant, or a formula computed at run time.
///
/// Written as a JSON literal or as `{"=": "…"}`. The two are told apart by their JSON shape, never by what a string
/// holds.
public enum ArgumentValue: Hashable, Sendable {
    /// A constant.
    case literal(Literal)
    /// A formula.
    case formula(Formula)
}

/// Words for a person to read, from the app's String Catalog: `{"string": "cart.count", "args": [{"=": "app.count"}]}`.
///
/// Arguments are positional, as the catalog's format places them (`%1$@`, `%2$lld`), never named: JSON objects have
/// no order to carry one. A sentence with values in it is always a key with arguments, never text built by a formula.
public struct LocalizedText: Hashable, Sendable {
    /// The key in the String Catalog.
    public let key: StringKey
    /// The values the words' format places, in order.
    public let arguments: [ArgumentValue]

    /// Words with `key` and `arguments`.
    public init(key: StringKey, arguments: [ArgumentValue] = []) {
        self.key = key
        self.arguments = arguments
    }
}

/// What a component's property, a modifier or an accessibility label is given. Each form has its own JSON shape:
///
/// | Form | JSON |
/// |---|---|
/// | ``literal(_:)`` | `true`, `3`, `"prominent"` |
/// | ``formula(_:)`` | `{"=": "item.title"}` |
/// | ``localized(_:)`` | `{"string": "product.addToCart"}` |
/// | ``verbatim(_:)`` | `{"verbatim": "ACME"}` |
/// | ``binding(_:)`` | `{"bind": "screen.draft"}` |
public enum PropertyValue: Hashable, Sendable {
    /// A constant.
    case literal(Literal)
    /// A formula.
    case formula(Formula)
    /// Words from the String Catalog.
    case localized(LocalizedText)
    /// Words that are the same in every language, such as a brand name or a symbol, at most 200 characters.
    case verbatim(String)
    /// State a control reads and writes, such as a toggle's `isOn`.
    case binding(StatePath)
}
