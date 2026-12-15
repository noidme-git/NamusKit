/// What the host an app is built for registered (spec 1.6, 8.1): its atoms, with their properties, slots and events;
/// its enumerations and record types; its capabilities; its data providers; its native screens; and the roles it
/// adds to `SurfaceRole`.
///
/// The vocabulary is an input of the check, and it only grows (G9): a new version of a host adds names, and never
/// changes one it has. Its atoms, native screens, record types and enumerations share one set of TypeNames with the
/// project's own declarations (8.3).
public struct Vocabulary: Sendable {
    /// The atoms: the components the host draws.
    public var atoms: [Atom]
    /// The enumerations. Each is open (G8): a later version may add a case.
    public var enumerations: [Enumeration]
    /// The record types.
    public var records: [Record]
    /// The capabilities, each by its qualified name, such as `camera.scan`.
    public var capabilities: [Capability]
    /// The names of the data providers a source may read.
    public var providers: [String]
    /// The screens the host draws itself.
    public var nativeScreens: [NativeScreen]
    /// The roles it adds to the built-in `SurfaceRole`, such as `tile` (8.5.1). The permissions it adds to
    /// `Permission` are those its capabilities ask for.
    public var surfaceRoles: [String]

    /// A vocabulary of these registrations.
    public init(
        atoms: [Atom] = [],
        enumerations: [Enumeration] = [],
        records: [Record] = [],
        capabilities: [Capability] = [],
        providers: [String] = [],
        nativeScreens: [NativeScreen] = [],
        surfaceRoles: [String] = []
    ) {
        self.atoms = atoms
        self.enumerations = enumerations
        self.records = records
        self.capabilities = capabilities
        self.providers = providers
        self.nativeScreens = nativeScreens
        self.surfaceRoles = surfaceRoles
    }
}

extension Vocabulary {
    /// The TypeNames the vocabulary takes (8.3): its atoms, native screens, record types and enumeration types.
    var typeNames: Set<String> {
        Set(atoms.map(\.name) + nativeScreens.map(\.typeName) + records.map(\.name) + enumerations.map(\.name))
    }

    /// The native screen called by `typeName` (8.9.1), if any.
    func nativeScreen(named typeName: String) -> NativeScreen? {
        nativeScreens.first { $0.typeName == typeName }
    }

    /// The first name of each capability, such as `camera` for `camera.capture` (8.4.1).
    var capabilityFirstNames: Set<String> {
        Set(capabilities.compactMap { $0.name.split(separator: ".").first.map(String.init) })
    }
}

extension Vocabulary {
    /// One component the host draws (spec 8.1, 12.3).
    public struct Atom: Sendable {
        /// The atom's TypeName, such as `Text`.
        public var name: String
        /// The one property written without a label, if any (8.9.2).
        public var unlabelled: Parameter?
        /// The other properties, each written with its label, in the order they're written in (8.9.2).
        public var labelled: [Parameter]
        /// The names of the slots it takes, other than `content`.
        public var slots: [String]
        /// Whether the views of a call's block are its children.
        public var takesChildren: Bool
        /// The events it reports.
        public var events: [Event]
        /// Whether it needs a name for VoiceOver, and where the name may come from (8.10.1).
        public var accessibleName: AccessibleName

        /// An atom.
        public init(
            _ name: String,
            unlabelled: Parameter? = nil,
            labelled: [Parameter] = [],
            slots: [String] = [],
            takesChildren: Bool = false,
            events: [Event] = [],
            accessibleName: AccessibleName = .notNeeded
        ) {
            self.name = name
            self.unlabelled = unlabelled
            self.labelled = labelled
            self.slots = slots
            self.takesChildren = takesChildren
            self.events = events
            self.accessibleName = accessibleName
        }
    }

    /// How a parameter's value is given.
    public enum Input: Sendable {
        /// Any value of the type.
        case value
        /// A constant (8.5.7).
        case constant
        /// A binding reference to a state of the type, which the atom may write (`binding T`).
        case binding
    }

    /// A parameter of an atom, a capability or a native screen: one property, with its type and how it's given.
    public struct Parameter: Sendable {
        /// The parameter's name, the label it's written with.
        public var name: String
        /// Its type.
        public var type: StaticType
        /// How a value is given.
        public var input: Input
        /// Whether every call gives it.
        public var isRequired: Bool
        /// Whether its value may be personal data; a capability's or a native screen's parameter only (8.6).
        public var isSensitive: Bool

        /// A parameter.
        public init(
            _ name: String, _ type: StaticType, input: Input = .value, isRequired: Bool = false,
            isSensitive: Bool = false
        ) {
            self.name = name
            self.type = type
            self.input = input
            self.isRequired = isRequired
            self.isSensitive = isSensitive
        }
    }

    /// An event an atom reports.
    public struct Event: Sendable {
        /// The event's name, such as `tap`.
        public var name: String
        /// Whether a person's own action reports it, as a tap is.
        public var isPersonsAction: Bool

        /// An event.
        public init(_ name: String, isPersonsAction: Bool) {
            self.name = name
            self.isPersonsAction = isPersonsAction
        }
    }

    /// Whether an atom needs a name for VoiceOver (spec 8.10.1).
    public enum AccessibleName: Sendable {
        /// It doesn't.
        case notNeeded
        /// It does: from this property when one is named, and otherwise from the `a11y` modifier only.
        case needed(fromProperty: String?)
    }

    /// An enumeration the host declares.
    public struct Enumeration: Sendable {
        /// Its TypeName.
        public var name: String
        /// Its cases, in order.
        public var cases: [String]

        /// An enumeration.
        public init(_ name: String, cases: [String]) {
            self.name = name
            self.cases = cases
        }
    }

    /// A record type the host declares.
    public struct Record: Sendable {
        /// Its TypeName.
        public var name: String
        /// Its fields, in order.
        public var fields: [Parameter]

        /// A record type.
        public init(_ name: String, fields: [Parameter]) {
            self.name = name
            self.fields = fields
        }
    }

    /// A capability: an effect the host runs, such as scanning a code.
    public struct Capability: Sendable {
        /// Its qualified name, such as `camera.scan`. The first name is kept by the language (8.3).
        public var name: String
        /// Its parameters, each written with its label, in order.
        public var parameters: [Parameter]
        /// The type of its result, or nil when it gives none.
        public var result: StaticType?
        /// Whether it runs only from a person's own action.
        public var needsPersonsAction: Bool
        /// The permission it asks for, if any (0.1 §13): a case of `Permission`, which the vocabulary adds when the
        /// language doesn't build it in (8.5.1).
        public var permission: String?

        /// A capability.
        public init(_ name: String, parameters: [Parameter] = [], result: StaticType? = nil,
                    needsPersonsAction: Bool = false, permission: String? = nil) {
            self.name = name
            self.parameters = parameters
            self.result = result
            self.needsPersonsAction = needsPersonsAction
            self.permission = permission
        }
    }

    /// A screen the host draws itself, named by its 0.1 identifier, such as `scanner`, and called with the first
    /// letter made upper case: `Scanner(…)`.
    public struct NativeScreen: Sendable {
        /// Its 0.1 identifier, which lowering writes (9.1).
        public var id: String
        /// Its parameters, each written with its label, in order.
        public var parameters: [Parameter]

        /// The TypeName the source calls it by (8.9.1): its identifier with the first letter made upper case, so
        /// that 9.1's id rule gives the identifier back.
        public var typeName: String {
            id.prefix(1).uppercased() + id.dropFirst()
        }

        /// A native screen.
        public init(_ id: String, parameters: [Parameter] = []) {
            self.id = id
            self.parameters = parameters
        }
    }
}
