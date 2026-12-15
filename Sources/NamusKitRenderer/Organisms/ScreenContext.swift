import Foundation
import NamusKitCore
import NamusKitLanguage

/// What a screen's nodes are drawn and run against: the running app, and the screen's own session.
///
/// It's the one place a formula's scope is built, and it binds only what the formula reads: a formula that reads
/// `screen.quantity` reads that one state cell, so a view drawn from it draws again when the quantity changes and not
/// when another key does. The roots are a closed list; a formula reading anything else finds no value.
@MainActor
package struct ScreenContext {
    /// The running app.
    let runtime: AppRuntime
    /// The screen's session; nil outside a screen, as a tab's badge is.
    let session: ScreenSession?

    /// What `session`'s nodes are drawn and run against in `runtime`; `session` is nil outside a screen.
    package init(runtime: AppRuntime, session: ScreenSession?) {
        self.runtime = runtime
        self.session = session
    }

    /// The values an action's `then` and `catch` read, under `result` and `error`.
    package struct ActionRoots: Sendable {
        var result: ActionResult?
        var error: Value?

        /// No result and no error, as outside a `then` and a `catch`.
        package init() {}
    }

    /// What an action gave its `then` as `result`, with what drawing it and passing it on must know: the type the
    /// action declares it as, whose fields marked sensitive are sensitive at any depth, and whether it's personal
    /// data as a whole, as the language's one rule decides (see ``result(_:of:locals:roots:)``).
    struct ActionResult: Sendable {
        let value: Value
        let type: ValueType?
        let isSensitive: Bool
    }

    // MARK: Formulas

    /// The value of `formula` in this screen, with `locals` and `roots` in scope; nil when it has none. Every formula
    /// the renderer evaluates comes here, so the runtime's ``AppRuntime/evaluationCount``, while kept, counts them all.
    func evaluate(_ formula: Formula, locals: LocalScope, roots: ActionRoots = ActionRoots()) -> Value? {
        let bound = scope(for: formula, locals: locals, roots: roots)
        let evaluation = runtime.evaluator.evaluation(of: formula, in: bound)
        runtime.evaluationCount?.count(evaluation)
        return try? evaluation.value.get()
    }

    /// Whether `formula` is true; false when it has no value, as an `if` counts it.
    func isTrue(_ formula: Formula, locals: LocalScope, roots: ActionRoots = ActionRoots()) -> Bool {
        evaluate(formula, locals: locals, roots: roots) == .bool(true)
    }

    /// The scope `formula` is evaluated in: each root it reads, holding only the members it reads where the root is
    /// state, data or the environment.
    func scope(for formula: Formula, locals: LocalScope, roots: ActionRoots) -> EvaluationScope {
        var members: [String: Set<String>] = [:]
        for path in formula.paths {
            let parts = path.split(separator: ".", maxSplits: 2)
            members[String(parts[0]), default: []].insert(parts.count > 1 ? String(parts[1]) : "")
        }
        var scope = EvaluationScope()
        for (root, keys) in members {
            switch root {
            case "app":
                scope = scope.binding(.app, to: runtime.appState.record(of: keys))
            case "screen":
                if let session { scope = scope.binding(.screen, to: session.store.record(of: keys)) }
            case "params":
                if let parameters = parameters(locals: locals) { scope = scope.binding(.parameters, to: parameters) }
            case "data":
                if let session { scope = scope.binding(.data, to: data(of: session, keys: keys)) }
            case "settings":
                scope = scope.binding(.settings, to: runtime.settings)
            case "env":
                scope = scope.binding(.environment, to: runtime.environment.record(of: keys))
            case "index":
                if let index = locals.index { scope = scope.binding(.index, to: .integer(index)) }
            case "result":
                if let result = roots.result { scope = scope.binding(.result, to: result.value) }
            case "error":
                if let error = roots.error { scope = scope.binding(.error, to: error) }
            default:
                if let name = Identifier(rawValue: root), let element = locals.elements[name] {
                    scope = scope.binding(.element(name), to: element)
                }
            }
        }
        return scope
    }

    /// The parameters formulas read under `params`: the fragment's, inside one, or the screen's.
    private func parameters(locals: LocalScope) -> Value? {
        if let fragment = locals.fragmentParameters {
            return .record(Dictionary(uniqueKeysWithValues: fragment.map { ($0.key.rawValue, $0.value) }))
        }
        guard let session else { return nil }
        return .record(Dictionary(uniqueKeysWithValues: session.instance.arguments.map { ($0.key.rawValue, $0.value) }))
    }

    /// The sources named by `keys`, each as the record formulas read.
    private func data(of session: ScreenSession, keys: Set<String>) -> Value {
        var fields: [String: Value] = [:]
        for key in keys {
            guard let name = Identifier(rawValue: key), let cell = session.sources[name] else { continue }
            fields[key] = cell.state.record
        }
        return .record(fields)
    }

    // MARK: Values

    /// The value `argument` gives, read as it's written; nil when its formula has none.
    func argument(_ argument: ArgumentValue, locals: LocalScope, roots: ActionRoots = ActionRoots()) -> Value? {
        switch argument {
        case .formula(let formula):
            return evaluate(formula, locals: locals, roots: roots)
        case .literal(let literal):
            return Self.value(of: literal)
        }
    }

    /// A literal as the value it writes: a whole number where the number is whole.
    static func value(of literal: Literal) -> Value {
        switch literal {
        case .null: .null
        case .bool(let flag): .bool(flag)
        case .number(let number): Int(exactly: number).map(Value.integer) ?? .number(number)
        case .string(let text): .string(text)
        case .list(let items): .list(items.map(value(of:)))
        }
    }

    /// The words of `text`, with its arguments placed, in the app's locale; nil when an argument has no value, the
    /// table has no such key, or the format is refused.
    func words(_ text: LocalizedText, locals: LocalScope, roots: ActionRoots = ActionRoots()) -> String? {
        var arguments: [Value] = []
        for given in text.arguments {
            guard let value = argument(given, locals: locals, roots: roots) else { return nil }
            arguments.append(value)
        }
        let locale = runtime.environment.resolvedLocale
        guard let format = runtime.configuration.strings.format(
            for: text.key,
            inTable: runtime.app.manifest.strings.table,
            locale: locale
        ) else { return nil }
        return WordsFormatter.format(
            format,
            arguments: arguments,
            locale: locale,
            maximumLength: runtime.configuration.limits.wordsLength,
            maximumWidth: runtime.configuration.limits.formatWidth
        )
    }

    /// The text `value` shows: words, untranslated words, or content from a formula, held to the content rules; nil
    /// when it has none.
    package func text(_ value: PropertyValue, locals: LocalScope, roots: ActionRoots = ActionRoots()) -> String? {
        switch value {
        case .localized(let text):
            return words(text, locals: locals, roots: roots)
        case .verbatim(let text):
            return text
        case .formula(let formula):
            if case .string(let text)? = evaluate(formula, locals: locals, roots: roots),
               ContentRules.isValidString(text) {
                return text
            }
            return nil
        case .literal, .binding:
            return nil
        }
    }

    /// The value `value` gives as a Boolean: a literal, a formula or a bound state; `whenUnavailable` when it has
    /// none.
    func flag(_ value: PropertyValue?, locals: LocalScope, whenUnavailable: Bool) -> Bool {
        switch value {
        case nil:
            return false
        case .literal(.bool(let flag))?:
            return flag
        case .formula(let formula)?:
            if case .bool(let flag)? = evaluate(formula, locals: locals) { return flag }
            return whenUnavailable
        case .binding(let path)?:
            if case .bool(let flag)? = state(at: path) { return flag }
            return whenUnavailable
        default:
            return whenUnavailable
        }
    }

    // MARK: State

    /// The store that holds `path`'s scope.
    func store(for path: StatePath) -> StateStore? {
        switch path.scope {
        case .app: runtime.appState
        case .screen: session?.store
        }
    }

    /// The value at `path`, read so the caller's view draws again when it changes.
    func state(at path: StatePath) -> Value? {
        store(for: path)?.value(of: path.key)
    }

    /// The value at `path` as a control bound to it reads it: drawn again when a write to it is refused, so the control
    /// shows what the state kept.
    func boundState(at path: StatePath) -> Value? {
        store(for: path)?.boundValue(of: path.key)
    }

    /// Writes `value` at `path`, held to its declaration.
    ///
    /// - Returns: Whether the write changed the state or found the value already there, or why it was refused.
    @discardableResult
    func write(_ value: Value, at path: StatePath) -> Result<StateWrite, StateRejection> {
        guard let store = store(for: path) else { return .failure(.undeclared) }
        return store.set(value, at: path.key)
    }
}
