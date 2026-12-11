import Foundation
import NamusKitCore
import NamusKitLanguage

// The renderer's own capabilities besides `link.open`: `api.send`, `share.show` and `permission.request`, and the
// permission step every capability that declares a permission takes. Each runs through the seam the app gave in its
// configuration, and is refused as unavailable when it gave none.
extension ActionRunner {
    // MARK: Permissions

    /// The refusal for a call that needs `permission`; nil when it's granted, or the person grants it now.
    ///
    /// The person is asked only from their own action, on a screen still on a stack; from any other event a
    /// permission not granted already refuses the call. With no ``PermissionRequester`` the renderer can't tell, so
    /// it refuses the call as unavailable.
    func ask(for permission: SystemPermission, from origin: Origin) async -> Refusal? {
        guard let requester = runtime?.configuration.permissions else { return .unavailable }
        if await requester.isGranted(permission) { return nil }
        guard origin.isUserAction, origin.mayInteract, !Task.isCancelled else { return .permissionDenied }
        log.info("Asked for the \(public: permission.rawValue) permission")
        return await requester.request(permission) ? nil : .permissionDenied
    }

    /// Runs `permission.request`: asks the person for `permission`, when it isn't granted already. Succeeds once it's
    /// granted; fails with `permissionDenied` when the person declines.
    func requestPermission(_ permission: SystemPermission, from origin: Origin) async -> Outcome {
        let name: QualifiedName = "permission.request"
        if let refusal = check(name, from: origin) { return refuse(name, refusal) }
        if let refusal = await ask(for: permission, from: origin) { return refuse(name, refusal) }
        log.info("permission.request succeeded")
        return .succeeded(.null)
    }

    // MARK: Sharing

    /// Runs `share.show`: offers the words or the link to the share sheet, once the screen can still show it.
    /// Succeeds when the person shared; cancelled when they closed the sheet.
    func share(_ content: Action.ShareContent, from origin: Origin) async -> Outcome {
        let name: QualifiedName = "share.show"
        if let refusal = check(name, from: origin) { return refuse(name, refusal) }
        guard let runtime else { return .failed(.cancelled) }
        guard let presenter = runtime.configuration.sharing else { return refuse(name, .unavailable) }
        let shared: SharedContent
        switch content {
        case .text(let value):
            let context = ScreenContext(runtime: runtime, session: origin.session)
            guard let text = context.text(value, locals: origin.locals, roots: origin.roots) else {
                return refuse(name, .badArgument)
            }
            shared = .text(text)
        case .link(let link, let arguments):
            guard let url = url(ofLink: link, arguments: arguments, from: origin) else {
                return refuse(name, .badArgument)
            }
            shared = .link(url)
        }
        guard origin.mayInteract, !Task.isCancelled else {
            log.info("share.show was cancelled: its screen has gone")
            return .failed(.cancelled)
        }
        guard await presenter.share(shared) else {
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
    /// through the app's ``BackendClient``, for at most the endpoint's `timeout`, or else the limits'
    /// `actionDeadline`, and reads the response as the endpoint's declared type through NamusKitLanguage's
    /// `ContentDecoder`, which `then` reads as `result`.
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
        let deadline = declared.timeout ?? runtime.configuration.limits.actionDeadline
        let decoder = ContentDecoder(app: runtime.app, log: runtime.configuration.log)
        do {
            let body = try await Deadline.run(within: deadline, on: runtime.configuration.stopwatch) {
                try await client.send(request)
            }
            let response = try decoder.decode(body, as: declared.response, maximumBytes: request.maximumResponseBytes)
            log.info("api.send succeeded: \(public: endpoint)")
            return .succeeded(response)
        } catch is Deadline.Passed {
            log.error("api.send failed: \(public: endpoint) didn't answer within \(deadline)")
            return .failed(failure())
        } catch is CancellationError {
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
