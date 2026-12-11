import Foundation
import NamusKitCore
import NamusKitLanguage

extension ActionRunner {
    // MARK: Capabilities

    /// Refuses the capability `name` for `refusal`, logging it.
    func refuse(_ name: QualifiedName, _ refusal: Refusal) -> Outcome {
        log.warning("Refused \(public: name): \(public: refusal.rawValue)")
        return .failed(.refused)
    }

    /// Refuses a capability the renderer doesn't run in this version, after the checks every capability takes, so an
    /// undeclared or disallowed one is refused for that reason first.
    func refuse(_ name: QualifiedName, _ refusal: Refusal, after origin: Origin) -> Outcome {
        if let earlier = check(name, from: origin) { return refuse(name, earlier) }
        return refuse(name, refusal)
    }

    /// The first of the checks before arguments that refuses `name`; nil when it passes them.
    func check(_ name: QualifiedName, from origin: Origin) -> Refusal? {
        guard let runtime else { return .unavailable }
        let app = runtime.app
        guard app.manifest.capabilities.contains(name) else { return .undeclared }
        let registered = app.vocabulary.capabilities[name]
        guard Self.builtInCapabilities.contains(name) || registered != nil else { return .unregistered }
        guard runtime.configuration.capabilities.allows(name) else { return .notAllowed }
        let needsPerson = registered.map {
            $0.trigger == .userAction || !$0.effects.isDisjoint(with: Self.guardedEffects)
        } ?? true
        guard !needsPerson || origin.isUserAction else { return .notUserAction }
        return nil
    }

    /// Calls the registered capability `name` with `arguments`, after every check.
    func call(
        _ name: QualifiedName,
        arguments: [Identifier: ArgumentValue],
        from origin: Origin
    ) async -> Outcome {
        if let refusal = check(name, from: origin) { return refuse(name, refusal) }
        guard let types = runtime?.types else { return .failed(.cancelled) }
        guard let capability = runtime?.app.vocabulary.capabilities[name] else { return refuse(name, .unregistered) }
        guard let values = checkedArguments(arguments, for: capability.parameters, from: origin) else {
            return refuse(name, .badArgument)
        }
        let isExclusive = capability.exclusivity == .exclusive
        if isExclusive {
            guard runningExclusive.insert(name).inserted else { return refuse(name, .busy) }
        }
        defer { if isExclusive { runningExclusive.remove(name) } }
        do {
            let result = try await capability.perform(NamusKitLanguage.Capability.Invocation(arguments: values))
            let fitted = capability.result.map { ValueCoercion.coerce(result, to: $0, in: types) } ?? .null
            guard let fitted else {
                log.error("\(public: name) failed: its result doesn't fit its declared type")
                return .failed(.failed)
            }
            log.info("\(public: name) succeeded")
            return .succeeded(fitted)
        } catch is CancellationError {
            log.info("\(public: name) was cancelled")
            return .failed(.cancelled)
        } catch {
            log.error("\(public: name) failed: \(error)")
            return .failed(.failed)
        }
    }

    /// `arguments` computed and fitted to `parameters`; nil when one has no value, doesn't fit, or isn't declared.
    ///
    /// Where a sensitive value may go isn't checked here: the validator proved it from the declared types, field by
    /// field, before the app could load. The renderer's own sensitivity errs towards sensitive (a row whose record
    /// holds any sensitive field counts as sensitive whole) because it only decides how a value is drawn; refusing
    /// with it would turn away a row's id the validator knows isn't personal.
    func checkedArguments(
        _ arguments: [Identifier: ArgumentValue],
        for parameters: [ParameterDeclaration],
        from origin: Origin
    ) -> [Identifier: Value]? {
        guard let runtime else { return nil }
        let context = ScreenContext(runtime: runtime, session: origin.session)
        guard Set(arguments.keys).isSubset(of: parameters.map(\.name)) else { return nil }
        var values: [Identifier: Value] = [:]
        for parameter in parameters {
            guard let given = arguments[parameter.name] else {
                guard parameter.type.isOptional else { return nil }
                values[parameter.name] = .null
                continue
            }
            guard let value = context.argument(given, locals: origin.locals, roots: origin.roots),
                  let fitted = ValueCoercion.coerce(value, to: parameter.type, in: runtime.types) else { return nil }
            values[parameter.name] = fitted
        }
        return values
    }

    /// Opens the manifest's link `name`: inside the app through its route table, or, once the person confirms, outside
    /// it.
    func openLink(
        _ name: Identifier,
        arguments: [Identifier: ArgumentValue],
        from origin: Origin
    ) async -> Outcome {
        let capability: QualifiedName = "link.open"
        if let refusal = check(capability, from: origin) { return refuse(capability, refusal) }
        guard let app = runtime?.app else { return .failed(.cancelled) }
        guard let link = app.manifest.links[name] else { return refuse(capability, .badArgument) }
        let parameters = link.parameters.map { name, kind in
            ParameterDeclaration(name, kind == .id ? .id : .string)
        }
        guard let values = checkedArguments(arguments, for: parameters, from: origin),
              let url = try? app.url(forLink: name, arguments: values),
              let host = Self.displayedHost(of: url) else {
            return refuse(capability, .badArgument)
        }
        switch link.destination {
        case .inApp:
            guard let opener = runtime?.configuration.inAppLinks, await opener.openInApp(url) else {
                log.error("link.open failed: no route opened the link \(public: name)")
                return .failed(.failed)
            }
            log.info("link.open succeeded")
            return .succeeded(.null)
        case .browser:
            // Only a screen on a stack can ask the person; a leaving or gone one would park the question where no one
            // sees it, and the list would wait for good.
            guard let session = origin.session, !session.isStopped, !origin.isLeaving, !Task.isCancelled else {
                log.info("link.open was cancelled: its screen has gone")
                return .failed(.cancelled)
            }
            session.answerPendingLink(false)
            let opens = await withCheckedContinuation { continuation in
                session.pendingLink = PendingLink(url: url, host: host, answer: continuation)
            }
            guard opens else {
                log.info("link.open was cancelled")
                return .failed(.cancelled)
            }
            guard let openOutside = runtime?.openOutside, await openOutside(url) else {
                log.error("link.open failed: the system didn't open the link \(public: name)")
                return .failed(.failed)
            }
            log.info("link.open succeeded")
            return .succeeded(.null)
        }
    }

    /// The host the person is told a link opens, as ASCII: an internationalised name in its Punycode form, so a
    /// look-alike host can't read as a trusted one. Nil when the link has no host.
    nonisolated static func displayedHost(of url: URL) -> String? {
        guard let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let host = components.encodedHost, !host.isEmpty else { return nil }
        return host
    }
}
