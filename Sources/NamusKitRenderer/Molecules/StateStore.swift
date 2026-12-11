import Foundation
import NamusKitCore
import NamusKitLanguage
import Observation

/// One piece of declared state, observed on its own: a view that reads it draws again when it changes, and no other
/// view does.
@MainActor
@Observable
final class StateCell {
    /// The value now.
    var value: Value
    /// How many writes were refused, so a control bound to the cell draws again and shows the value it kept.
    var refusals = 0

    init(_ value: Value) {
        self.value = value
    }
}

/// Why a write to state was refused. The log writes the path and this, never the value.
enum StateRejection: String, Error, Hashable, Sendable {
    /// Nothing is declared at that path.
    case undeclared
    /// The value isn't of the declared type.
    case type
    /// The number is outside the declared range.
    case range
    /// The text is longer than the declared length.
    case length
}

/// The state of one scope, `app` or `screen`: one observed cell per declared key, typed and bounded by its
/// declaration.
///
/// It fails closed. A key nothing declared reads as no value and can't be written. Every write, from an action or a
/// binding, is held to its declaration: a value of another type, a number out of its range or text past its length is
/// refused and logged at warning, and the state keeps what it held. Each key is its own observed cell, so a keystroke
/// in a field draws again only the views that read that field's state, never the whole screen.
///
/// App state declared `persist`, and not sensitive, is kept between runs in the app's `KeyValueStore`, all of it under
/// one key, and read back through the same checks as any write: a kept value that no longer fits its declaration is
/// dropped for the initial one.
///
/// It writes under "renderer.state": at debug each write and reset, by path; at info the kept values a data wipe put
/// back, by count; at warning each refusal, with the path and the reason, kept values that no longer fit or can't be
/// read, and, once per key, a value with no stored form; at error a save that failed. Never a value.
@MainActor
final class StateStore {
    /// The scope the store holds.
    let scope: StatePath.Scope
    /// The declarations, by key.
    let declarations: [Identifier: StateDeclaration]

    private let cells: [Identifier: StateCell]
    private let initialValues: [Identifier: Value]
    private let types: TypeCatalog
    private let stringLength: Int
    private let persistence: PersistedState?
    private let log: Log
    /// The kept keys already noted as having no stored form, so each is noted once.
    private var unkeptKeys: Set<String> = []

    /// A store of `declarations`, each starting at its value in `initialValues`.
    ///
    /// - Parameters:
    ///   - scope: Which scope the store holds.
    ///   - declarations: What each key holds.
    ///   - initialValues: The value each key starts at and goes back to.
    ///   - types: The records and enumerations values are checked against.
    ///   - stringLength: The most characters text holds when its declaration names no length.
    ///   - persistence: Where app state declared `persist` is kept; nil to keep nothing.
    ///   - log: Where writes and refusals are noted.
    init(
        scope: StatePath.Scope,
        declarations: [Identifier: StateDeclaration],
        initialValues: [Identifier: Value],
        types: TypeCatalog,
        stringLength: Int,
        persistence: PersistedState? = nil,
        log: Log = .disabled
    ) {
        var log = log
        log.category = "renderer.state"
        self.scope = scope
        self.declarations = declarations
        self.initialValues = initialValues
        self.types = types
        self.stringLength = stringLength
        self.log = log
        let keeps = scope == .app ? persistence : nil
        self.persistence = keeps
        let loaded = keeps?.load()
        if keeps != nil, loaded == nil {
            log.warning("Couldn't read the kept app state; starting from the initial values")
        }
        let kept = loaded ?? [:]
        var cells: [Identifier: StateCell] = [:]
        var dropped = 0
        for (key, declaration) in declarations {
            var value = initialValues[key] ?? .null
            if declaration.isPersisted, !declaration.isSensitive, let stored = kept[key.rawValue] {
                if let restored = PersistedState.value(from: stored, as: declaration.type, in: types),
                   Self.check(restored, against: declaration, types: types, stringLength: stringLength).isSuccess {
                    value = restored
                } else {
                    dropped += 1
                }
            }
            cells[key] = StateCell(value)
        }
        self.cells = cells
        if dropped > 0 {
            log.warning("Dropped \(dropped) kept value(s) that no longer fit their declaration")
        }
    }

    /// The value at `key`, read so that the caller's view draws again when it changes; nil when nothing is declared
    /// there.
    func value(of key: Identifier) -> Value? {
        cells[key]?.value
    }

    /// The value at `key` as a control bound to it reads it: so that the control draws again when the value changes
    /// and when a write to it is refused, and shows the value kept rather than the one refused.
    func boundValue(of key: Identifier) -> Value? {
        guard let cell = cells[key] else { return nil }
        _ = cell.refusals
        return cell.value
    }

    /// The values at `keys`, as a record a formula reads; keys nothing declares are left out, so a formula reading one
    /// finds no value.
    func record(of keys: some Sequence<String>) -> Value {
        var fields: [String: Value] = [:]
        for key in keys {
            guard let identifier = Identifier(rawValue: key), let cell = cells[identifier] else { continue }
            fields[key] = cell.value
        }
        return .record(fields)
    }

    /// Writes `value` at `key`, if it fits the key's declaration.
    ///
    /// - Returns: Whether the write was kept, or why it was refused.
    @discardableResult
    func set(_ value: Value, at key: Identifier) -> Result<Void, StateRejection> {
        let path = StatePath(scope: scope, key: key)
        guard let declaration = declarations[key], let cell = cells[key] else {
            log.warning("Refused a write to \(public: path): \(public: StateRejection.undeclared.rawValue)")
            return .failure(.undeclared)
        }
        switch Self.check(value, against: declaration, types: types, stringLength: stringLength) {
        case .failure(let rejection):
            log.warning("Refused a write to \(public: path): \(public: rejection.rawValue)")
            cell.refusals += 1
            return .failure(rejection)
        case .success(let fitted):
            guard cell.value != fitted else { return .success(()) }
            cell.value = fitted
            log.debug("Set \(public: path)")
            if declaration.isPersisted, !declaration.isSensitive { keep() }
            return .success(())
        }
    }

    /// Puts `key` back to its initial value.
    func reset(_ key: Identifier) {
        let path = StatePath(scope: scope, key: key)
        guard let cell = cells[key] else {
            log.warning("Refused a reset of \(public: path): \(public: StateRejection.undeclared.rawValue)")
            return
        }
        let initial = initialValues[key] ?? .null
        guard cell.value != initial else { return }
        cell.value = initial
        log.debug("Reset \(public: path)")
        if let declaration = declarations[key], declaration.isPersisted, !declaration.isSensitive { keep() }
    }

    /// Puts every kept key back to its initial value without saving, for a data wipe erasing what was kept: the next
    /// write then saves only values written after the wipe, never the ones it erased. A store that keeps nothing
    /// changes nothing.
    func forgetKept() {
        guard persistence != nil else { return }
        var forgotten = 0
        for (key, declaration) in declarations where declaration.isPersisted && !declaration.isSensitive {
            let initial = initialValues[key] ?? .null
            guard let cell = cells[key], cell.value != initial else { continue }
            cell.value = initial
            forgotten += 1
        }
        log.info("Forgot the kept app state: \(forgotten) value(s) back to their initial ones")
    }

    /// Whether the state at `key` is declared sensitive.
    func isSensitive(_ key: Identifier) -> Bool {
        declarations[key]?.isSensitive ?? false
    }

    /// `value` fitted to `declaration`, or why it doesn't fit.
    static func check(
        _ value: Value,
        against declaration: StateDeclaration,
        types: TypeCatalog,
        stringLength: Int
    ) -> Result<Value, StateRejection> {
        guard let fitted = ValueCoercion.coerce(value, to: declaration.type, in: types) else { return .failure(.type) }
        if let range = declaration.range, let number = ValueCoercion.double(of: fitted), !range.contains(number) {
            return .failure(.range)
        }
        if case .string(let text) = fitted, text.count > (declaration.maximumLength ?? stringLength) {
            return .failure(.length)
        }
        return .success(fitted)
    }

    /// Saves every kept value under the store's one key. A value with no stored form is left out, noted once per key,
    /// and the rest are kept.
    private func keep() {
        guard let persistence else { return }
        var values: [String: Value] = [:]
        for (key, declaration) in declarations where declaration.isPersisted && !declaration.isSensitive {
            values[key.rawValue] = cells[key]?.value
        }
        let result = persistence.save(values)
        for key in result.skippedKeys where unkeptKeys.insert(key).inserted {
            guard let identifier = Identifier(rawValue: key) else { continue }
            log.warning("Didn't keep \(public: StatePath(scope: scope, key: identifier)): its value has no stored form")
        }
        if !result.isSaved {
            log.error("Couldn't keep app state: its values didn't encode")
        }
    }
}

extension Result {
    /// Whether the result is a success.
    var isSuccess: Bool {
        if case .success = self { return true }
        return false
    }
}
