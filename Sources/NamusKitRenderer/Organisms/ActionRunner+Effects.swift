import Foundation
import NamusKitCore
import NamusKitLanguage

// The effects that move the person or load data: navigation, and reloading or paging a source.
extension ActionRunner {
    // MARK: Navigation

    /// Runs a navigation effect. Returns whether `effect` was one. A list leaving its screen never navigates.
    func move(_ effect: Action.Effect, from origin: Origin) -> Bool {
        guard let runtime, let change = navigationChange(effect, in: runtime.navigation, from: origin) else {
            return false
        }
        guard origin.mayInteract else {
            log.warning("Skipped navigating: the list runs as its screen leaves")
            return true
        }
        if change() { releaseSessions(after: origin, in: runtime) }
        return true
    }

    /// Lets go of the screens navigation took off every stack. When the list's own screen is one of them, the rest of
    /// the list, and of the lists around it, runs as its screen leaves.
    private func releaseSessions(after origin: Origin, in runtime: AppRuntime) {
        if let session = origin.session, !origin.list.isLeaving,
           !runtime.navigation.liveInstances.contains(session.instance.id) {
            origin.list.isLeaving = true
            log.debug("The list took its own screen away: the rest runs as the screen leaves")
        }
        runtime.releaseSessions()
    }

    /// The change `effect` makes to `navigation`, run when called, returning whether a screen left a stack; nil when
    /// `effect` doesn't navigate. A push or a presentation prepares its own screen and lets go of none.
    private func navigationChange(
        _ effect: Action.Effect,
        in navigation: NavigationModel,
        from origin: Origin
    ) -> (() -> Bool)? {
        switch effect {
        case .push(let screen, let arguments):
            { [self] in
                navigate(to: screen, arguments: arguments, from: origin) { navigation.push($0) }
                return false
            }
        case .present(let screen, let arguments, let style):
            { [self] in
                navigate(to: screen, arguments: arguments, from: origin) { navigation.present($0, style: style) }
                return false
            }
        case .back: { navigation.back() }
        case .dismiss: { navigation.dismiss() }
        case .selectTab(let tab): { navigation.select(tab: tab) }
        default: nil
        }
    }

    /// Pushes or presents `screen` with `arguments` computed and checked against its parameters. A screen whose
    /// arguments don't fit isn't shown.
    func navigate(
        to screen: Identifier,
        arguments: [Identifier: ArgumentValue],
        from origin: Origin,
        move: (ScreenInstance) -> Bool
    ) {
        guard let runtime else { return }
        let app = runtime.app
        let parameters: [Identifier: ValueType]
        if let definition = app.screens[screen] {
            parameters = definition.parameters
        } else if let native = app.vocabulary.nativeScreens[screen] {
            parameters = Dictionary(uniqueKeysWithValues: native.parameters.map { ($0.name, $0.type) })
        } else {
            log.warning("Refused to navigate to \(public: screen): the app has no such screen")
            return
        }
        let context = ScreenContext(runtime: runtime, session: origin.session)
        var values: [Identifier: Value] = [:]
        var sensitive: Set<Identifier> = []
        for (name, type) in parameters {
            let value = arguments[name].flatMap { context.argument($0, locals: origin.locals, roots: origin.roots) }
            guard let fitted = value.flatMap({ ValueCoercion.coerce($0, to: type, in: runtime.types) })
                ?? (type.isOptional ? Value.null : nil) else {
                log.warning("Refused to navigate to \(public: screen): the argument \(public: name) has no value")
                return
            }
            values[name] = fitted
            if case .formula(let formula)? = arguments[name], context.isSensitive(formula, locals: origin.locals) {
                sensitive.insert(name)
            }
        }
        let instance = ScreenInstance(screen: screen, arguments: values, sensitiveArguments: sensitive)
        if move(instance) {
            runtime.prepare(instance)
            releaseSessions(after: origin, in: runtime)
        }
    }

    // MARK: Data

    /// Reloads `source`, or loads its next page, through the app's loader, for at most the source's deadline: its
    /// endpoint's `timeout` when it declares one, or else the limits' `actionDeadline`.
    func load(_ source: Identifier, more: Bool, from origin: Origin) async -> Outcome {
        guard let runtime else { return .failed(.cancelled) }
        let configuration = runtime.configuration
        var dataLog = configuration.log
        dataLog.category = "renderer.data"
        let verb = more ? "load more" : "reload"
        guard let request = origin.session?.sources[source]?.request else {
            dataLog.warning("Source \(public: source) can't \(public: verb): it isn't listening")
            return .failed(.failed)
        }
        let loader = configuration.data
        let deadline = Self.deadline(of: request, in: runtime)
        do {
            try await Deadline.run(within: deadline, on: configuration.stopwatch) {
                if more { try await loader.loadMore(request) } else { try await loader.reload(request) }
            }
            return .succeeded(.null)
        } catch is Deadline.Passed {
            dataLog.error("Source \(public: source) failed to \(public: verb): it didn't end within \(deadline)")
            return .failed(failure())
        } catch is CancellationError {
            return .failed(.cancelled)
        } catch {
            dataLog.error("Source \(public: source) failed to \(public: verb): \(error)")
            return .failed(failure())
        }
    }

    /// How long a reload or a load of more of `request`'s source may take: its endpoint's `timeout` when it declares
    /// one, or else the limits' `actionDeadline`.
    static func deadline(of request: DataSourceRequest, in runtime: AppRuntime) -> Duration {
        guard case .endpoint(let name) = request.definition.origin,
              let timeout = runtime.app.dataFiles[request.source.namespace]?.endpoints[name]?.timeout else {
            return runtime.configuration.limits.actionDeadline
        }
        return timeout
    }
}
