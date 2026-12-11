import Foundation

/// Whose node tree, state and parameters a check is about: a screen or a fragment.
enum Owner: Hashable, Sendable {
    case screen(Identifier)
    case fragment(Identifier)

    /// The name of the anonymous record that holds the owner's parameters.
    var parametersRecord: String {
        switch self {
        case .screen(let id): "#params.screen.\(id)"
        case .fragment(let id): "#params.fragment.\(id)"
        }
    }
}

/// One parameter of a screen or a fragment, for tracking which ones receive sensitive values.
struct ParameterKey: Hashable, Sendable {
    let owner: Owner
    let name: Identifier
}

/// The validator's whole-app pass: it resolves every reference, type-checks every formula and node, follows
/// sensitive values, and computes navigation, against the vocabulary.
///
/// Parameters receiving a sensitive value are found by repeating the pass until nothing new is found, since a
/// sensitive value can travel through several screens' parameters; only the last pass records diagnostics.
struct Linker {
    let project: ReadProject
    let manifest: Located<AppManifest>
    let vocabulary: Vocabulary
    let limits: Limits
    let configuration: BuildConfiguration

    private(set) var diagnostics: [Diagnostic] = []
    /// Whether this pass records diagnostics; the passes that only look for sensitive parameters don't.
    var isRecording = true

    var table = TypeTable()
    var records: [String: RecordType] = [:]
    var enumerations: [String: EnumerationType] = [:]
    var catalog: StringCatalog?
    var catalogPath: String?
    var bundledContent: [String: Value] = [:]
    var remoteSettings: Set<Identifier> = []

    // Collected by each pass over screens and fragments.
    var usedKeys: Set<String> = []
    var usedCapabilities: Set<QualifiedName> = []
    /// The screens each screen or fragment navigates to.
    var targets: [Owner: Set<Identifier>] = [:]
    /// How many times each screen or fragment inserts each fragment.
    var inserts: [Owner: [Identifier: Int]] = [:]
    /// The nodes each screen or fragment holds itself, without fragments inserted.
    var ownNodes: [Owner: Int] = [:]
    /// The node identifiers seen in the file being checked.
    var nodeIDs: Set<Identifier> = []
    /// The parameters known to receive sensitive values, and those this pass found.
    var sensitiveParameters: Set<ParameterKey> = []
    var discoveredSensitive: Set<ParameterKey> = []
    /// The named action lists of each screen that run from an event that isn't a person's own.
    var nonUserLists: [Identifier: Set<Identifier>] = [:]
    /// The fragments that insert themselves, directly or through others.
    var cyclicFragments: Set<Identifier> = []

    /// Whether the screen being checked has a title or a node marked as a header.
    var foundHeader = false
    /// How many nodes the app's screens hold, with fragments inserted; set once the pass has counted.
    var totalNodes = 0

    init(
        project: ReadProject,
        manifest: Located<AppManifest>,
        vocabulary: Vocabulary,
        limits: Limits,
        configuration: BuildConfiguration
    ) {
        self.project = project
        self.manifest = manifest
        self.vocabulary = vocabulary
        self.limits = limits
        self.configuration = configuration
    }

    // MARK: The pass

    mutating func link() {
        buildTypes()
        chooseCatalog()
        checkManifest()
        checkSettings()
        checkDataFiles()
        buildScopeTypes()
        collectRuns()
        checkFragmentGraph()

        // Find the parameters that receive sensitive values, then check once more, recording.
        isRecording = false
        for _ in 0..<16 {
            discoveredSensitive = []
            checkScreensAndFragments()
            guard !discoveredSensitive.isSubset(of: sensitiveParameters) else { break }
            sensitiveParameters.formUnion(discoveredSensitive)
        }
        isRecording = true
        checkScreensAndFragments()

        checkReachability()
        countNodes()
        checkStrings()
        checkCapabilitiesUsed()
    }

    /// The app, once the pass has found nothing wrong.
    func validatedApp(warnings: [Diagnostic]) -> ValidatedApp {
        ValidatedApp(
            manifest: manifest.value,
            screens: project.screens.mapValues(\.value),
            fragments: project.fragments.mapValues(\.value),
            themes: project.themes.mapValues(\.value),
            dataFiles: project.dataFiles.mapValues(\.value),
            settings: project.settings?.value,
            vocabulary: vocabulary,
            warnings: warnings,
            nodeCount: totalNodes,
            records: records,
            enumerations: enumerations,
            bundledContent: bundledContent
        )
    }

    mutating func checkScreensAndFragments() {
        usedKeys = []
        usedCapabilities = []
        targets = [:]
        inserts = [:]
        ownNodes = [:]
        buildParameterTypes()
        for id in project.screens.keys.sorted() {
            if let screen = project.screens[id] { check(screen) }
        }
        for id in project.fragments.keys.sorted() {
            if let fragment = project.fragments[id] { check(fragment) }
        }
    }

    // MARK: Reporting

    mutating func report(
        _ code: Diagnostic.Code,
        _ severity: Diagnostic.Severity = .error,
        file: String,
        at pointer: JSONPointer,
        _ message: String
    ) {
        guard isRecording else { return }
        diagnostics.append(Diagnostic(code, severity, file: file, at: pointer, message))
    }

    // MARK: Types

    /// Collects the records and enumerations of the data files and the vocabulary, and checks each field's type.
    mutating func buildTypes() {
        records = vocabulary.records
        enumerations = vocabulary.enumerations
        for id in project.dataFiles.keys.sorted() {
            guard let file = project.dataFiles[id] else { continue }
            for record in file.value.records {
                let pointer = JSONPointer.root.appending("types").appending(record.name)
                if records[record.name] != nil || enumerations[record.name] != nil {
                    report(
                        .duplicateName,
                        file: file.path,
                        at: pointer,
                        """
                        Another data file or a registration already declares \(record.name). Give this type another \
                        name.
                        """
                    )
                } else {
                    records[record.name] = record
                }
            }
            for enumeration in file.value.enumerations {
                let pointer = JSONPointer.root.appending("types").appending(enumeration.name)
                if records[enumeration.name] != nil || enumerations[enumeration.name] != nil {
                    report(
                        .duplicateName,
                        file: file.path,
                        at: pointer,
                        """
                        Another data file or a registration already declares \(enumeration.name). Give this type \
                        another name.
                        """
                    )
                } else {
                    enumerations[enumeration.name] = enumeration
                }
            }
        }
        for name in enumerations.keys {
            table.enumerations[name] = Set(enumerations[name]?.cases.map(\.rawValue) ?? [])
        }
        table.enumerations[Self.surfaceRoles] = Set(Node.Modifiers.surfaceRoles)
        // Names first, so a field can be a record declared later.
        for name in records.keys { table.records[name] = [:] }
        for (name, record) in records {
            var fields: [String: TypeTable.Field] = [:]
            for field in record.fields {
                fields[field.name.rawValue] = TypeTable.Field(
                    type: table.checked(field.type),
                    isSensitive: field.isSensitive
                )
            }
            table.records[name] = fields
        }
        for id in project.dataFiles.keys.sorted() {
            guard let file = project.dataFiles[id] else { continue }
            for record in file.value.records {
                for field in record.fields {
                    let pointer = JSONPointer.root.appending("types").appending(record.name).appending(
                        field.name.rawValue
                    )
                    checkDeclaredType(field.type, file: file.path, at: pointer)
                }
            }
        }
    }

    /// The enumeration of the theme's surface roles.
    static let surfaceRoles = "#surfaceRole"
    /// The record of the error a `catch` reads.
    static let errorRecord = "#error"

    /// The anonymous records of the scopes every screen shares: app state, settings, the environment, an error.
    mutating func buildScopeTypes() {
        table.records["#app"] = stateFields(manifest.value.state)
        var settings: [String: TypeTable.Field] = [:]
        for (key, setting) in project.settings?.value.values ?? [:] {
            settings[key.rawValue] = TypeTable.Field(type: table.checked(setting.kind.valueType), isSensitive: false)
        }
        table.records["#settings"] = settings
        table.records["#env"] = [
            "locale": TypeTable.Field(type: .string, isSensitive: false),
            "layoutDirection": TypeTable.Field(type: .enumeration("#layoutDirection"), isSensitive: false),
            "colorScheme": TypeTable.Field(type: .enumeration("#colorScheme"), isSensitive: false),
            "dynamicTypeSize": TypeTable.Field(type: .string, isSensitive: false),
            "isAccessibilitySize": TypeTable.Field(type: .bool, isSensitive: false),
            "reduceMotion": TypeTable.Field(type: .bool, isSensitive: false),
            "horizontalSizeClass": TypeTable.Field(type: .enumeration("#sizeClass"), isSensitive: false),
            "isOnline": TypeTable.Field(type: .bool, isSensitive: false),
            "now": TypeTable.Field(type: .date, isSensitive: false)
        ]
        table.records[Self.errorRecord] = [
            "kind": TypeTable.Field(type: .enumeration("#errorKind"), isSensitive: false)
        ]
        for (id, screen) in project.screens {
            table.records["#screen.\(id)"] = stateFields(screen.value.state)
            var data: [String: TypeTable.Field] = [:]
            for (name, request) in screen.value.data {
                let record = "#source.\(id).\(name)"
                let source = self.source(named: request.source)
                let valueType = source.flatMap { valueType(of: $0.source, in: $0.file.value) }
                table.records[record] = [
                    "phase": TypeTable.Field(type: .enumeration("#phase"), isSensitive: false),
                    "value": TypeTable.Field(
                        type: valueType.map { .optional(table.checked($0)) } ?? .any,
                        isSensitive: source?.source.isSensitive ?? false
                    ),
                    "error": TypeTable.Field(type: .optional(.record(Self.errorRecord)), isSensitive: false),
                    "isRefreshing": TypeTable.Field(type: .bool, isSensitive: false),
                    "hasMore": TypeTable.Field(type: .bool, isSensitive: false)
                ]
                data[name.rawValue] = TypeTable.Field(type: .record(record), isSensitive: false)
            }
            table.records["#data.\(id)"] = data
        }
    }

    /// The anonymous records of every screen's and fragment's parameters, with the sensitivity found so far.
    mutating func buildParameterTypes() {
        for (id, screen) in project.screens {
            table.records[Owner.screen(id).parametersRecord] = parameterFields(
                screen.value.parameters,
                owner: .screen(id)
            )
        }
        for (id, fragment) in project.fragments {
            table.records[Owner.fragment(id).parametersRecord] = parameterFields(
                fragment.value.parameters,
                owner: .fragment(id)
            )
        }
    }

    private func parameterFields(_ parameters: [Identifier: ValueType], owner: Owner) -> [String: TypeTable.Field] {
        var fields: [String: TypeTable.Field] = [:]
        for (name, type) in parameters {
            fields[name.rawValue] = TypeTable.Field(
                type: table.checked(type),
                isSensitive: sensitiveParameters.contains(ParameterKey(owner: owner, name: name))
            )
        }
        return fields
    }

    private func stateFields(_ state: [Identifier: StateDeclaration]) -> [String: TypeTable.Field] {
        var fields: [String: TypeTable.Field] = [:]
        for (key, declaration) in state {
            fields[key.rawValue] = TypeTable.Field(
                type: table.checked(declaration.type),
                isSensitive: declaration.isSensitive
            )
        }
        return fields
    }

    /// The type a source's `value` has once loaded.
    func valueType(of source: DataDefinition.Source, in file: DataDefinition) -> ValueType? {
        switch source.origin {
        case .endpoint(let endpoint):
            return file.endpoints[endpoint]?.response
        case .provider(let name):
            return vocabulary.providers[name].map { .list(.named($0.item.name)) }
        case .socket(let socket):
            return socket.message
        case .bundled(_, let type):
            return type
        }
    }

    /// The source a screen names, as `<data file>.<source>`, with the file it's in.
    func source(named name: QualifiedName) -> (source: DataDefinition.Source, file: Located<DataDefinition>)? {
        guard name.parts.count == 2, let file = project.dataFiles[name.namespace],
              let source = file.value.sources[name.member] else { return nil }
        return (source, file)
    }

    /// The endpoint an action names, as `<data file>.<endpoint>`.
    func endpoint(named name: QualifiedName) -> DataDefinition.Endpoint? {
        guard name.parts.count == 2 else { return nil }
        return project.dataFiles[name.namespace]?.value.endpoints[name.member]
    }

    /// Reports each name in `type` that's no record or enumeration, and `text` where only content goes.
    @discardableResult
    mutating func checkDeclaredType(_ type: ValueType, file: String, at pointer: JSONPointer) -> Bool {
        switch type {
        case .optional(let wrapped), .list(let wrapped):
            return checkDeclaredType(wrapped, file: file, at: pointer)
        case .text:
            report(
                .invalidType,
                file: file,
                at: pointer,
                "text is only for a component's properties; declare string here."
            )
            return false
        case .named(let name):
            guard records[name] != nil || enumerations[name] != nil else {
                report(
                    .unknownType,
                    file: file,
                    at: pointer,
                    "No data file or registration declares a type named \(name)."
                )
                return false
            }
            return true
        default:
            return true
        }
    }

    // MARK: Contexts

    /// What every formula may read: app state, settings and the environment.
    var appContext: FormulaContext {
        FormulaContext(roots: [
            "app": TypedValue(.record("#app")),
            "settings": TypedValue(.record("#settings")),
            "env": TypedValue(.record("#env"))
        ])
    }

    /// What a screen's formulas may read.
    func context(of screen: ScreenDefinition, includesData: Bool = true) -> FormulaContext {
        var context = appContext
        context.roots["screen"] = TypedValue(.record("#screen.\(screen.id)"))
        context.roots["params"] = TypedValue(.record(Owner.screen(screen.id).parametersRecord))
        if includesData { context.roots["data"] = TypedValue(.record("#data.\(screen.id)")) }
        return context
    }

    /// What a fragment's formulas may read: its parameters, app state, settings and the environment.
    func context(of fragment: FragmentDefinition) -> FormulaContext {
        var context = appContext
        context.roots["params"] = TypedValue(.record(Owner.fragment(fragment.id).parametersRecord))
        return context
    }

    // MARK: Values

    /// A reader of literals and content, held to the app's types.
    var contentReader: ContentReader {
        ContentReader(
            records: records,
            enumerations: enumerations,
            imageHosts: Set(manifest.value.imageHosts),
            limits: limits
        )
    }

    /// The value a literal gives for `type`, reporting it when it doesn't fit.
    @discardableResult
    mutating func checkLiteral(
        _ literal: Literal,
        fits type: ValueType,
        file: String,
        at pointer: JSONPointer
    ) -> Value? {
        var reader = contentReader
        if let value = reader.read(literal, as: type) { return value }
        let hint: String = switch type.unwrapped {
        case .decimal: " A decimal is written as a string, such as \"499.00\"."
        case .date: " A date is RFC 3339 text with an offset, such as \"2026-12-11T09:30:00Z\"."
        case .duration: " A duration is ISO 8601 text, such as \"PT5M\"."
        case .integer: " An integer is a whole number within ±2⁵³."
        case .named(let name) where enumerations[name] != nil:
            " It's one of: \(enumerations[name]?.cases.map(\.rawValue).joined(separator: ", ") ?? "")."
        default: ""
        }
        report(.typeMismatch, file: file, at: pointer, "This literal isn't a value of type \(type).\(hint)")
        return nil
    }

    /// The type of a formula, reporting it when it doesn't type-check.
    mutating func check(
        _ formula: Formula,
        in context: FormulaContext,
        file: String,
        at pointer: JSONPointer
    ) -> TypedValue? {
        do {
            return try FormulaTypeChecker(table: table).check(formula, in: context)
        } catch {
            report(error.code, file: file, at: pointer.appending("="), error.message)
            return nil
        }
    }

    /// The type of a formula given where a value of `type` goes, reporting a mismatch. A formula that may have no
    /// value fits an optional place, and a place that isn't required, which gets nothing when it has none.
    @discardableResult
    mutating func check(
        _ formula: Formula,
        fits type: ValueType,
        isRequired: Bool,
        in context: FormulaContext,
        file: String,
        at pointer: JSONPointer
    ) -> TypedValue? {
        guard let value = check(formula, in: context, file: file, at: pointer) else { return nil }
        let expected = table.checked(type)
        if table.isAssignable(value.type, to: expected) { return value }
        if value.type.isOptional, table.isAssignable(value.type.unwrapped, to: expected.unwrapped) {
            if !isRequired { return value }
            report(
                .optionalNotProven,
                file: file,
                at: pointer.appending("="),
                """
                This value may be missing, and a value is required here. Check it with '!= null &&', put the node \
                inside an if that does, or give a fallback with '??'.
                """
            )
            return nil
        }
        report(
            .typeMismatch,
            file: file,
            at: pointer.appending("="),
            "This formula gives \(value.type); a value of type \(type) goes here."
        )
        return nil
    }

    /// Whether an argument fits `type`, and whether its value is sensitive.
    mutating func checkArgument(
        _ argument: Argument,
        fits type: ValueType,
        in context: FormulaContext,
        file: String,
        at pointer: JSONPointer
    ) -> (isValid: Bool, isSensitive: Bool) {
        switch argument {
        case .literal(let literal):
            return (checkLiteral(literal, fits: type, file: file, at: pointer) != nil, false)
        case .formula(let formula):
            guard
                let value = check(
                    formula,
                    fits: type,
                    isRequired: !type.isOptional,
                    in: context,
                    file: file,
                    at: pointer
                )
            else {
                return (false, false)
            }
            return (true, value.isSensitive)
        }
    }
}
