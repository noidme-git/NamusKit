import Foundation
import NamusKitLanguage
import SwiftUI

/// A node's properties, resolved for its adapter: every literal read as its declared type, every formula computed,
/// every word looked up with its arguments placed, and every binding tied to its state.
///
/// A property whose formula has no value at run time is absent here, so an adapter never sees a half-made value. A
/// required one never reaches an adapter absent: the renderer draws the node's fallback instead.
///
/// ```swift
/// let title = node.properties.text("title") ?? ""
/// let isOn = node.properties.binding("isOn")
/// ```
public struct ResolvedProperties: Sendable {
    /// One resolved property.
    package enum Entry: Hashable, Sendable {
        /// A value of the property's declared type.
        case value(Value)
        /// Words, ready to show as they are.
        case text(String)
        /// State the component reads and writes, with its value now.
        case binding(StatePath, Value)
    }

    /// The resolved properties, by name.
    package let entries: [Identifier: Entry]
    /// Reads a bound state now, so a binding shows what the state holds, not what it held when the node resolved.
    let read: @MainActor @Sendable (StatePath) -> Value?
    /// Writes a value through a binding: checked against the state's declaration, and refused when it doesn't fit.
    let write: @MainActor @Sendable (StatePath, Value) -> Void

    /// Properties resolved to `entries`, bound state read through `read` and written through `write`.
    init(
        entries: [Identifier: Entry],
        read: @escaping @MainActor @Sendable (StatePath) -> Value? = { _ in nil },
        write: @escaping @MainActor @Sendable (StatePath, Value) -> Void
    ) {
        self.entries = entries
        self.read = read
        self.write = write
    }

    /// No properties.
    static let empty = ResolvedProperties(entries: [:]) { _, _ in }

    /// The names of the properties that have a value, sorted.
    public var names: [Identifier] {
        entries.keys.sorted()
    }

    /// The value of the property `name`: a value, a bound state's value now, or words as a string; nil when it has
    /// none.
    public subscript(name: Identifier) -> Value? {
        switch entries[name] {
        case .value(let value)?, .binding(_, let value)?: value
        case .text(let text)?: .string(text)
        case nil: nil
        }
    }

    /// The words of the text property `name`, ready to show as they are; nil when it has none.
    public func text(_ name: Identifier) -> String? {
        if case .text(let text)? = entries[name] { return text }
        return nil
    }

    /// The property `name` as a Boolean; nil when it has none or isn't one.
    public func bool(_ name: Identifier) -> Bool? {
        if case .bool(let value)? = self[name] { return value }
        return nil
    }

    /// The property `name` as a whole number; nil when it has none or isn't one.
    public func integer(_ name: Identifier) -> Int? {
        if case .integer(let value)? = self[name] { return value }
        return nil
    }

    /// The property `name` as a double, from a number, a whole number or a decimal; nil when it has none.
    public func number(_ name: Identifier) -> Double? {
        switch self[name] {
        case .number(let value)?: value
        case .integer(let value)?: Double(value)
        case .decimal(let value)?: NSDecimalNumber(decimal: value).doubleValue
        default: nil
        }
    }

    /// The property `name` as an exact decimal, from a decimal or a whole number; nil when it has none.
    public func decimal(_ name: Identifier) -> Decimal? {
        switch self[name] {
        case .decimal(let value)?: value
        case .integer(let value)?: Decimal(value)
        default: nil
        }
    }

    /// The property `name` as text from content, an identifier or an enumeration's case; nil when it has none.
    public func string(_ name: Identifier) -> String? {
        if case .string(let value)? = self[name] { return value }
        return nil
    }

    /// The property `name` as a moment; nil when it has none or isn't one.
    public func date(_ name: Identifier) -> Date? {
        if case .date(let value)? = self[name] { return value }
        return nil
    }

    /// The property `name` as a list; nil when it has none or isn't one.
    public func list(_ name: Identifier) -> [Value]? {
        if case .list(let value)? = self[name] { return value }
        return nil
    }

    /// The state the binding property `name` reads and writes; nil when the property isn't a binding.
    ///
    /// It reads the state as it is now. A write is checked against the state's declaration, its type, range and
    /// length, and a write that doesn't fit is refused and logged: the state keeps what it held, and a control bound
    /// to it draws again to show that.
    @MainActor
    public func binding(_ name: Identifier) -> Binding<Value>? {
        guard case .binding(let path, let value)? = entries[name] else { return nil }
        let read = read
        let write = write
        return Binding(get: { read(path) ?? value }, set: { write(path, $0) })
    }

    /// The Boolean state the binding property `name` reads and writes; nil when the property isn't a binding. It reads
    /// `false` while the state holds no Boolean.
    @MainActor
    public func binding(_ name: Identifier, as type: Bool.Type) -> Binding<Bool>? {
        binding(name).map { binding in
            Binding(get: { if case .bool(let flag) = binding.wrappedValue { flag } else { false } },
                    set: { binding.wrappedValue = .bool($0) })
        }
    }

    /// The whole-number state the binding property `name` reads and writes; nil when the property isn't a binding. It
    /// reads 0 while the state holds no whole number.
    @MainActor
    public func binding(_ name: Identifier, as type: Int.Type) -> Binding<Int>? {
        binding(name).map { binding in
            Binding(get: { if case .integer(let whole) = binding.wrappedValue { whole } else { 0 } },
                    set: { binding.wrappedValue = .integer($0) })
        }
    }

    /// The text state the binding property `name` reads and writes; nil when the property isn't a binding. It reads
    /// an empty string while the state holds no text.
    @MainActor
    public func binding(_ name: Identifier, as type: String.Type) -> Binding<String>? {
        binding(name).map { binding in
            Binding(get: { if case .string(let text) = binding.wrappedValue { text } else { "" } },
                    set: { binding.wrappedValue = .string($0) })
        }
    }

    /// The state path the binding property `name` is tied to; nil when it isn't a binding.
    func boundPath(_ name: Identifier) -> StatePath? {
        if case .binding(let path, _)? = entries[name] { return path }
        return nil
    }
}
