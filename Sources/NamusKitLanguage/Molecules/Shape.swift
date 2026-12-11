/// A rule a string follows: a JSON Schema pattern and lengths, and the same rule in Swift.
///
/// The pattern is what editors see in the exported schema; ``matches`` is what the reader runs. For the names the
/// reader meets most, ``matches`` is written by hand over ASCII bytes; for the rest it runs the pattern itself.
/// The kit's tests hold each hand-written rule to its pattern over a corpus of good and bad text.
struct StringRule: Sendable {
    /// What the rule asks for, in words, for diagnostics.
    let explanation: String
    /// The JSON Schema pattern; nil for any text.
    let pattern: String?
    /// A JSON Schema pattern the text must not match, which the schema writes as `not`; nil for none. Patterns stay
    /// within what every regular expression engine reads, with no lookaround, so the schema validates the same in
    /// every language's tools.
    let excludedPattern: String?
    /// The fewest characters, counted as Unicode scalars, as JSON Schema counts them.
    let minimumLength: Int?
    /// The most characters.
    let maximumLength: Int?
    /// Whether text follows the pattern.
    let matches: @Sendable (String) -> Bool

    /// A rule checked by a hand-written matcher.
    init(
        _ explanation: String,
        pattern: String?,
        excludedPattern: String? = nil,
        minimumLength: Int? = nil,
        maximumLength: Int? = nil,
        matches: @escaping @Sendable (String) -> Bool
    ) {
        self.explanation = explanation
        self.pattern = pattern
        self.excludedPattern = excludedPattern
        self.minimumLength = minimumLength
        self.maximumLength = maximumLength
        self.matches = matches
    }

    /// A rule checked by running its pattern, matching by Unicode scalar as JSON Schema does.
    static func regex(_ explanation: String, _ pattern: String, maximumLength: Int? = nil) -> StringRule {
        StringRule(explanation, pattern: pattern, maximumLength: maximumLength) { text in
            guard let regex = try? Regex(pattern) else { return false }
            return (try? regex.matchingSemantics(.unicodeScalar).wholeMatch(in: text)) != nil
        }
    }

    /// Any text within the lengths.
    static func length(_ explanation: String, minimum: Int? = nil, maximum: Int?) -> StringRule {
        StringRule(explanation, pattern: nil, minimumLength: minimum, maximumLength: maximum) { _ in true }
    }
}

/// The shape a JSON value must have: the one description of the format that both the reader checks and the schema
/// writer exports, so the two can't drift apart.
indirect enum Shape: Sendable {
    /// `true` or `false`.
    case boolean
    /// A whole number within bounds.
    case integer(minimum: Int?, maximum: Int?)
    /// A number within bounds; `exclusiveMinimum` makes the minimum itself out of bounds.
    case number(minimum: Double?, maximum: Double?, exclusiveMinimum: Bool)
    /// A string following a rule.
    case string(StringRule)
    /// One of a closed list of strings.
    case choice([String])
    /// Exactly this string.
    case constant(String)
    /// `null`.
    case null
    /// An array of one shape.
    case array(Shape, minimum: Int, maximum: Int, isUnique: Bool)
    /// An object whose keys follow a rule, all of one shape.
    case map(keys: StringRule, values: Shape, minimum: Int, maximum: Int)
    /// An object with fixed keys. Every such object is closed: a key it doesn't list is an error.
    case object(ObjectShape)
    /// One of several shapes.
    case oneOf([Shape])
    /// An object whose shape a tag key chooses, such as an action's `do`.
    case tagged(TaggedShape)
    /// A shape named in the grammar's definitions, for sharing and recursion.
    case reference(String)

    /// A string with only a length limit.
    static func text(_ explanation: String, minimum: Int? = nil, maximum: Int?) -> Shape {
        .string(.length(explanation, minimum: minimum, maximum: maximum))
    }

    /// An array of up to `maximum` elements.
    static func list(_ element: Shape, minimum: Int = 0, maximum: Int, isUnique: Bool = false) -> Shape {
        .array(element, minimum: minimum, maximum: maximum, isUnique: isUnique)
    }
}

/// An object with fixed keys.
struct ObjectShape: Sendable {
    /// One key of an object.
    struct Field: Sendable {
        let name: String
        let shape: Shape
        let isRequired: Bool
    }

    /// The keys, in the order the schema lists them. `$comment` is allowed in every object besides these.
    let fields: [Field]
    /// Groups of keys of which exactly one group must be present, such as a source's `endpoint`, `provider`,
    /// `socket` or `static`; empty for no such rule.
    let exactlyOne: [[String]]

    init(_ fields: [Field], exactlyOne: [[String]] = []) {
        self.fields = fields
        self.exactlyOne = exactlyOne
    }

    func field(named name: String) -> Field? {
        fields.first { $0.name == name }
    }

    /// The comment allowed in every object.
    static let commentKey = "$comment"
}

/// An object whose shape a tag key chooses.
struct TaggedShape: Sendable {
    /// The key whose value chooses the shape.
    let tag: String
    /// The shape for each tag value. Each shape lists the tag among its fields.
    let cases: [(value: String, shape: ObjectShape)]
    /// The shape for any other tag value that follows the rule; nil when only the listed values are allowed.
    let otherwise: (rule: StringRule, shape: ObjectShape)?
}

extension ObjectShape.Field {
    /// A key every object of the shape has.
    static func key(_ name: String, _ shape: Shape) -> ObjectShape.Field {
        ObjectShape.Field(name: name, shape: shape, isRequired: true)
    }

    /// A key an object of the shape may have.
    static func optionalKey(_ name: String, _ shape: Shape) -> ObjectShape.Field {
        ObjectShape.Field(name: name, shape: shape, isRequired: false)
    }
}
