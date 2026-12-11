import Foundation
import NamusKitCore
import NamusKitLanguage
import NamusKitRealtime
import Synchronization
import Testing
@testable import NamusKitRenderer

// Fixtures and expectations stay on one line each, so a case reads as the file or value it stands for.
// swiftlint:disable line_length

/// The renderer's own capabilities run through the seams the app gives: `api.send` through its backend client,
/// `permission.request` and a capability's permission through its permission requester, `share.show` through its
/// share sheet; work that never returns has a deadline; and `env.isOnline` follows the network.
@MainActor
@Suite(.timeLimit(.minutes(1)))
struct BuiltInTests {
    // MARK: api.send

    /// A run of the shop example on its product screen, with `backends` answering, and its add button.
    func productScreen(
        backends: ScriptedBackends?,
        limits: RendererLimits = .standard
    ) async throws -> (TestRun, ScreenSession, ResolvedNode) {
        let contents = try ExampleProjects.contents("shop")
        let run = try await TestRun.start(
            contents: contents,
            strings: try ExampleProjects.strings(contents),
            allowing: ["api.send"],
            data: ["shop.product": [.loaded(ShopContent.product())], "shop.products": [.loaded(ShopContent.rows)]],
            limits: limits
        ) { $0.backends = backends }
        let product = ScreenInstance(screen: "product", arguments: ["productID": .string("p-1")])
        #expect(run.runtime.navigation.push(product))
        let session = try await run.top()
        let bar = try #require(session.definition?.bottomBar)
        guard case .component(let button, _) = run.context(session).resolve(bar, at: JSONPointer(tokens: ["bottomBar"]), locals: LocalScope()) else {
            throw BuiltInFailure.notDrawn
        }
        return (run, session, button)
    }

    @Test func anEndpointCallSendsTheDeclaredRequestAndItsThenReadsTheResponse() async throws {
        let backends = ScriptedBackends(answers: ["shop.addToCart": Data(#"{"lineCount":3,"extra":true}"#.utf8)])
        let (run, session, button) = try await productScreen(backends: backends)
        await run.run("tap", on: button, in: session)
        #expect(run.runtime.appState.value(of: "cartCount") == .integer(3))
        #expect(session.store.value(of: "showsAdded") == .bool(true))
        #expect(session.store.value(of: "isAdding") == .bool(false))
        let request = try #require(backends.requests.first { $0.endpoint == "shop.addToCart" })
        #expect(request.backend == "shop")
        #expect(request.method == .post)
        #expect(request.url.absoluteString == "https://api.shop.example/v1/cart/lines")
        #expect(request.body.map { String(decoding: $0, as: UTF8.self) } == #"{"productID":"p-1","quantity":1}"#)
        #expect(request.isWrite && !request.isIdempotent)
        #expect(run.entries("renderer.actions").contains { $0.level == .info && $0.message == "api.send succeeded: shop.addToCart" })
    }

    @Test func aResponseThatDoesntFitItsTypeRunsTheCatch() async throws {
        let backends = ScriptedBackends(answers: ["shop.addToCart": Data(#"{"lineCount":"three"}"#.utf8)])
        let (run, session, button) = try await productScreen(backends: backends)
        await run.run("tap", on: button, in: session)
        #expect(session.alert == "addFailed")
        #expect(run.runtime.appState.value(of: "cartCount") == .integer(0))
    }

    @Test func anEndpointCallWithNoBackendClientIsRefusedAndItsCatchRuns() async throws {
        let (run, session, button) = try await productScreen(backends: nil)
        await run.run("tap", on: button, in: session)
        #expect(session.alert == "addFailed")
        #expect(run.entries("renderer.actions").contains { $0.message == "Refused api.send: unavailable" })
    }

    /// A backend that never answers: once the deadline passes the call fails, its catch runs, and its node takes the
    /// next tap.
    @Test func anEndpointThatNeverAnswersFailsAtTheDeadline() async throws {
        var limits = RendererLimits.standard
        limits.actionDeadline = .seconds(5)
        let backends = ScriptedBackends(answers: [:], holding: ["shop.addToCart"])
        let (run, session, button) = try await productScreen(backends: backends, limits: limits)
        let task = try #require(run.start("tap", on: button, in: session))
        await backends.waitForRequests(to: "shop.addToCart", count: 1)
        run.clock.advance(by: .seconds(5))
        await task.value
        #expect(session.alert == "addFailed")
        #expect(run.entries("renderer.actions").contains { $0.level == .error && $0.message == "api.send failed: shop.addToCart didn't answer within 5.0 seconds" })
        session.alert = nil
        let again = try #require(run.start("tap", on: button, in: session))
        await backends.waitForRequests(to: "shop.addToCart", count: 2)
        backends.release()
        await again.value
    }

    // MARK: Deadlines

    /// An exclusive capability that never returns: at the deadline it fails, and both its node's event and its
    /// one-at-a-time slot are free again.
    @Test func aCapabilityThatNeverReturnsFreesItsNodeAndItsSlotAtTheDeadline() async throws {
        var limits = RendererLimits.standard
        limits.capabilityDeadlines["message.send"] = .seconds(2)
        let (run, session, buttons) = try await ActionTests().start(limits: limits)
        await run.recorder.hold("message.send")
        let first = try #require(run.start("tap", on: buttons[0], in: session))
        await run.recorder.waitUntilHeld(1)
        run.clock.advance(by: .seconds(2))
        await first.value
        #expect(session.store.value(of: "outcome") == .string("caught"))
        #expect(run.runtime.runner.runningExclusive.isEmpty)
        let second = try #require(run.start("tap", on: buttons[0], in: session))
        await run.recorder.waitUntilHeld(2)
        #expect(await run.recorder.calls.count == 2)
        await run.recorder.release()
        await second.value
    }

    @Test func aCapabilitysOwnDeadlineReplacesTheStandardOne() {
        var limits = RendererLimits.standard
        limits.capabilityDeadlines["purchase.buy"] = .seconds(600)
        #expect(limits.deadline(of: "purchase.buy") == .seconds(600))
        #expect(limits.deadline(of: "message.send") == limits.actionDeadline)
    }

    // MARK: Permissions and sharing

    /// `error.kind` by name, as a string the outcome state holds.
    static let kind = ["refused", "cancelled", "permissionDenied", "offline"].map { "error.kind == '\($0)' ? '\($0)' : " }.joined() + "'failed'"

    static let systemProject = MiniProject.home(
        manifest: #"""
        "capabilities": ["camera.scan", "permission.request", "share.show"],
        "links": { "help": { "url": "https://help.example.com/articles/{articleID}", "params": { "articleID": "id" }, "opens": "browser" } }
        """#,
        extra: #""state": { "outcome": { "type": "string", "initial": "" } },"#,
        body: #"""
        { "type": "VStack", "children": [
          { "type": "Button", "props": { "title": { "string": "home.title" } }, "on": { "tap": [
            { "do": "camera.scan", "then": [ { "do": "state.set", "path": "screen.outcome", "value": "scanned" } ],
              "catch": [ { "do": "state.set", "path": "screen.outcome", "value": { "=": "\#(kind)" } } ] } ] } },
          { "type": "Button", "props": { "title": { "string": "home.title" } }, "on": { "tap": [
            { "do": "permission.request", "permission": "camera", "then": [ { "do": "state.set", "path": "screen.outcome", "value": "granted" } ],
              "catch": [ { "do": "state.set", "path": "screen.outcome", "value": { "=": "\#(kind)" } } ] } ] } },
          { "type": "Button", "props": { "title": { "string": "home.title" } }, "on": { "tap": [
            { "do": "share.show", "text": { "string": "home.title" }, "then": [ { "do": "state.set", "path": "screen.outcome", "value": "shared" } ],
              "catch": [ { "do": "state.set", "path": "screen.outcome", "value": { "=": "\#(kind)" } } ] } ] } },
          { "type": "Button", "props": { "title": { "string": "home.title" } }, "on": { "tap": [
            { "do": "share.show", "link": "help", "with": { "articleID": "a-1" } } ] } }
        ] }
        """#
    )

    /// A run of ``systemProject`` with `configure` changing its configuration, its screen and its buttons.
    func systemScreen(configure: (inout RendererConfiguration) -> Void) async throws -> (TestRun, ScreenSession, [ResolvedNode]) {
        let run = try await TestRun.start(Self.systemProject, allowing: ["camera.scan", "permission.request", "share.show"], configure: configure) { registry in
            registry.add(NamusKitLanguage.Capability("camera.scan", effects: [.camera], permission: .camera) { _ in .null })
        }
        let session = try await run.top()
        var buttons: [ResolvedNode] = []
        for index in 0..<4 { buttons.append(try #require(try run.resolve(["children", String(index)], in: session)).0) }
        return (run, session, buttons)
    }

    @Test func aCapabilityNeedingAPermissionAsksFromAPersonsActionAndRunsOnceGranted() async throws {
        let permissions = ScriptedPermissions(granted: [], answers: [.camera: true])
        let (run, session, buttons) = try await systemScreen { $0.permissions = permissions }
        await run.run("tap", on: buttons[0], in: session)
        #expect(session.store.value(of: "outcome") == .string("scanned"))
        #expect(permissions.asked == [.camera])
    }

    @Test func aDeclinedPermissionRefusesTheCapabilityWithItsOwnKind() async throws {
        let permissions = ScriptedPermissions(granted: [], answers: [.camera: false])
        let (run, session, buttons) = try await systemScreen { $0.permissions = permissions }
        await run.run("tap", on: buttons[0], in: session)
        #expect(session.store.value(of: "outcome") == .string("permissionDenied"))
        #expect(run.entries("renderer.actions").contains { $0.level == .warning && $0.message == "Refused camera.scan: permissionDenied" })
    }

    @Test func aPermissionIsNeverAskedForWithoutAPersonsAction() async throws {
        let permissions = ScriptedPermissions(granted: [], answers: [.camera: true])
        let (run, session, buttons) = try await systemScreen { $0.permissions = permissions }
        await run.run("tap", on: buttons[0], in: session, isUserAction: false)
        #expect(permissions.asked.isEmpty)
        #expect(session.store.value(of: "outcome") == .string("refused"))
    }

    @Test func aPermissionRequestSucceedsOnceGrantedAndIsUnavailableWithNoRequester() async throws {
        let permissions = ScriptedPermissions(granted: [.camera], answers: [:])
        let (granted, grantedSession, grantedButtons) = try await systemScreen { $0.permissions = permissions }
        await granted.run("tap", on: grantedButtons[1], in: grantedSession)
        #expect(grantedSession.store.value(of: "outcome") == .string("granted"))
        #expect(permissions.asked.isEmpty)

        let (none, noneSession, noneButtons) = try await systemScreen { _ in }
        await none.run("tap", on: noneButtons[1], in: noneSession)
        #expect(noneSession.store.value(of: "outcome") == .string("refused"))
        #expect(none.entries("renderer.actions").contains { $0.message == "Refused permission.request: unavailable" })
    }

    @Test func sharingOffersTheWordsOrTheLinkToTheShareSheet() async throws {
        let sharing = ScriptedSharing(shares: true)
        let (run, session, buttons) = try await systemScreen { $0.sharing = sharing }
        await run.run("tap", on: buttons[2], in: session)
        await run.run("tap", on: buttons[3], in: session)
        #expect(session.store.value(of: "outcome") == .string("shared"))
        #expect(sharing.shared == [.text("Home"), .link(try #require(URL(string: "https://help.example.com/articles/a-1")))])
    }

    @Test func aShareSheetThePersonClosesIsCancelled() async throws {
        let (run, session, buttons) = try await systemScreen { $0.sharing = ScriptedSharing(shares: false) }
        await run.run("tap", on: buttons[2], in: session)
        #expect(session.store.value(of: "outcome") == .string("cancelled"))
    }

    // MARK: The network

    /// `env.isOnline` is unknown until the network is reported, then follows it; work that fails while offline
    /// fails as `offline`.
    @Test func theNetworksStateIsUnknownUntilReportedThenFollowed() async throws {
        let unknown = try await TestRun.start(RunBudgetTests.project)
        #expect(unknown.runtime.environment.isOnline == nil)
        #expect(unknown.runtime.environment.record(of: ["isOnline"]) == .record([:]))

        let network = ScriptedNetworkMonitor(path: NetworkPath(interface: nil))
        let run = try await TestRun.start(RunBudgetTests.project) { $0.network = network }
        await run.until { run.runtime.environment.isOnline == false }
        #expect(run.runtime.runner.failure() == .offline)
        network.setPath(NetworkPath(interface: .wifi))
        await run.until { run.runtime.environment.isOnline == true }
        #expect(run.runtime.runner.failure() == .failed)
        #expect(run.entries("renderer").contains { $0.level == .notice && $0.message == "The device is online" })
    }
}

enum BuiltInFailure: Error {
    case notDrawn
}

/// A backend client a test scripts: it records each request and answers with the body given for its endpoint, or
/// holds the requests to the endpoints it's told to hold open, ignoring cancellation, as a backend that never answers
/// does.
final class ScriptedBackends: BackendClient, Sendable {
    struct Unanswered: Error {}

    private struct State {
        var requests: [BackendRequest] = []
        var waiters: [(endpoint: QualifiedName, count: Int, continuation: CheckedContinuation<Void, Never>)] = []
        var held: [CheckedContinuation<Void, Never>] = []
    }

    private let answers: [QualifiedName: Data]
    private let holding: Set<QualifiedName>
    private let state = Mutex(State())

    init(answers: [QualifiedName: Data], holding: Set<QualifiedName> = []) {
        self.answers = answers
        self.holding = holding
    }

    var requests: [BackendRequest] { state.withLock { $0.requests } }

    func send(_ request: BackendRequest) async throws -> Data {
        let ready = state.withLock { state -> [CheckedContinuation<Void, Never>] in
            state.requests.append(request)
            let count = state.requests.count { $0.endpoint == request.endpoint }
            let isReady = { (waiter: (endpoint: QualifiedName, count: Int, continuation: CheckedContinuation<Void, Never>)) in
                waiter.endpoint == request.endpoint && waiter.count <= count
            }
            let ready = state.waiters.filter(isReady).map(\.continuation)
            state.waiters.removeAll(where: isReady)
            return ready
        }
        for waiter in ready { waiter.resume() }
        if holding.contains(request.endpoint) {
            // Doesn't answer until released, and ignores cancellation, so only the renderer's deadline ends the wait.
            await withCheckedContinuation { continuation in
                state.withLock { $0.held.append(continuation) }
            }
        }
        guard let answer = answers[request.endpoint] else { throw Unanswered() }
        return answer
    }

    /// Lets every held request end, unanswered.
    func release() {
        let held = state.withLock { state in
            defer { state.held.removeAll() }
            return state.held
        }
        for continuation in held { continuation.resume() }
    }

    /// Returns once `count` requests have been sent to `endpoint`.
    func waitForRequests(to endpoint: QualifiedName, count: Int) async {
        await withCheckedContinuation { continuation in
            let ready = state.withLock { state -> Bool in
                guard state.requests.count(where: { $0.endpoint == endpoint }) < count else { return true }
                state.waiters.append((endpoint, count, continuation))
                return false
            }
            if ready { continuation.resume() }
        }
    }
}

/// Permissions a test scripts: those granted already, and the answer the person gives when asked for each.
final class ScriptedPermissions: PermissionRequester, Sendable {
    private let granted: Mutex<Set<SystemPermission>>
    private let answers: [SystemPermission: Bool]
    private let askedFor = Mutex<[SystemPermission]>([])

    init(granted: Set<SystemPermission>, answers: [SystemPermission: Bool]) {
        self.granted = Mutex(granted)
        self.answers = answers
    }

    /// The permissions the person was asked for, in order.
    var asked: [SystemPermission] { askedFor.withLock { $0 } }

    func isGranted(_ permission: SystemPermission) async -> Bool {
        granted.withLock { $0.contains(permission) }
    }

    func request(_ permission: SystemPermission) async -> Bool {
        askedFor.withLock { $0.append(permission) }
        let answer = answers[permission] ?? false
        if answer { _ = granted.withLock { $0.insert(permission) } }
        return answer
    }
}

/// A share sheet a test scripts: it records what it was offered, and whether the person shares.
@MainActor
final class ScriptedSharing: SharePresenter {
    private let shares: Bool
    private(set) var shared: [SharedContent] = []

    init(shares: Bool) {
        self.shares = shares
    }

    func share(_ content: SharedContent) async -> Bool {
        shared.append(content)
        return shares
    }
}
