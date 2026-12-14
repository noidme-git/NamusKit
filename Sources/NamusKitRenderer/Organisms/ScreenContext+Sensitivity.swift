import NamusKitLanguage

extension ScreenContext {
    /// Whether `value` reads anything sensitive: state declared sensitive, a sensitive source, a field a record marks
    /// sensitive, at any depth, a parameter, element or `index` given a sensitive value, or a result the language's
    /// one rule makes sensitive.
    ///
    /// The validator proved where sensitive values may flow; this decides only how a node that shows one is drawn,
    /// with `.privacySensitive()`, so it's redacted in the app switcher and in widgets, and which arguments a screen is
    /// given as sensitive. It counts sensitive at least everything the validator does, and errs towards sensitive
    /// where it can't tell a value's fields apart: a list whose records hold a sensitive field at any depth makes each
    /// of its elements, and its `index`, count as sensitive.
    ///
    /// A node's property is read where no action runs, so no `result` is in scope; a binding is as sensitive as the
    /// state it binds, read whole.
    func isSensitive(_ value: PropertyValue, locals: LocalScope) -> Bool {
        switch value {
        case .literal, .verbatim:
            return false
        case .formula(let formula):
            return isSensitive(formula, locals: locals, roots: ActionRoots())
        case .localized(let words):
            return words.arguments.contains { argument in
                guard case .formula(let formula) = argument else { return false }
                return isSensitive(formula, locals: locals, roots: ActionRoots())
            }
        case .binding(let path):
            return isSensitive(state: path, reading: [])
        }
    }

    /// Whether `formula` reads anything sensitive, with `locals` and an action's `roots` in scope. `roots` has no
    /// default: a caller that left out an action's `result` would draw it, and pass it on, as plain.
    func isSensitive(_ formula: Formula, locals: LocalScope, roots: ActionRoots) -> Bool {
        formula.paths.contains {
            isSensitive(path: $0.split(separator: ".").map(String.init), locals: locals, roots: roots)
        }
    }

    /// Whether the path `parts` reads something sensitive: its root is, or a field on the path, or under where the
    /// path ends, is marked sensitive.
    func isSensitive(path parts: [String], locals: LocalScope, roots: ActionRoots) -> Bool {
        guard let root = parts.first else { return false }
        let members = parts.dropFirst()
        switch root {
        case "app", "screen":
            guard let key = members.first, let path = StatePath(root + "." + key) else { return false }
            return isSensitive(state: path, reading: members.dropFirst())
        case "params":
            return isSensitive(parameter: members.first, locals: locals)
        case "data":
            return isSensitive(source: members.first, reading: members.dropFirst())
        case "result":
            return roots.result.map { $0.isSensitive || readsSensitiveField(of: $0.type, through: members) } ?? false
        case "settings", "env", "error":
            // The language marks nothing in them personal: the app's settings, the device, and an error's kind.
            return false
        default:
            // An element or `index`, as the `ForEach` that binds the name made it.
            return locals.sensitiveNames.contains(root)
        }
    }

    /// What `then` reads as `result` once `effect` gave `value`, run with `locals` and `roots` in scope: the type the
    /// effect declares, and whether the value is personal data as a whole, as the language's one rule decides from
    /// whether any argument the effect was given is, as this screen counts it.
    func result(_ value: Value, of effect: Action.Effect, locals: LocalScope, roots: ActionRoots) -> ActionResult {
        let app = runtime.app
        let (arguments, type): ([Identifier: ArgumentValue], ValueType?) = switch effect {
        case .send(let endpoint, let arguments): (arguments, app.endpoint(named: endpoint)?.response)
        case .capability(let name, let arguments): (arguments, app.vocabulary.capabilities[name]?.result)
        default: ([:], nil)
        }
        let isGivenSensitiveValue = arguments.values.contains { argument in
            guard case .formula(let formula) = argument else { return false }
            return isSensitive(formula, locals: locals, roots: roots)
        }
        let isSensitive = app.isResultSensitive(of: effect, givenSensitiveArguments: isGivenSensitiveValue)
        return ActionResult(value: value, type: type, isSensitive: isSensitive)
    }

    /// Whether the state at `path`, read through `members`, is sensitive: it's declared sensitive, or a field on the
    /// way or under where the read ends is marked sensitive. The one rule for state, whether a formula reads it or a
    /// binding does.
    private func isSensitive(state path: StatePath, reading members: ArraySlice<String>) -> Bool {
        guard let declaration = store(for: path)?.declarations[path.key] else { return false }
        return declaration.isSensitive || readsSensitiveField(of: declaration.type, through: members)
    }

    /// Whether the parameter `member` holds a sensitive value: in a fragment, one its node gave it; on a screen, one
    /// the navigation that opened it passed.
    private func isSensitive(parameter member: String?, locals: LocalScope) -> Bool {
        guard let member else { return false }
        if locals.fragmentParameters != nil { return locals.sensitiveNames.contains("params." + member) }
        guard let key = Identifier(rawValue: member) else { return false }
        return session?.instance.sensitiveArguments.contains(key) ?? false
    }

    /// Whether the screen's source `member`, read through `members`, is sensitive: as the validator proved for this
    /// screen, its declaration says so or the screen asks for it with a sensitive value; otherwise, through its
    /// value, whether a field on the way or under it is marked sensitive, and for anything else of the source, such
    /// as its phase, whether its records hold such a field at all.
    private func isSensitive(source member: String?, reading members: ArraySlice<String>) -> Bool {
        guard let member, let name = Identifier(rawValue: member), let session,
              let request = session.definition?.data[name],
              let source = runtime.app.source(named: request.source) else { return false }
        if runtime.app.isSensitive(data: name, on: session.instance.screen) { return true }
        let valueType = runtime.app.valueType(of: source, in: request.source.namespace)
        guard members.first == "value" else { return holdsSensitiveField(valueType) }
        return readsSensitiveField(of: valueType, through: members.dropFirst())
    }

    /// Whether reading `members` from a value of `type` reads a field its record marks sensitive, or ends where the
    /// value holds one at any depth: a field's mark holds however deep it sits, as the validator's does, and a
    /// formula may read on past where its path ends, through a list's element or a function's result.
    private func readsSensitiveField(of type: ValueType?, through members: ArraySlice<String>) -> Bool {
        var type = type
        for member in members {
            guard let field = record(of: type)?.field(named: member) else { break }
            if field.isSensitive { return true }
            type = field.type
        }
        return holdsSensitiveField(type)
    }

    /// Whether a value of `type` holds a field its record marks sensitive, at any depth, through records, lists and
    /// optionals. Each record is looked into once, so a record that holds itself ends.
    private func holdsSensitiveField(_ type: ValueType?) -> Bool {
        guard let type else { return false }
        var seen: Set<String> = []
        var pending = [type]
        while let next = pending.popLast() {
            guard let record = record(of: next), seen.insert(record.name).inserted else { continue }
            if record.fields.contains(where: \.isSensitive) { return true }
            pending.append(contentsOf: record.fields.map(\.type))
        }
        return false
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
