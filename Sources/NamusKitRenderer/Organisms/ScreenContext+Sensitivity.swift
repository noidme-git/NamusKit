import NamusKitLanguage

extension ScreenContext {
    /// Whether `value` reads anything sensitive: state declared sensitive, a sensitive source, a record field marked
    /// sensitive, or a parameter or element given a sensitive value.
    ///
    /// The validator proved where sensitive values may flow; this decides only how a node that shows one is drawn,
    /// with `.privacySensitive()`, so it's redacted in the app switcher and in widgets. It errs towards sensitive: a
    /// list whose records hold any sensitive field makes each of its elements count as sensitive.
    func isSensitive(_ value: PropertyValue, locals: LocalScope) -> Bool {
        switch value {
        case .literal, .verbatim:
            return false
        case .formula(let formula):
            return isSensitive(formula, locals: locals)
        case .localized(let words):
            return words.arguments.contains { argument in
                if case .formula(let formula) = argument { return isSensitive(formula, locals: locals) }
                return false
            }
        case .binding(let path):
            return store(for: path)?.isSensitive(path.key) ?? false
        }
    }

    /// Whether `formula` reads anything sensitive.
    func isSensitive(_ formula: Formula, locals: LocalScope) -> Bool {
        formula.paths.contains { isSensitive(path: $0.split(separator: ".").map(String.init), locals: locals) }
    }

    /// Whether the path `parts` reads something sensitive.
    func isSensitive(path parts: [String], locals: LocalScope) -> Bool {
        guard let root = parts.first else { return false }
        let member = parts.count > 1 ? parts[1] : nil
        switch root {
        case "app", "screen":
            guard let member, let key = Identifier(rawValue: member),
                  let path = StatePath(root + "." + member) else { return false }
            return store(for: path)?.isSensitive(key) ?? false
        case "params":
            guard let member else { return false }
            if locals.fragmentParameters != nil { return locals.sensitiveNames.contains("params." + member) }
            guard let key = Identifier(rawValue: member) else { return false }
            return session?.instance.sensitiveArguments.contains(key) ?? false
        case "data":
            guard let member, let name = Identifier(rawValue: member) else { return false }
            return isSensitive(source: name, field: parts.count > 3 && parts[2] == "value" ? parts[3] : nil)
        case "settings", "env", "index", "result", "error":
            return false
        default:
            return locals.sensitiveNames.contains(root)
        }
    }

    /// Whether the screen's source `name` is sensitive, as the validator proved for this screen: its declaration
    /// says so, or the screen asks for it with a sensitive value. Otherwise, for its value's `field`, whether that
    /// field is; with no field, whether any field of its records is.
    private func isSensitive(source name: Identifier, field: String?) -> Bool {
        guard let session, let request = session.definition?.data[name],
              let source = runtime.app.source(named: request.source) else { return false }
        if runtime.app.isSensitive(data: name, on: session.instance.screen) { return true }
        let valueType = runtime.app.valueType(of: source, in: request.source.namespace)
        guard let record = record(of: valueType) else { return false }
        if let field { return record.field(named: field)?.isSensitive ?? false }
        return record.fields.contains(where: \.isSensitive)
    }

    /// The record a type holds, through lists and optionals.
    private func record(of type: ValueType?) -> RecordType? {
        switch type {
        case .named(let name)?: runtime.app.records[name]
        case .list(let element)?, .optional(let element)?: record(of: element)
        default: nil
        }
    }
}
