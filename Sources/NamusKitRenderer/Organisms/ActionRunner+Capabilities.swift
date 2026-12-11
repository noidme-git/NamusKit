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
        guard let capability = runtime.app.vocabulary.capabilities[name] else { return refuse(name, .unregistered) }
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
            let fitted = capability.result.map { ValueCoercion.coerce(result, to: $0, in: runtime.types) } ?? .null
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

    /// `arguments` computed and fitted to `parameters`; nil when one has no value, doesn't fit, isn't declared, or is
    /// a sensitive value given to a parameter that doesn't take one.
    func checkedArguments(
        _ arguments: [Identifier: ArgumentValue],
        for parameters: [ParameterDeclaration],
        from origin: Origin
    ) -> [Identifier: Value]? {
        let context = ScreenContext(runtime: runtime, session: origin.session)
        guard Set(arguments.keys).isSubset(of: parameters.map(\.name)) else { return nil }
        var values: [Identifier: Value] = [:]
        for parameter in parameters {
            guard let given = arguments[parameter.name] else {
                guard parameter.type.isOptional else { return nil }
                values[parameter.name] = .null
                continue
            }
            if case .formula(let formula) = given, !parameter.isSensitive,
               context.isSensitive(formula, locals: origin.locals) {
                return nil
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
        guard let link = runtime.app.manifest.links[name] else { return refuse(capability, .badArgument) }
        let parameters = link.parameters.map { name, kind in
            ParameterDeclaration(name, kind == .id ? .id : .string)
        }
        guard let values = checkedArguments(arguments, for: parameters, from: origin),
              let url = try? runtime.app.url(forLink: name, arguments: values) else {
            return refuse(capability, .badArgument)
        }
        switch link.destination {
        case .inApp:
            guard let opener = runtime.configuration.inAppLinks, await opener.openInApp(url) else {
                log.error("link.open failed: no route opened the link \(public: name)")
                return .failed(.failed)
            }
            log.info("link.open succeeded")
            return .succeeded(.null)
        case .browser:
            guard let session = origin.session else { return .failed(.failed) }
            session.answerPendingLink(false)
            let host = url.host(percentEncoded: false) ?? ""
            let opens = await withCheckedContinuation { continuation in
                session.pendingLink = PendingLink(url: url, host: host, answer: continuation)
            }
            guard opens else {
                log.info("link.open was cancelled")
                return .failed(.cancelled)
            }
            guard let openOutside = runtime.openOutside, await openOutside(url) else {
                log.error("link.open failed: the system didn't open the link \(public: name)")
                return .failed(.failed)
            }
            log.info("link.open succeeded")
            return .succeeded(.null)
        }
    }
}
