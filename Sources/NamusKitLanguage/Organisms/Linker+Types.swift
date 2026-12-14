import Foundation

extension Linker {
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

    /// The record of what a screen reads as `data.<name>`: its phase, its value and its error.
    static func sourceRecord(screen: Identifier, name: Identifier) -> String { "#source.\(screen).\(name)" }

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
                let record = Self.sourceRecord(screen: id, name: name)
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
                    "No data file or registration declares a type named \(name).",
                    naming: name,
                    among: Array(records.keys) + Array(enumerations.keys)
                )
                return false
            }
            return true
        default:
            return true
        }
    }
}
