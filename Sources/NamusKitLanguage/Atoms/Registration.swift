import Foundation
import NamusKitCore

/// One thing a kit or the app adds to the vocabulary, kept in Core's `Registry` as its own entry.
///
/// Every registration is its own entry, whatever it names, so two that name the same capability, component,
/// provider or screen both reach the ``Vocabulary``, which reports the second instead of letting one quietly replace
/// the other.
struct Registration: Identifiable, Sendable {
    /// What is registered.
    enum Entry: Sendable {
        case component(ComponentSchema)
        case capability(Capability)
        case provider(DataProvider)
        case nativeScreen(NativeScreen)
        case record(RecordType)
        case enumeration(EnumerationType)
    }

    /// This registration, never another's: the registry keeps entries with one ID as one.
    let id = UUID()
    /// What is registered.
    let entry: Entry
}

extension Registry {
    /// Adds a component that definitions can create. The ``Vocabulary`` reports a second component of one type.
    public mutating func add(_ component: ComponentSchema) {
        add(Registration(entry: .component(component)))
    }

    /// Adds a capability that definitions can call. The ``Vocabulary`` reports a second capability of one name, so
    /// no registration can quietly replace another's.
    public mutating func add(_ capability: Capability) {
        add(Registration(entry: .capability(capability)))
    }

    /// Adds a data provider that sources can read. The ``Vocabulary`` reports a second provider of one name.
    public mutating func add(_ provider: DataProvider) {
        add(Registration(entry: .provider(provider)))
    }

    /// Adds a screen the app draws in Swift. The ``Vocabulary`` reports a second screen of one identifier.
    public mutating func add(_ screen: NativeScreen) {
        add(Registration(entry: .nativeScreen(screen)))
    }

    /// Adds a record type. Kits may register the same record more than once; the ``Vocabulary`` reports two that
    /// differ.
    public mutating func add(_ record: RecordType) {
        add(Registration(entry: .record(record)))
    }

    /// Adds an enumeration type. Kits may register the same enumeration more than once; the ``Vocabulary`` reports
    /// two that differ.
    public mutating func add(_ enumeration: EnumerationType) {
        add(Registration(entry: .enumeration(enumeration)))
    }
}
