import NamusKitCore

/// Everything a project may use beyond the language itself, collected from what kits and the app register: the
/// components nodes create, the capabilities actions call, the data providers sources read, the native screens
/// navigation reaches, and the records and enumerations they all use.
///
/// Each kit adds its registrations to Core's `Registry` at start-up, beside the service that does the work, and the
/// app adds its own components and screens the same way. The vocabulary is a value built once from that registry, and
/// read-only after: nothing a project holds can add to it.
///
/// ```swift
/// var registry = Registry()
/// messenger.register(into: &registry)          // adds Capability("message.send", …)
/// registry.add(ComponentSchema("app.VideoView", properties: [.value("callID", .id, isRequired: true)]))
/// let vocabulary = Vocabulary(registry: registry, log: log)
/// ```
///
/// A registration that breaks the language's rules, such as a record with an invalid name or a capability that takes
/// a built-in capability's name, is kept out and reported in ``problems``; a project validated against a vocabulary
/// with problems is refused, so a mistake in Swift can't pass unnoticed.
public struct Vocabulary: Sendable {
    /// The file diagnostics about registrations name, since registrations live in Swift, not in a project's files.
    public static let registryFile = "registry"

    /// The components, by type: the language's own (`ForEach`, `DataPhase`, `Fragment`) and every one registered.
    public let components: [ComponentType: ComponentSchema]
    /// The capabilities registered, by name. The built-in ones (`api.send`, `link.open`, `share.show`,
    /// `permission.request`) aren't registered: the renderer provides them.
    public let capabilities: [QualifiedName: Capability]
    /// The data providers registered, by name.
    public let providers: [QualifiedName: DataProvider]
    /// The screens the app draws in Swift, by identifier.
    public let nativeScreens: [Identifier: NativeScreen]
    /// The records registered on their own or used by a provider, by name.
    public let records: [String: RecordType]
    /// The enumerations registered on their own or used by a provider, by name.
    public let enumerations: [String: EnumerationType]
    /// What's wrong with the registrations. Empty for a vocabulary a project can be validated against.
    public let problems: [Diagnostic]

    /// The vocabulary of everything `registry` holds.
    ///
    /// - Parameters:
    ///   - registry: What kits and the app registered: values of ``ComponentSchema``, ``Capability``,
    ///     ``DataProvider``, ``NativeScreen``, ``RecordType`` and ``EnumerationType``.
    ///   - log: Where the vocabulary notes what it collected and what it refused, under "language.vocabulary".
    public init(registry: Registry, log: Log = .disabled) {
        var log = log
        log.category = "language.vocabulary"
        var collector = Collector()
        collector.collect(registry)
        components = collector.components
        capabilities = collector.capabilities
        providers = collector.providers
        nativeScreens = collector.nativeScreens
        records = collector.records
        enumerations = collector.enumerations
        problems = collector.problems
        for problem in collector.problems {
            log.warning("Refused a registration: \(public: problem.code.number) \(public: problem.code.rawValue)")
        }
        log.info("""
            Collected a vocabulary of \(components.count) component(s), \(capabilities.count) capability(ies), \
            \(providers.count) provider(s), \(nativeScreens.count) native screen(s) and \
            \(records.count + enumerations.count) type(s)
            """)
    }

    /// The vocabulary of the language alone: its own components, and nothing registered.
    public init() {
        self.init(registry: Registry())
    }
}

/// Gathers registrations, keeping out the ones that break the rules.
private struct Collector {
    var components: [ComponentType: ComponentSchema] = [:]
    var capabilities: [QualifiedName: Capability] = [:]
    var providers: [QualifiedName: DataProvider] = [:]
    var nativeScreens: [Identifier: NativeScreen] = [:]
    var records: [String: RecordType] = [:]
    var enumerations: [String: EnumerationType] = [:]
    var problems: [Diagnostic] = []

    mutating func collect(_ registry: Registry) {
        for schema in ComponentSchema.builtIn { components[schema.type] = schema }

        // Types first, so everything else can refer to them.
        for record in registry.entries(of: RecordType.self) { add(record, at: ["records", record.name]) }
        for enumeration in registry.entries(of: EnumerationType.self) {
            add(enumeration, at: ["enumerations", enumeration.name])
        }
        let registeredProviders = registry.entries(of: DataProvider.self)
        for provider in registeredProviders {
            let pointer = ["providers", provider.name.rawValue]
            for enumeration in provider.enumerations {
                add(enumeration, at: pointer + ["enumerations", enumeration.name])
            }
            for record in [provider.item] + provider.records { add(record, at: pointer + ["records", record.name]) }
        }
        for (name, record) in records {
            for (index, field) in record.fields.enumerated() {
                checkType(field.type, at: ["records", name, "fields", String(index)], allowsText: false)
            }
        }

        for schema in registry.entries(of: ComponentSchema.self) { add(schema) }
        for capability in registry.entries(of: Capability.self) { add(capability) }
        for provider in registeredProviders { add(provider) }
        for screen in registry.entries(of: NativeScreen.self) { add(screen) }
    }

    // MARK: Types

    mutating func add(_ record: RecordType, at pointer: [String]) {
        guard isTypeName(record.name) else {
            return problem(
                .invalidFormat,
                pointer,
                "A record's name is upper camel case ASCII, 1 to 48 characters, such as Product."
            )
        }
        guard !record.fields.isEmpty else {
            return problem(.invalidFormat, pointer, "A record has at least one field.")
        }
        guard Set(record.fields.map(\.name)).count == record.fields.count else {
            return problem(.duplicateName, pointer, "A record names each field once.")
        }
        if let existing = records[record.name] {
            if existing != record {
                problem(.duplicateName, pointer, "Two registrations declare the record \(record.name) differently.")
            }
            return
        }
        guard enumerations[record.name] == nil else {
            return problem(.duplicateName, pointer, "\(record.name) is registered as an enumeration and as a record.")
        }
        records[record.name] = record
    }

    mutating func add(_ enumeration: EnumerationType, at pointer: [String]) {
        guard isTypeName(enumeration.name) else {
            return problem(
                .invalidFormat,
                pointer,
                "An enumeration's name is upper camel case ASCII, such as ButtonStyle."
            )
        }
        guard !enumeration.cases.isEmpty, Set(enumeration.cases).count == enumeration.cases.count else {
            return problem(.invalidFormat, pointer, "An enumeration has at least one case, each named once.")
        }
        if let existing = enumerations[enumeration.name] {
            if existing != enumeration {
                problem(
                    .duplicateName,
                    pointer,
                    "Two registrations declare the enumeration \(enumeration.name) differently."
                )
            }
            return
        }
        guard records[enumeration.name] == nil else {
            return problem(
                .duplicateName,
                pointer,
                "\(enumeration.name) is registered as a record and as an enumeration."
            )
        }
        enumerations[enumeration.name] = enumeration
    }

    // MARK: Registrations

    mutating func add(_ schema: ComponentSchema) {
        let pointer = ["components", schema.type.rawValue]
        guard !ComponentSchema.builtIn.contains(where: { $0.type == schema.type }) else {
            return problem(
                .duplicateName,
                pointer,
                "\(schema.type) is the language's own component; register another name."
            )
        }
        guard isUnique(schema.properties.map(\.name)), isUnique(schema.slots.map(\.name)),
            isUnique(schema.events.map(\.name))
        else {
            return problem(.duplicateName, pointer, "A component names each property, slot and event once.")
        }
        var isValid = true
        for (index, property) in schema.properties.enumerated() {
            let place = pointer + ["properties", String(index)]
            if property.type.unwrapped == .text, property.input != .value {
                problem(.invalidFormat, place, "A text property takes words or a formula, so its input is value.")
                isValid = false
            }
            isValid = checkType(property.type, at: place, allowsText: true) && isValid
        }
        if case .required(let property?) = schema.accessibleName, schema.property(named: property) == nil {
            problem(.unknownProperty, pointer, "The accessible name comes from a property the component doesn't have.")
            isValid = false
        }
        if isValid { components[schema.type] = schema }
    }

    mutating func add(_ capability: Capability) {
        let pointer = ["capabilities", capability.name.rawValue]
        guard !Capability.builtInNames.contains(capability.name) else {
            return problem(
                .duplicateName,
                pointer,
                "\(capability.name) is provided by the renderer itself; register another name."
            )
        }
        guard capability.name.parts.count >= 2 else {
            return problem(
                .invalidFormat,
                pointer,
                "A capability's name has an area and an action, such as message.send."
            )
        }
        guard checkParameters(capability.parameters, at: pointer) else { return }
        if let result = capability.result, !checkType(result, at: pointer + ["result"], allowsText: false) { return }
        capabilities[capability.name] = capability
    }

    mutating func add(_ provider: DataProvider) {
        let pointer = ["providers", provider.name.rawValue]
        guard provider.name.parts.count >= 2 else {
            return problem(
                .invalidFormat,
                pointer,
                "A provider's name has an area and a name, such as messages.timeline."
            )
        }
        guard checkParameters(provider.parameters, at: pointer), records[provider.item.name] == provider.item else {
            return
        }
        providers[provider.name] = provider
    }

    mutating func add(_ screen: NativeScreen) {
        guard checkParameters(screen.parameters, at: ["nativeScreens", screen.id.rawValue]) else { return }
        nativeScreens[screen.id] = screen
    }

    // MARK: Checks

    mutating func checkParameters(_ parameters: [Parameter], at pointer: [String]) -> Bool {
        guard isUnique(parameters.map(\.name)) else {
            problem(.duplicateName, pointer, "Each parameter is named once.")
            return false
        }
        var isValid = true
        for (index, parameter) in parameters.enumerated() {
            isValid =
                checkType(parameter.type, at: pointer + ["parameters", String(index)], allowsText: false) && isValid
        }
        return isValid
    }

    /// Whether every name `type` uses is a registered record or enumeration, and it's `text` only where allowed.
    @discardableResult
    mutating func checkType(_ type: ValueType, at pointer: [String], allowsText: Bool) -> Bool {
        switch type {
        case .optional(let wrapped):
            return checkType(wrapped, at: pointer, allowsText: allowsText)
        case .list(let element):
            return checkType(element, at: pointer, allowsText: false)
        case .text:
            guard allowsText else {
                problem(
                    .invalidType,
                    pointer,
                    "Only a component's property is text; content, arguments and results never are."
                )
                return false
            }
            return true
        case .named(let name):
            guard records[name] != nil || enumerations[name] != nil else {
                problem(.unknownType, pointer, "No registered record or enumeration is named \(name).")
                return false
            }
            return true
        default:
            return true
        }
    }

    func isTypeName(_ name: String) -> Bool {
        ASCII.isUpperCamelCase(Array(name.utf8), maximum: Identifier.maximumLength)
    }

    func isUnique<Element: Hashable>(_ elements: [Element]) -> Bool {
        Set(elements).count == elements.count
    }

    mutating func problem(_ code: Diagnostic.Code, _ tokens: [String], _ message: String) {
        problems.append(Diagnostic(code, file: Vocabulary.registryFile, at: JSONPointer(tokens: tokens), message))
    }
}
