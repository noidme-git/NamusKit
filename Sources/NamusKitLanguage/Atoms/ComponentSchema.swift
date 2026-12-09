/// What a component takes: its properties, slots, events and children, and how VoiceOver names it.
///
/// The kit that draws a component registers its schema into Core's `Registry`, and the ``Validator`` checks every node
/// against it: unknown or missing properties, wrong types, a binding to state of another type, an event the component
/// doesn't have. Apps register their own components, named `app.<Name>`, the same way.
///
/// ```swift
/// registry.add(ComponentSchema("Chip",
///     properties: [.value("title", .text, isRequired: true), .value("isSelected", .bool)],
///     events: [.tap],
///     accessibleName: .required(property: "title")))
/// ```
public struct ComponentSchema: Identifiable, Hashable, Sendable {
    /// How a property may be given.
    public enum Input: String, Hashable, Sendable {
        /// A literal or a formula. A `text` property takes words, untranslated words, or a formula of type `string`.
        case value
        /// A literal only, known when the app is checked.
        case constant
        /// A binding to writable state of the property's type, which the component reads and writes.
        case binding
    }

    /// One property: an argument of the component's initialiser.
    public struct Property: Hashable, Sendable {
        /// The property's name, the initialiser's label.
        public let name: Identifier
        /// Its type.
        public let type: ValueType
        /// How it may be given.
        public let input: Input
        /// Whether every node must give it.
        public let isRequired: Bool

        /// A property.
        public init(_ name: Identifier, _ type: ValueType, input: Input = .value, isRequired: Bool = false) {
            self.name = name
            self.type = type
            self.input = input
            self.isRequired = isRequired
        }

        /// A property given a literal or a formula.
        public static func value(_ name: Identifier, _ type: ValueType, isRequired: Bool = false) -> Property {
            Property(name, type, input: .value, isRequired: isRequired)
        }

        /// A property given a literal only.
        public static func constant(_ name: Identifier, _ type: ValueType, isRequired: Bool = false) -> Property {
            Property(name, type, input: .constant, isRequired: isRequired)
        }

        /// A property given a binding to state.
        public static func binding(_ name: Identifier, _ type: ValueType, isRequired: Bool = false) -> Property {
            Property(name, type, input: .binding, isRequired: isRequired)
        }
    }

    /// One slot: a view-builder argument, named by its label.
    public struct Slot: Hashable, Sendable {
        /// The slot's name.
        public let name: Identifier
        /// Whether every node must fill it.
        public let isRequired: Bool

        /// A slot.
        public init(_ name: Identifier, isRequired: Bool = false) {
            self.name = name
            self.isRequired = isRequired
        }
    }

    /// One event a component reports, which a node's `on` may run actions for.
    public struct Event: Hashable, Sendable {
        /// The event's name.
        public let name: Identifier
        /// Whether the event is a person's own action, such as a tap. Only those may run capabilities that need one.
        public let isUserAction: Bool

        /// An event.
        public init(_ name: Identifier, isUserAction: Bool) {
            self.name = name
            self.isUserAction = isUserAction
        }

        /// A tap: a person's action.
        public static let tap = Event("tap", isUserAction: true)
        /// A submit, as from the keyboard's return key: a person's action.
        public static let submit = Event("submit", isUserAction: true)
        /// The node appeared: not a person's action.
        public static let appear = Event("appear", isUserAction: false)
        /// A bound value changed: not a person's action, since a binding can change without one.
        public static let change = Event("change", isUserAction: false)
    }

    /// Whether a component needs a name for VoiceOver.
    public enum AccessibleName: Hashable, Sendable {
        /// It doesn't: it's read from its content, or is decoration.
        case notRequired
        /// It does: from this property when given, or else from the node's `a11y.label`, unless the node is hidden.
        case required(property: Identifier?)
    }

    /// The component's type name.
    public let type: ComponentType
    /// Its properties.
    public let properties: [Property]
    /// Its slots.
    public let slots: [Slot]
    /// Its events.
    public let events: [Event]
    /// Whether it's a container that takes children.
    public let acceptsChildren: Bool
    /// Whether it needs a name for VoiceOver.
    public let accessibleName: AccessibleName

    /// The component's type name, which identifies it in a registry.
    public var id: ComponentType { type }

    /// A schema.
    public init(
        _ type: ComponentType,
        properties: [Property] = [],
        slots: [Slot] = [],
        events: [Event] = [],
        acceptsChildren: Bool = false,
        accessibleName: AccessibleName = .notRequired
    ) {
        self.type = type
        self.properties = properties
        self.slots = slots
        self.events = events
        self.acceptsChildren = acceptsChildren
        self.accessibleName = accessibleName
    }

    /// The property named `name`, or nil.
    public func property(named name: Identifier) -> Property? {
        properties.first { $0.name == name }
    }

    /// The components the language itself defines, which every vocabulary holds.
    static let builtIn: [ComponentSchema] = [
        ComponentSchema(
            .forEach,
            properties: [
                .value("items", .list(.named("Any")), isRequired: true),
                .value("key", .id, isRequired: true),
                .constant("as", .string)
            ],
            slots: [Slot("content", isRequired: true)]
        ),
        ComponentSchema(
            .dataPhase,
            properties: [.constant("data", .string, isRequired: true)],
            slots: [Slot("loading"), Slot("loaded", isRequired: true), Slot("empty"), Slot("failed")]
        ),
        ComponentSchema(.fragment, properties: [.constant("fragment", .string, isRequired: true)])
    ]
}
