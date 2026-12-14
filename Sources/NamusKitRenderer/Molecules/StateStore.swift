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

/// What a write the state kept did to it.
enum StateWrite: Hashable, Sendable {
    /// The state holds the value written, which it didn't before.
    case changed
    /// The state held that value already, so nothing changed.
    case unchanged
}

/// Why a write to state was refused. The log writes the path and this, never the value.
enum StateRejection: String, Error, Hashable, Sendable {
    /// Nothing is declared at that path.
    case undeclared
    /// The value isn't of the declared type.
    case type
    /// The number is outside the declared range.
    case range
    /// The text holds more Unicode scalars than the declared length.
    case length
}

/// Where and when a store keeps the app state declared `persist`: the kept values, and how long a write waits on the
/// app's clock before it's saved, so a run of writes is saved once.
struct KeptStateSaving: Sendable {
    /// Where the values are kept.
    let state: PersistedState
    /// How long a write waits before it's saved.
    let delay: Duration
    /// The app's clock, which the wait runs on.
    let stopwatch: Stopwatch
}

/// The state of one scope, `app` or `screen`: one observed cell per declared key, typed and bounded by its
/// declaration.
///
/// It fails closed. A key nothing declared reads as no value and can't be written. Every write, from an action or a
/// binding, is held to its declaration: a value of another type, a number out of its range or text past its length is
/// refused and logged at warning, and the state keeps what it held. Each key is its own observed cell, so a keystroke
/// in a field draws again only the views that read that field's state, never the whole screen. Text is measured in
/// Unicode scalars, as content and settings are, so a string of combining marks can't pass as one character.
///
/// App state declared `persist`, and not sensitive, is kept between runs in the app's `KeyValueStore`, all of it under
/// one key, and read back through the same checks as any write: a kept value that no longer fits its declaration is
/// dropped for the initial one. Saving is throttled, at most once per the saving's delay on the app's clock: the first
/// write starts the wait, and every write within it is saved with it when it ends, so typing into a kept field saves
/// now and then, never once a keystroke, and a write is never more than the delay from being kept. ``saveKept()``
/// saves what's waiting at once, as the runtime does when the app stops showing; ``close()`` ends saving for good, as
/// the run ends, so nothing written after can be kept.
///
/// It writes under "renderer.state": at debug each write and reset, by path, and each save, by count and size; at
/// info the kept values a data wipe put back, by count; at warning each refusal, with the path and the reason, kept
/// values that no longer fit or can't be read, and, once per key, a value with no stored form; at error a save that
/// failed or was too large. Never a value.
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
    private let saving: KeptStateSaving?
    private let log: Log
    /// The kept keys already noted as having no stored form, so each is noted once.
    private var unkeptKeys: Set<String> = []
    /// The save waiting out the delay; nil when no write is waiting to be saved.
    private(set) var pendingSave: Task<Void, Never>?
    /// Whether saving ended for good, as the run did.
    private(set) var isClosed = false

    /// A store of `declarations`, each starting at its value in `initialValues`.
    ///
    /// - Parameters:
    ///   - scope: Which scope the store holds.
    ///   - declarations: What each key holds.
    ///   - initialValues: The value each key starts at and goes back to.
    ///   - types: The records and enumerations values are checked against.
    ///   - stringLength: The most Unicode scalars text holds when its declaration names no length.
    ///   - saving: Where and when app state declared `persist` is kept; nil to keep nothing.
    ///   - log: Where writes and refusals are noted.
    init(
        scope: StatePath.Scope,
        declarations: [Identifier: StateDeclaration],
        initialValues: [Identifier: Value],
        types: TypeCatalog,
        stringLength: Int,
        saving: KeptStateSaving? = nil,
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
        let keeps = scope == .app ? saving : nil
        self.saving = keeps
        let loaded = keeps?.state.load()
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
    /// - Returns: Whether the write changed the state or found the value already there, or why it was refused.
    @discardableResult
    func set(_ value: Value, at key: Identifier) -> Result<StateWrite, StateRejection> {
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
            guard cell.value != fitted else { return .success(.unchanged) }
            cell.value = fitted
            log.debug("Set \(public: path)")
            if declaration.isPersisted, !declaration.isSensitive { keep() }
            return .success(.changed)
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

    /// Puts every kept key back to its initial value without saving, for a data wipe erasing what was kept, and drops
    /// a save still waiting: the next write then saves only values written after the wipe, never the ones it erased. A
    /// store that keeps nothing changes nothing.
    func forgetKept() {
        guard saving != nil else { return }
        pendingSave?.cancel()
        pendingSave = nil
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
        if case .string(let text) = fitted, text.unicodeScalars.count > (declaration.maximumLength ?? stringLength) {
            return .failure(.length)
        }
        return .success(fitted)
    }

    /// Saves the kept values once the saving's delay has passed since this write, unless a save is already waiting:
    /// every write before it ends is saved with it. Nothing once the store is closed.
    private func keep() {
        guard let saving, !isClosed, pendingSave == nil else { return }
        let deadline = saving.stopwatch.elapsed + saving.delay
        pendingSave = Task { [weak self] in
            do {
                try await saving.stopwatch.sleep(until: deadline)
            } catch {
                return
            }
            self?.saveKept()
        }
    }

    /// Saves the kept values now if a write is waiting to be saved: as the app stops showing, and as its run is let
    /// go, so a write in the delay isn't lost.
    func saveKept() {
        guard let saving, !isClosed, let pending = pendingSave else { return }
        pending.cancel()
        pendingSave = nil
        var values: [String: Value] = [:]
        for (key, declaration) in declarations where declaration.isPersisted && !declaration.isSensitive {
            values[key.rawValue] = cells[key]?.value
        }
        let result = saving.state.save(values)
        for key in result.skippedKeys where unkeptKeys.insert(key).inserted {
            guard let identifier = Identifier(rawValue: key) else { continue }
            log.warning("Didn't keep \(public: StatePath(scope: scope, key: identifier)): its value has no stored form")
        }
        let kept = values.count - result.skippedKeys.count
        let limit = saving.state.maximumBytes
        if result.isSaved {
            log.debug("Kept \(kept) value(s) of app state: \(result.byteCount) bytes")
        } else if result.byteCount > limit {
            log.error("Couldn't keep app state: \(result.byteCount) bytes, past the limit of \(limit)")
        } else {
            log.error("Couldn't keep app state: its values didn't encode")
        }
    }

    /// Ends saving for good, as the run that holds the store ends: drops a save still waiting, and no later write or
    /// ``saveKept()`` is saved, so a list still running as its screen is torn down can't keep anything again. Save what
    /// should be kept first. The values stay readable and writable in memory.
    func close() {
        guard !isClosed else { return }
        isClosed = true
        pendingSave?.cancel()
        pendingSave = nil
    }
}

extension Result {
    /// Whether the result is a success.
    var isSuccess: Bool {
        if case .success = self { return true }
        return false
    }
}
