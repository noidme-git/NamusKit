import Foundation
import NamusKitCore
import NamusKitLanguage
import NamusKitUI

extension ActionRunner {
    // MARK: Capabilities

    /// Refuses the capability `name` for `refusal`, logging it: `error.kind` reads `permissionDenied` when its
    /// permission isn't granted, and `refused` for any other refusal.
    ///
    /// - Parameter isPersonsChoice: Whether the person chose the refusal during the action, by declining the
    ///   permission prompt it showed, so the screen says nothing of it.
    func refuse(_ name: QualifiedName, _ refusal: Refusal, isPersonsChoice: Bool = false) -> Outcome {
        log.warning("Refused \(public: name): \(public: refusal.rawValue)")
        return .failed(refusal == .permissionDenied ? .permissionDenied : .refused, isPersonsChoice: isPersonsChoice)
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

    /// Calls the registered capability `name` with `arguments`, after every check. Its result reaches `then` rebuilt by
    /// the runtime's `ContentDecoder` as content of its declared type, by every rule content from the network is held
    /// to, since a kit's Swift built it from what it was given and what people sent; one that doesn't fit fails.
    ///
    /// The call starts only once its wait has a bound (see ``bound(of:from:)``): one that states no timeout waits on
    /// the person, so in a list no one can answer it ends at once, cancelled, and one the run has no time left for
    /// doesn't start. A capability that runs one call at a time takes its slot only then, so a call that never starts
    /// never keeps it busy.
    func call(
        _ name: QualifiedName,
        arguments: [Identifier: ArgumentValue],
        from origin: Origin
    ) async -> Outcome {
        if let refusal = check(name, from: origin) { return refuse(name, refusal) }
        guard let content = runtime?.content else { return .failed(.cancelled) }
        guard let capability = runtime?.app.vocabulary.capabilities[name] else { return refuse(name, .unregistered) }
        guard let values = checkedArguments(arguments, for: capability.parameters, from: origin) else {
            return refuse(name, .badArgument)
        }
        if let permission = capability.permission, let ended = await ask(for: permission, by: name, from: origin) {
            return ended
        }
        guard let limits = runtime?.configuration.limits else { return .failed(.cancelled) }
        let timeout = limits.timeout(for: capability)
        // A capability that states no timeout waits on the person.
        let wait: Wait = timeout.map { .outside(within: $0) } ?? .onThePerson
        // The wait is bound before the slot is taken, so a call that never starts never holds one.
        guard let bound = bound(of: wait, from: origin) else {
            guard wait == .onThePerson else {
                // The run has no time left for it, which ends the run.
                log.info("\(public: name) was cancelled")
                return .failed(.cancelled)
            }
            return cancelledWithItsScreen(name)
        }
        if capability.exclusivity == .exclusive {
            guard runningExclusive.insert(name).inserted else { return refuse(name, .busy) }
        }
        return await perform(capability, with: values, within: bound, timeout: timeout, fittingBy: content)
    }

    /// Runs `capability` with `values` once its wait has `bound`, holding the slot of one that runs one call at a time,
    /// which the caller took, until the call really ends, and fits its result by `content` as
    /// ``call(_:arguments:from:)`` says. It always starts the call, so the slot is always freed.
    private func perform(
        _ capability: NamusKitLanguage.Capability,
        with values: [Identifier: Value],
        within bound: Bound,
        timeout: Duration?,
        fittingBy content: ContentDecoder
    ) async -> Outcome {
        let name = capability.name
        let isExclusive = capability.exclusivity == .exclusive
        let invocation = NamusKitLanguage.Capability.Invocation(arguments: values)
        do {
            let result = try await wait(
                within: bound,
                onLateEnd: Self.noteLateEnd(of: name, in: log),
                { @MainActor [weak self] in
                    // The slot is held until the call really ends, in time or not, so a call that outlives its
                    // timeout still keeps a second one from running beside it.
                    defer { if isExclusive { self?.runningExclusive.remove(name) } }
                    return try await capability.perform(invocation)
                }
            )
            guard let fitted = fit(result, of: capability, by: content) else {
                log.error("\(public: name) failed: its result doesn't fit its declared type")
                return .failed(.failed)
            }
            log.info("\(public: name) succeeded")
            return .succeeded(fitted)
        } catch StoppedWaiting.timedOut {
            // Only a call with a timeout can pass it.
            log.error("\(public: name) failed: it didn't end within \(timeout ?? .zero)")
            return .failed(failure())
        } catch StoppedWaiting.cancelled, is CancellationError {
            log.info("\(public: name) was cancelled")
            return .failed(.cancelled)
        } catch {
            log.error("\(public: name) failed: \(error)")
            return .failed(failure())
        }
    }

    /// `result`, what `capability` returned, as `then` reads it: rebuilt by `content` as content of the capability's
    /// declared result type, less the items of its lists that don't fit, which it notes at warning; null when the
    /// capability declares none; nil when the result doesn't fit as a whole.
    private func fit(
        _ result: Value,
        of capability: NamusKitLanguage.Capability,
        by content: ContentDecoder
    ) -> Value? {
        guard let type = capability.result else { return .null }
        guard let rebuilt = try? content.rebuild(result, as: type) else { return nil }
        if rebuilt.droppedItems > 0 {
            log.warning(
                """
                \(public: capability.name) dropped \(rebuilt.droppedItems) item(s) of its result that don't fit \
                \(public: type)
                """
            )
        }
        return rebuilt.value
    }

    /// Notes in `log` how the capability `name` ended after its caller stopped waiting; its result is dropped. At
    /// warning when its timeout had passed, a problem the runner recovered from; at debug when its call was cancelled,
    /// as when the person left the screen or a data wipe ended the run, as no time limit passed.
    static func noteLateEnd(
        of name: QualifiedName,
        in log: Log
    ) -> @Sendable (Result<Value, any Error>, Deadline.Ending) -> Void {
        { late, ending in
            switch (ending, late) {
            case (.timedOut, .success):
                log.warning("\(public: name) succeeded after its timeout: its result was dropped")
            case (.timedOut, .failure(let error)):
                log.warning("\(public: name) ended after its timeout: \(error)")
            case (.cancelled, _):
                log.debug("\(public: name) ended after its call was cancelled: its result was dropped")
            }
        }
    }

    /// `arguments` computed and fitted to `parameters`; nil when one has no value, doesn't fit, or isn't declared.
    ///
    /// Where a sensitive value may go isn't checked here: the validator proved it from the declared types, field by
    /// field, before the app could load. The renderer's own sensitivity errs towards sensitive (a row whose record
    /// holds a sensitive field at any depth counts as sensitive whole) because it only decides how a value is drawn
    /// and passed on; refusing with it would turn away a row's id the validator knows isn't personal.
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
    /// it. A link into the app is refused as unavailable when the app gave no ``InAppLinkOpener``, as the renderer's
    /// other capabilities are without their seams, before its arguments are checked. The person is told the host the
    /// link really reaches, as NamusKitUI's `LinkDestination` reads it; a link it reads no destination in is refused as
    /// a bad argument.
    ///
    /// The app's routes are work outside the runner, given the limits' `capabilityTimeout` to open a link into the app.
    /// The question, and the system opening the link outside the app, which may ask the person again, wait on the
    /// person with no time limit, and end, cancelled, when the screen leaves.
    func openLink(
        _ name: Identifier,
        arguments: [Identifier: ArgumentValue],
        from origin: Origin
    ) async -> Outcome {
        let capability: QualifiedName = "link.open"
        if let refusal = check(capability, from: origin) { return refuse(capability, refusal) }
        guard let app = runtime?.app else { return .failed(.cancelled) }
        guard let link = app.manifest.links[name] else { return refuse(capability, .badArgument) }
        let opener = runtime?.configuration.inAppLinks
        if link.destination == .inApp, opener == nil { return refuse(capability, .unavailable) }
        guard let url = url(ofLink: name, arguments: arguments, from: origin),
              let destination = LinkDestination(url: url) else {
            return refuse(capability, .badArgument)
        }
        switch link.destination {
        case .inApp:
            guard let opener else { return refuse(capability, .unavailable) }
            return await openInApp(url, named: name, by: opener, from: origin)
        case .browser:
            return await openInBrowser(url, named: name, reaching: destination, from: origin)
        }
    }

    /// Opens the manifest's link `name`, at `url`, inside the app through `opener`, for at most the limits'
    /// `capabilityTimeout`.
    private func openInApp(
        _ url: URL,
        named name: Identifier,
        by opener: any InAppLinkOpener,
        from origin: Origin
    ) async -> Outcome {
        guard let limit = runtime?.configuration.limits.capabilityTimeout else { return .failed(.cancelled) }
        let opened: Bool
        do {
            opened = try await wait(.outside(within: limit), from: origin) { await opener.open(url) }
        } catch StoppedWaiting.timedOut {
            log.error("link.open failed: no route opened the link \(public: name) within \(limit)")
            return .failed(failure())
        } catch {
            log.info("link.open was cancelled")
            return .failed(.cancelled)
        }
        guard opened else {
            log.error("link.open failed: no route opened the link \(public: name)")
            return .failed(.failed)
        }
        log.info("link.open succeeded")
        return .succeeded(.null)
    }

    /// Opens the manifest's link `name`, at `url`, outside the app once the person confirms it reaches `destination`.
    /// The session answers the question no when its screen leaves. Both waits are the person's: no time limit cuts
    /// the question or the system opening the link, and neither counts against the run.
    private func openInBrowser(
        _ url: URL,
        named name: Identifier,
        reaching destination: LinkDestination,
        from origin: Origin
    ) async -> Outcome {
        // Only a list a person can still answer asks; a leaving one would park the question where no one sees it, and
        // the list would wait for good.
        guard let session = origin.session, origin.canAskThePerson else {
            return cancelledWithItsScreen("link.open")
        }
        session.answerPendingLink(false)
        let opens = await origin.budget.onThePerson {
            await withCheckedContinuation { continuation in
                session.pendingLink = PendingLink(destination: destination, answer: continuation)
            }
        }
        guard opens else {
            log.info("link.open was cancelled")
            return .failed(.cancelled)
        }
        let openOutside = runtime?.openOutside
        let opening: @Sendable () async -> Bool = { @MainActor in await openOutside?(url) ?? false }
        guard let opened = try? await wait(.onThePerson, from: origin, opening) else {
            return cancelledWithItsScreen("link.open")
        }
        guard opened else {
            log.error("link.open failed: the system didn't open the link \(public: name)")
            return .failed(.failed)
        }
        log.info("link.open succeeded")
        return .succeeded(.null)
    }
}
