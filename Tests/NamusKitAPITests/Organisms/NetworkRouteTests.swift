import Foundation
import NamusKitCoreTesting
import Testing
@testable import NamusKitAPI

@Suite(.timeLimit(.minutes(1)))
struct NetworkRouteTests {
    let request = URLRequest(url: URL(string: "https://api.example.com/v1/items") ?? URL(filePath: "/"))

    // MARK: The direct route

    @Test func theDirectRouteKeepsNothingBetweenRequests() {
        let configuration = DirectRoute().session(for: request).configuration
        #expect(configuration.httpCookieStorage == nil)
        #expect(configuration.httpShouldSetCookies == false)
        #expect(configuration.httpCookieAcceptPolicy == .never)
        #expect(configuration.urlCache == nil)
        #expect(configuration.urlCredentialStorage == nil)
        #expect(configuration.requestCachePolicy == .reloadIgnoringLocalCacheData)
    }

    @Test func theDirectRouteDoesntWaitForANetwork() {
        #expect(DirectRoute().session(for: request).configuration.waitsForConnectivity == false)
    }

    @Test func adjustmentsGoOnTopOfThePrivateDefaults() {
        let route = DirectRoute { configuration in
            configuration.httpAdditionalHeaders = ["User-Agent": "Example/1.0"]
        }
        let configuration = route.session(for: request).configuration
        #expect(configuration.httpAdditionalHeaders?["User-Agent"] as? String == "Example/1.0")
        #expect(configuration.urlCache == nil)
    }

    @Test func theDirectRouteKeepsOneSessionForEveryRequest() {
        let route = DirectRoute()
        #expect(route.session(for: request) === route.session(for: request))
    }

    // MARK: The switch

    @Test func theSwitchIsReadForEveryRequest() async throws {
        let direct = URLSession(configuration: .ephemeral)
        let hidden = URLSession(configuration: .ephemeral)
        let isPrivate = Flag(true)
        let route = SwitchableRoute(direct: FakeRoute(direct), private: FakePrivateRoute(hidden)) {
            isPrivate.value
        }
        #expect(try await route.session(for: request) === hidden)
        isPrivate.set(false)
        #expect(try await route.session(for: request) === direct)
    }

    @Test func whileTheSwitchIsOnNothingGoesDirect() async {
        let direct = FakeRoute(URLSession(configuration: .ephemeral))
        let route = SwitchableRoute(direct: direct, private: FakePrivateRoute(nil)) { true }
        let error = await #expect(throws: APIError.self) {
            try await route.session(for: request)
        }
        #expect(error?.kind == .routeUnavailable)
        #expect(direct.asked.value == 0)
    }

    // MARK: Changes of route

    /// How many changes a switchable route over `isPrivate` signals while `body` runs. The route goes when `body`
    /// returns, which ends its stream of changes, so every change it signalled is counted.
    func changesSignalled(by isPrivate: Flag, _ body: (SwitchableRoute) async throws -> Void) async throws -> Int {
        let changes: AsyncStream<Void>
        do {
            let route = SwitchableRoute(
                direct: FakeRoute(URLSession(configuration: .ephemeral)),
                private: FakePrivateRoute(URLSession(configuration: .ephemeral)),
                isPrivate: { isPrivate.value }
            )
            changes = route.changes()
            try await body(route)
        }
        return await changes.reduce(0) { count, _ in count + 1 }
    }

    @Test func turningTheSwitchOnAfterADirectSessionSignalsAChange() async throws {
        let isPrivate = Flag(false)
        let count = try await changesSignalled(by: isPrivate) { route in
            _ = try await route.session(for: request)
            isPrivate.set(true)
            #expect(await route.apply())
        }
        #expect(count == 1)
    }

    @Test func turningTheSwitchOffAfterAPrivateSessionSignalsAChange() async throws {
        let isPrivate = Flag(true)
        let count = try await changesSignalled(by: isPrivate) { route in
            _ = try await route.session(for: request)
            isPrivate.set(false)
            #expect(await route.apply() == false)
        }
        #expect(count == 1)
    }

    @Test func applyingTheSwitchAsTheSessionsTookItSignalsNothing() async throws {
        let count = try await changesSignalled(by: Flag(false)) { route in
            _ = try await route.session(for: request)
            await route.apply()
            await route.apply()
        }
        #expect(count == 0)
    }

    @Test func applyingTheSwitchBeforeAnySessionSignalsNothing() async throws {
        let isPrivate = Flag(false)
        let count = try await changesSignalled(by: isPrivate) { route in
            await route.apply()
            isPrivate.set(true)
            await route.apply()
        }
        #expect(count == 0)
    }

    @Test func aChangeIsSignalledOnceUntilASessionTakesTheOtherRouteAgain() async throws {
        let isPrivate = Flag(false)
        var changes: AsyncStream<Void>.Iterator
        do {
            let route = SwitchableRoute(
                direct: FakeRoute(URLSession(configuration: .ephemeral)),
                private: FakePrivateRoute(URLSession(configuration: .ephemeral)),
                isPrivate: { isPrivate.value }
            )
            changes = route.changes().makeAsyncIterator()
            _ = try await route.session(for: request)
            isPrivate.set(true)
            await route.apply()
            #expect(await changes.next() != nil)

            await route.apply()
            _ = try await route.session(for: request)
            await route.apply()
        }
        #expect(await changes.next() == nil)
    }

    /// A change the direct or the private route signals of its own reaches whoever follows the switchable route, once
    /// a session took that route.
    @Test(arguments: [false, true])
    func aChangeOfTheRouteASessionTookIsPassedOn(isPrivate: Bool) async throws {
        let changing = SignallingRoute()
        let other = SignallingRoute()
        let route = isPrivate
            ? SwitchableRoute(direct: other, private: changing) { isPrivate }
            : SwitchableRoute(direct: changing, private: other) { isPrivate }
        var changes = route.changes().makeAsyncIterator()
        _ = try await route.session(for: request)

        changing.signalChange()
        #expect(await changes.next() != nil)
    }

    /// A connection that closes just as the switch's change reaches it stops reading while it's handed the change.
    @Test func aReaderCanStopWhileTheSwitchsChangeIsHandedToIt() async throws {
        let isPrivate = Flag(false)
        let route = SwitchableRoute(
            direct: FakeRoute(URLSession(configuration: .ephemeral)),
            private: FakePrivateRoute(URLSession(configuration: .ephemeral)),
            isPrivate: { isPrivate.value }
        )
        _ = try await route.session(for: request)
        isPrivate.set(true)
        #expect(await readerStops(reading: route.changes()) { Task { await route.apply() } })
    }

    @Test func aReaderCanStopWhileARoutesOwnChangeIsHandedToIt() async throws {
        let direct = SignallingRoute()
        let route = SwitchableRoute(direct: direct, private: SignallingRoute()) { false }
        _ = try await route.session(for: request)
        #expect(await readerStops(reading: route.changes()) { direct.signalChange() })
        withExtendedLifetime(route) {}
    }

    @Test func aSessionWhoseSwitchWasReadBeforeAnApplyReadsItAgain() async throws {
        let direct = URLSession(configuration: .ephemeral)
        let hidden = URLSession(configuration: .ephemeral)
        let isPrivate = Flag(false)
        let reads = Recorder<Bool>()
        let slowFirstRead = Gate()
        let route = SwitchableRoute(direct: FakeRoute(direct), private: FakePrivateRoute(hidden)) {
            let value = isPrivate.value
            reads.append(value)
            if reads.all.count == 1 {
                try? await slowFirstRead.wait()
            }
            return value
        }
        let session = Task { try await route.session(for: request) }
        await reads.waitForCount(1)
        isPrivate.set(true)
        await route.apply()
        slowFirstRead.open()

        #expect(try await session.value === hidden)
        #expect(reads.all == [false, true, true])
    }
}

struct RedirectGuardTests {
    /// Fields that say who asks, or that only the original server should see.
    static let identifyingFields = [
        "Authorization": "Bearer secret",
        "Proxy-Authorization": "Basic proxy",
        "Cookie": "session=1",
        "X-Api-Key": "key-456",
        "X-Signature": "sig-123",
        "X-Trace": "1"
    ]

    /// Fields that describe the content asked for.
    static let contentFields = [
        "Accept": "application/json",
        "Accept-Language": "en",
        "Content-Type": "application/json",
        "User-Agent": "Example/1.0",
        "Range": "bytes=0-99",
        "If-None-Match": "\"v1\""
    ]

    /// Follows a redirect from `source` to `target` with a request carrying both kinds of fields.
    func redirect(from source: String, to target: String) throws -> URLRequest? {
        var request = URLRequest(url: try #require(URL(string: target)))
        for (field, value) in Self.identifyingFields.merging(Self.contentFields, uniquingKeysWith: { $1 }) {
            request.setValue(value, forHTTPHeaderField: field)
        }
        return RedirectGuard.redirect(request, from: URL(string: source))
    }

    @Test func aRedirectWithinTheOriginKeepsEveryField() throws {
        let target = "https://API.example.com:443/v1/b"
        let followed = try #require(try redirect(from: "https://api.example.com/v1/a", to: target))
        for (field, value) in Self.identifyingFields.merging(Self.contentFields, uniquingKeysWith: { $1 }) {
            #expect(followed.value(forHTTPHeaderField: field) == value)
        }
    }

    @Test(arguments: ["https://cdn.example.com/file", "https://api.example.com:8443/v1/b", "https://other.example/x"])
    func aRedirectToAnotherOriginKeepsOnlyTheFieldsThatDescribeTheContent(target: String) throws {
        let followed = try #require(try redirect(from: "https://api.example.com/v1/a", to: target))
        #expect(followed.url?.absoluteString == target)
        for field in Self.identifyingFields.keys {
            #expect(followed.value(forHTTPHeaderField: field) == nil, "\(field) went to another origin")
        }
        for (field, value) in Self.contentFields {
            #expect(followed.value(forHTTPHeaderField: field) == value)
        }
    }

    @Test func aRedirectThatWouldTakeTheBodyToAnotherOriginIsntFollowed() throws {
        let source = URL(string: "https://api.example.com/v1/token")
        var withBody = URLRequest(url: try #require(URL(string: "https://elsewhere.example/token")))
        withBody.httpMethod = "POST"
        withBody.httpBody = Data("refresh_token=s3cr3t".utf8)
        #expect(RedirectGuard.redirect(withBody, from: source) == nil)

        var withStream = withBody
        withStream.httpBody = nil
        withStream.httpBodyStream = InputStream(data: Data("refresh_token=s3cr3t".utf8))
        #expect(RedirectGuard.redirect(withStream, from: source) == nil)
    }

    @Test func aRedirectWithinTheOriginKeepsTheBody() throws {
        var request = URLRequest(url: try #require(URL(string: "https://api.example.com/v2/token")))
        request.httpMethod = "POST"
        request.httpBody = Data("refresh_token=s3cr3t".utf8)
        let source = URL(string: "https://api.example.com/v1/token")
        let followed = try #require(RedirectGuard.redirect(request, from: source))
        #expect(followed.httpBody == request.httpBody)
    }

    @Test func aRedirectFromHTTPSToHTTPIsntFollowed() throws {
        #expect(try redirect(from: "https://api.example.com/a", to: "http://api.example.com/a") == nil)
    }

    @Test func anUpgradeToHTTPSIsFollowedAsAnotherOrigin() throws {
        let followed = try #require(try redirect(from: "http://api.example.com/a", to: "https://api.example.com/a"))
        #expect(followed.value(forHTTPHeaderField: "Authorization") == nil)
        #expect(followed.value(forHTTPHeaderField: "Accept") == "application/json")
    }

    @Test func theSessionsDelegateAsksTheGuard() async throws {
        let session = URLSession(configuration: .ephemeral)
        defer { session.invalidateAndCancel() }
        let source = try #require(URL(string: "https://api.example.com/a"))
        let task = session.dataTask(with: source)
        let response = try #require(HTTPURLResponse(
            url: source,
            statusCode: 302,
            httpVersion: "HTTP/1.1",
            headerFields: ["Location": "http://api.example.com/a"]
        ))
        let downgrade = URLRequest(url: try #require(URL(string: "http://api.example.com/a")))
        let followed = await RedirectGuard().urlSession(
            session,
            task: task,
            willPerformHTTPRedirection: response,
            newRequest: downgrade
        )
        #expect(followed == nil)
    }
}
