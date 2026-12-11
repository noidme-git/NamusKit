import NamusKitCore
import NamusKitLanguage

/// Every component and native screen a renderer can draw: its own standard components, and the adapters an app or
/// its kits add.
///
/// One adapter draws each component type, and the first registration of a type is the one kept, so nothing can quietly
/// replace another's, the renderer's own included. ``register(into:)`` adds every schema, the enumerations they take
/// and every native screen to Core's `Registry`, which NamusKitLanguage's `Vocabulary` reads, so the validator checks
/// definitions against exactly what this renderer draws.
///
/// It writes under "renderer.adapters" at warning each registration it refuses, by the component type or screen
/// identifier, and at debug each one it adds.
///
/// ```swift
/// var adapters = ComponentAdapters(log: log)
/// try adapters.add(ComponentAdapter(videoTileSchema) { node in VideoTile(node) })
/// try adapters.add(NativeScreenAdapter(NativeScreen("camera")) { _ in CameraScreen() })
/// var registry = Registry()
/// adapters.register(into: &registry)
/// let vocabulary = Vocabulary(registry: registry)
/// ```
public struct ComponentAdapters: Sendable {
    /// The adapters added, by component type.
    private(set) var added: [ComponentType: ComponentAdapter] = [:]
    /// The native screens added, by identifier.
    private(set) var nativeScreens: [Identifier: NativeScreenAdapter] = [:]
    private let log: Log

    /// The renderer's standard components, and nothing added, noting what's added and refused in `log`.
    public init(log: Log = .disabled) {
        var log = log
        log.category = "renderer.adapters"
        self.log = log
    }

    /// The types of every component this renderer draws, sorted: its own and the ones added.
    public var componentTypes: [ComponentType] {
        (StandardComponent.allCases.map(\.type) + added.keys).sorted()
    }

    /// The identifiers of the native screens added, sorted.
    public var nativeScreenIDs: [Identifier] {
        nativeScreens.keys.sorted()
    }

    /// Adds an adapter for a component an app or a kit defines.
    ///
    /// - Throws: ``RendererError/duplicateComponent(_:)`` when a component of the type is already drawn, by the
    ///   renderer or by an adapter added earlier; ``RendererError/builtInComponent(_:)`` for a node the language itself
    ///   defines, such as `ForEach`.
    public mutating func add(_ adapter: ComponentAdapter) throws(RendererError) {
        let type = adapter.schema.type
        guard ![ComponentType.forEach, .dataPhase, .fragment].contains(type) else {
            log.warning("Refused an adapter for \(public: type): the language draws it")
            throw .builtInComponent(type)
        }
        guard StandardComponent(type) == nil, added[type] == nil else {
            log.warning("Refused an adapter for \(public: type): it's already drawn")
            throw .duplicateComponent(type)
        }
        added[type] = adapter
        log.debug("Added an adapter for \(public: type)")
    }

    /// Adds the view of a screen the app draws in Swift.
    ///
    /// - Throws: ``RendererError/duplicateNativeScreen(_:)`` when a screen with the identifier was added earlier.
    public mutating func add(_ screen: NativeScreenAdapter) throws(RendererError) {
        guard nativeScreens[screen.screen.id] == nil else {
            log.warning("Refused the native screen \(public: screen.screen.id): it's already added")
            throw .duplicateNativeScreen(screen.screen.id)
        }
        nativeScreens[screen.screen.id] = screen
        log.debug("Added the native screen \(public: screen.screen.id)")
    }

    /// Adds every component's schema, the enumerations the standard components take, and every native screen to
    /// `registry`, for NamusKitLanguage's `Vocabulary`.
    public func register(into registry: inout Registry) {
        for enumeration in StandardComponent.Enumerations.all { registry.add(enumeration) }
        for component in StandardComponent.allCases { registry.add(component.schema) }
        for type in added.keys.sorted() {
            if let schema = added[type]?.schema { registry.add(schema) }
        }
        for id in nativeScreens.keys.sorted() {
            if let screen = nativeScreens[id]?.screen { registry.add(screen) }
        }
    }

    /// The adapter added for `type`, or nil for a standard component or one nothing draws.
    func adapter(for type: ComponentType) -> ComponentAdapter? {
        added[type]
    }

    /// The view added for the native screen `id`, or nil.
    func nativeScreen(_ id: Identifier) -> NativeScreenAdapter? {
        nativeScreens[id]
    }
}
