import NamusKitLanguage

/// Where one of a screen's data sources is, as formulas read it under `data.<name>`: its phase, its value, why it
/// failed, and whether it's refreshing or has more to load.
///
/// A ``DataSourceLoader`` reports these; the renderer draws a `DataPhase` node's slot for the ``phase-swift.property``
/// and binds the rest for formulas.
public struct DataSourceState: Hashable, Sendable {
    /// What a source is doing, as a `DataPhase` node switches on it.
    public enum Phase: String, Hashable, Sendable, CaseIterable {
        /// The first value hasn't arrived yet.
        case loading
        /// A value arrived.
        case loaded
        /// A value arrived, and it's an empty list or nothing.
        case empty
        /// The source couldn't give a value.
        case failed
    }

    /// Why a source or an action failed, as `error.kind` reads it.
    public enum ErrorKind: String, Hashable, Sendable, CaseIterable {
        /// The renderer refused it.
        case refused
        /// It was cancelled.
        case cancelled
        /// It failed.
        case failed
        /// The device is offline.
        case offline
        /// A system permission it needs isn't granted: the person declined it, now or before, or something they can't
        /// change, such as Screen Time, doesn't allow it.
        case permissionDenied
    }

    /// The source's phase.
    public var phase: Phase
    /// The value, already rebuilt from its declared type; nil before one arrives.
    public var value: Value?
    /// Why the source failed; nil while it hasn't.
    public var error: ErrorKind?
    /// Whether a newer value is on its way while ``value`` shows.
    public var isRefreshing: Bool
    /// Whether the source has another page to load.
    public var hasMore: Bool

    /// A state.
    public init(
        phase: Phase,
        value: Value? = nil,
        error: ErrorKind? = nil,
        isRefreshing: Bool = false,
        hasMore: Bool = false
    ) {
        self.phase = phase
        self.value = value
        self.error = error
        self.isRefreshing = isRefreshing
        self.hasMore = hasMore
    }

    /// A source still loading its first value.
    public static let loading = DataSourceState(phase: .loading)

    /// A source that gave `value`: empty when it's an empty list or null, loaded otherwise.
    public static func loaded(_ value: Value, hasMore: Bool = false) -> DataSourceState {
        let isEmpty = switch value {
        case .null: true
        case .list(let items): items.isEmpty
        default: false
        }
        return DataSourceState(phase: isEmpty ? .empty : .loaded, value: value, hasMore: hasMore)
    }

    /// A source that failed for `kind`, keeping the `value` it showed before, if any: failed with no value, and
    /// otherwise empty or loaded as ``loaded(_:hasMore:)`` reads the value kept.
    public static func failed(_ kind: ErrorKind = .failed, keeping value: Value? = nil) -> DataSourceState {
        guard let value else { return DataSourceState(phase: .failed, error: kind) }
        var state = loaded(value)
        state.error = kind
        return state
    }

    /// The state as formulas read it: a record of `phase`, `value`, `error`, `isRefreshing` and `hasMore`.
    var record: Value {
        .record([
            "phase": .string(phase.rawValue),
            "value": value ?? .null,
            "error": error.map { .record(["kind": .string($0.rawValue)]) } ?? .null,
            "isRefreshing": .bool(isRefreshing),
            "hasMore": .bool(hasMore)
        ])
    }
}

/// One of a screen's data sources, as a ``DataSourceLoader`` is asked for it: the source the screen names and the
/// arguments the screen gave it.
public struct DataSourceRequest: Hashable, Sendable {
    /// The name the screen reads the source under, `data.<name>`.
    public let name: Identifier
    /// The source, as `<data file>.<source>`.
    public let source: QualifiedName
    /// The source's definition: where its values come from, how they're cached and paged, and whether they're
    /// sensitive.
    public let definition: DataDefinition.Source
    /// The type of the source's values: its endpoint's response, its socket's message, its bundled file's type, or a
    /// list of its provider's items. A loader reads content as this type with NamusKitLanguage's `ContentDecoder`.
    public let valueType: ValueType
    /// The arguments, each already computed and checked.
    public let arguments: [Identifier: Value]
    /// Whether what the source gives back is personal data on this screen, as the validator proved: its definition
    /// says so, or the screen asks for it with a sensitive value, so what comes back is as sensitive as what was sent.
    /// A loader keeps such values in memory only, keys no shared cache by these arguments, and logs none of them; the
    /// validator refuses a cache on disk for them.
    public let isSensitive: Bool

    /// A request.
    public init(
        name: Identifier,
        source: QualifiedName,
        definition: DataDefinition.Source,
        valueType: ValueType,
        arguments: [Identifier: Value],
        isSensitive: Bool
    ) {
        self.name = name
        self.source = source
        self.definition = definition
        self.valueType = valueType
        self.arguments = arguments
        self.isSensitive = isSensitive
    }
}
