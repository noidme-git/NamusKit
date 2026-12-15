import Foundation
import NamusKitCore
import NamusKitLanguage
import NamusKitUI

// The renderer's own capabilities besides `link.open`: `api.send`, `share.show` and `permission.request`, and the
// permission step every capability that declares a permission takes. Each runs through the seam the app gave in its
// configuration, and is refused as unavailable when it gave none.
extension ActionRunner {
    // MARK: Permissions

    /// How a call that needs `permission` must end instead of running: refused, cancelled, or failed when the system
    /// couldn't tell or couldn't ask; nil when the permission is granted, or the person grants it now. `authorized` and
    /// `limited` grant it.
    ///
    /// The system's status of the permission is work outside the app, read for at most the limits'
    /// `capabilityTimeout`: a service that never answers fails the call. A permission the person declined before, or
    /// one something else doesn't allow, refuses the call as `permissionDenied` without asking, since the system
    /// won't ask again; no prompt shows, so with no `catch` the screen says the action isn't available. One never
    /// asked for is asked for only from the person's own action, on a screen still on a stack: from any other event it
    /// refuses the call as `notUserAction`, as the person declined nothing, and in a list running as its screen leaves
    /// the call is cancelled, as no one would see the prompt. The prompt waits on the person: see
    /// ``prompt(for:by:_:from:)``. With no ``PermissionRequester`` the renderer can't tell, so it refuses the call as
    /// unavailable.
    func ask(for permission: SystemPermission, by name: QualifiedName, from origin: Origin) async -> Outcome? {
        guard let requester = runtime?.configuration.permissions,
              let limit = runtime?.configuration.limits.capabilityTimeout else { return refuse(name, .unavailable) }
        let status: PermissionStatus
        do {
            status = try await wait(.outside(within: limit), from: origin) { await requester.status(of: permission) }
        } catch {
            guard error as? StoppedWaiting == .timedOut else {
                log.info("\(public: name) was cancelled")
                return .failed(.cancelled)
            }
            let kind = permission.rawValue
            log.error("\(public: name) failed: the \(public: kind) permission's status didn't come within \(limit)")
            return .failed(failure())
        }
        switch status {
        case .authorized, .limited: return nil
        case .denied, .restricted: return refuse(name, .permissionDenied)
        case .notDetermined: break
        }
        guard origin.isUserAction else { return refuse(name, .notUserAction) }
        return await prompt(for: permission, by: name, requester, from: origin)
    }

    /// Shows the system's prompt for `permission` through `requester`: nil when the person grants it, or how the call
    /// of `name` ends instead. The prompt waits on the person with no time limit, so it shows only when a person can
    /// answer it, and the call ends, cancelled, at once in a list no one can, or when its screen leaves. A person who
    /// declines refuses the call as `permissionDenied` by their own choice, so the screen says nothing; a system that
    /// couldn't ask fails it.
    private func prompt(
        for permission: SystemPermission,
        by name: QualifiedName,
        _ requester: any PermissionRequester,
        from origin: Origin
    ) async -> Outcome? {
        let kind = permission.rawValue
        guard let bound = bound(of: .onThePerson, from: origin) else { return cancelledWithItsScreen(name) }
        log.info("Asked for the \(public: kind) permission")
        do {
            let answer = try await wait(within: bound) { try await requester.request(permission) }
            guard !Self.grants(answer) else { return nil }
            return refuse(name, .permissionDenied, isPersonsChoice: answer == .denied)
        } catch StoppedWaiting.cancelled {
            return cancelledWithItsScreen(name)
        } catch {
            log.error("\(public: name) failed: the system couldn't ask for the \(public: kind) permission: \(error)")
            return .failed(failure())
        }
    }

    /// Whether `status` lets the app use the permission: in full, or in part.
    static func grants(_ status: PermissionStatus) -> Bool {
        status == .authorized || status == .limited
    }

    /// Runs `permission.request`: asks the person for `permission`, when it isn't granted already. Succeeds once it's
    /// granted, with `true` for `then` to read as `result`, the `bool` the language gives it; fails with
    /// `permissionDenied` when it isn't, whether the person declines now or it was refused before any prompt.
    func requestPermission(_ permission: SystemPermission, from origin: Origin) async -> Outcome {
        let name: QualifiedName = "permission.request"
        if let refusal = check(name, from: origin) { return refuse(name, refusal) }
        if let ended = await ask(for: permission, by: name, from: origin) { return ended }
        log.info("permission.request succeeded")
        return .succeeded(.bool(true))
    }

    // MARK: Sharing

    /// Runs `share.show`: offers the words or the link to the share sheet, once a person can still answer it.
    /// Succeeds when the person shared; cancelled when they closed the sheet. The sheet waits on the person with no
    /// time limit, and its call ends, cancelled, at once in a list no one can answer, or when its screen leaves.
    func share(_ content: Action.ShareContent, from origin: Origin) async -> Outcome {
        let name: QualifiedName = "share.show"
        if let refusal = check(name, from: origin) { return refuse(name, refusal) }
        guard let runtime else { return .failed(.cancelled) }
        guard let presenter = runtime.configuration.sharing else { return refuse(name, .unavailable) }
        let item: ShareItem
        switch content {
        case .text(let value):
            let context = ScreenContext(runtime: runtime, session: origin.session)
            guard let text = context.text(value, locals: origin.locals, roots: origin.roots) else {
                return refuse(name, .badArgument)
            }
            item = .text(text)
        case .link(let link, let arguments):
            guard let url = url(ofLink: link, arguments: arguments, from: origin) else {
                return refuse(name, .badArgument)
            }
            item = .link(url)
        }
        guard let shared = try? await wait(.onThePerson, from: origin, { await presenter.share(item) }) else {
            return cancelledWithItsScreen(name)
        }
        guard shared else {
            log.info("share.show was cancelled")
            return .failed(.cancelled)
        }
        log.info("share.show succeeded")
        return .succeeded(.null)
    }

    /// The address of the manifest's link `name` with `arguments` computed and checked; nil when the link doesn't
    /// exist, an argument doesn't fit, or the address can't be composed.
    func url(ofLink name: Identifier, arguments: [Identifier: ArgumentValue], from origin: Origin) -> URL? {
        guard let app = runtime?.app, let link = app.manifest.links[name] else { return nil }
        let parameters = link.parameters.map { name, kind in
            ParameterDeclaration(name, kind == .id ? .id : .string)
        }
        guard let values = checkedArguments(arguments, for: parameters, from: origin) else { return nil }
        return try? app.url(forLink: name, arguments: values)
    }

    // MARK: Endpoints

    /// Runs `api.send`: sends the request the endpoint `endpoint` declares, with `arguments` computed and checked,
    /// through the app's ``BackendClient``, for at most the endpoint's `timeout`, or else the limits' timeout for
    /// `api.send`, and reads the response as the endpoint's declared type through the runtime's `ContentDecoder`,
    /// which `then` reads as `result`.
    func send(_ endpoint: QualifiedName, arguments: [Identifier: ArgumentValue], from origin: Origin) async -> Outcome {
        let name: QualifiedName = "api.send"
        if let refusal = check(name, from: origin) { return refuse(name, refusal) }
        guard let runtime else { return .failed(.cancelled) }
        guard let client = runtime.configuration.backends else { return refuse(name, .unavailable) }
        guard let declared = runtime.app.endpoint(named: endpoint) else { return refuse(name, .badArgument) }
        let parameters = declared.parameters.map { ParameterDeclaration($0.key, $0.value) }
        guard let values = checkedArguments(arguments, for: parameters, from: origin),
              let request = BackendRequest(endpoint: endpoint, arguments: values, in: runtime.app) else {
            return refuse(name, .badArgument)
        }
        let limits = runtime.configuration.limits
        let timeout = limits.timeout(forEndpoint: endpoint, in: runtime.app, otherwise: limits.capabilityTimeout)
        let decoder = runtime.content
        do {
            let body = try await wait(.outside(within: timeout), from: origin) { try await client.send(request) }
            let response = try decoder.decode(body, as: declared.response, maximumBytes: request.maximumResponseBytes)
            log.info("api.send succeeded: \(public: endpoint)")
            return .succeeded(response)
        } catch StoppedWaiting.timedOut {
            log.error("api.send failed: \(public: endpoint) didn't answer within \(timeout)")
            return .failed(failure())
        } catch StoppedWaiting.cancelled, is CancellationError {
            log.info("api.send was cancelled")
            return .failed(.cancelled)
        } catch {
            log.error("api.send failed: \(public: endpoint): \(error)")
            return .failed(failure())
        }
    }

    /// Why work outside the app failed, as `error.kind` reads it: `offline` while the device is known to be offline,
    /// `failed` otherwise.
    func failure() -> DataSourceState.ErrorKind {
        runtime?.environment.isOnline == false ? .offline : .failed
    }
}
