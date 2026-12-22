/// Collects what kits add at start-up, such as wipe steps, settings sections or background tasks, for the app to read.
///
/// A kit never needs to know the app or the kits above it: it adds its entries, and whoever needs entries of a type
/// reads them back. Entries are kept per type, in the order they were added, and identified within their type by
/// their `id`.
///
/// Entries are kept by their concrete type, so a protocol can't be a kind of entry: values of two types that conform
/// to it would be kept apart. Each kind of entry is one concrete `Identifiable` and `Sendable` struct, owned by
/// whoever reads the entries, and holding closures for what an entry does, as ``DataWipe/Step`` does. A kit that adds
/// settings sections, for example, adds values of the settings screen's section struct, not a type of its own.
///
/// ```swift
/// extension MessageStore {
///     func register(into registry: inout Registry) {
///         registry.add(DataWipe.Step("messages") { try await self.removeAll() })
///     }
/// }
///
/// var registry = Registry()
/// messageStore.register(into: &registry)
/// let wipe = DataWipe(steps: registry.entries(of: DataWipe.Step.self), journal: settings)
/// ```
///
/// A registry is a value: build it once at start-up, then hand out copies.
public struct Registry: Sendable {
    /// The entries of each type, as an array of that type.
    private var lists: [ObjectIdentifier: any Sendable] = [:]

    /// Creates an empty registry.
    public init() {}

    /// Adds an entry after the others of its type.
    ///
    /// An entry with the same type and ID is replaced where it is: a later registration overrides an earlier one
    /// without changing the order. An entry of an ``Unreplaceable`` type, such as a ``DataWipe/Step``, is added after
    /// the others all the same, so both are kept.
    public mutating func add<Entry: Identifiable & Sendable>(_ entry: Entry) {
        let key = ObjectIdentifier(Entry.self)
        // Taken out of the dictionary first, so the array is changed in place rather than copied.
        var list = lists.removeValue(forKey: key) as? [Entry] ?? []
        if !(Entry.self is any Unreplaceable.Type), let index = list.firstIndex(where: { $0.id == entry.id }) {
            list[index] = entry
        } else {
            list.append(entry)
        }
        lists[key] = list
    }

    /// The entries of one type, in the order they were added; empty when none were.
    public func entries<Entry: Identifiable & Sendable>(of type: Entry.Type = Entry.self) -> [Entry] {
        lists[ObjectIdentifier(type)] as? [Entry] ?? []
    }
}

extension Registry {
    /// A kind of entry a registry never replaces: an entry added with the ID of one already there is kept after it, so
    /// neither is lost.
    ///
    /// For entries that each stand for work that must be done, where one replaced would go missing unnoticed, such as
    /// ``DataWipe/Step``: two stores of one kit may add their steps under one ID, and both must be erased.
    public protocol Unreplaceable: Identifiable, Sendable {}
}
