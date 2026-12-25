import Foundation
import NamusKitCore
import NamusKitListings
import NamusKitListingsNostr
import NamusKitNostr
import NamusKitPlaces
import NamusKitPlacesNostr
import NamusKitTesting
import Synchronization
import Testing

/// Saved searches' alerts while the app is closed, kept on a stub matcher: which searches are watched, what each watch
/// holds, when it's renewed or tried again, what a relaunch remembers, and what a data wipe withdraws.
///
/// The registrar answers on an immediate clock, so the client's own retries take no time; the alerts' own timer runs
/// on a manual clock the tests move, whose date is the date the alerts and the registrar go by.
@Suite(.timeLimit(.minutes(1)))
struct SavedSearchRelayAlertsTests {
    /// The watches' key: a test key, which protects nothing.
    static let watchKey = PrivateKey(testSeed: "watches")
    /// The sealed push pass the app gives for every watch: bytes whose base64 holds a `+` and a `/`.
    static let pass = Data([0xFB, 0xFF, 0x00, 0x01])
    /// 15 January 2027, 08:00 UTC, in whole seconds since 1970: when each test starts.
    static let start = Int(Samples.now.timeIntervalSince1970)
    /// A day, in seconds.
    static let day = 86_400

    let clock = ManualClock(startDate: Samples.now)
    let matcher = Matcher()
    let store = InMemoryKeyValueStore()

    /// Alerts kept on the stub matcher, in `store`, the test's by default.
    func alerts(
        policy: SavedSearchRelayAlerts.Policy = .standard,
        store: (any KeyValueStore)? = nil,
        log: Log = .disabled,
        pushPass: @escaping @Sendable (SavedSearch.ID) async throws -> Data = { _ in SavedSearchRelayAlertsTests.pass }
    ) -> SavedSearchRelayAlerts {
        let clock = clock
        return SavedSearchRelayAlerts(
            registrar: AreaWatchRegistrar(
                endpoint: matcher.server.baseURL.appending(path: "watch/v1/"),
                signer: FakeSigner(Self.watchKey),
                route: matcher.server.makeRoute(),
                timeout: nil,
                clock: ImmediateClock(),
                now: { clock.date },
                log: log
            ),
            indexing: ListingIndexing(currencyCode: "EUR"),
            store: store ?? self.store,
            policy: policy,
            clock: clock,
            now: { clock.date },
            log: log,
            pushPass: pushPass
        )
    }

    /// A saved search of bicycles in the cell "u281z", whose alerts come as listings do.
    static func search(
        _ id: String,
        alerts: SavedSearch.Alerts = .asTheyCome,
        price: ListingQuery.Bounds? = nil,
        area: ListingQuery.Area? = .region("u281z")
    ) -> SavedSearch {
        SavedSearch(
            id: .sample(id),
            name: "Bicycles near the square",
            query: ListingQuery(categoryID: Samples.bicycles, price: price, area: area),
            alerts: alerts,
            creationDate: Samples.now
        )
    }

    /// The matcher's requests from the `from`th on, each as its method and path.
    func requests(from first: Int = 0) -> [String] {
        matcher.server.requests.dropFirst(first).map { "\($0.method.rawValue) \($0.url.path())" }
    }

    // MARK: Which searches are watched

    @Test func registersEachSavedSearchThatAlerts() async throws {
        await alerts().sync([Self.search("bikes"), Self.search("quiet", alerts: .off)])

        #expect(requests() == ["PUT /watch/v1/bikes"])
    }

    @Test("A search removed, or whose alerts are turned off, is unregistered; one that stays is left as it is")
    func unregistersASearchRemovedOrTurnedOff() async throws {
        let alerts = alerts()
        await alerts.sync([Self.search("kept"), Self.search("removed"), Self.search("turned-off")])

        await alerts.sync([Self.search("kept"), Self.search("turned-off", alerts: .off)])

        #expect(requests(from: 3) == ["DELETE /watch/v1/removed", "DELETE /watch/v1/turned-off"])
    }

    @Test("A search the matcher can't watch, as one of everywhere or of a region the app doesn't know, isn't sent")
    func aSearchOfEverywhereIsntWatched() async throws {
        await alerts().sync([
            Self.search("everywhere", area: nil),
            Self.search("unknown-region", area: .region("not a cell"))
        ])

        #expect(requests() == [])
    }

    // MARK: What a watch holds

    /// The body of the matcher's `index`th request, as text.
    func body(_ index: Int = 0) throws -> String {
        let request = try #require(matcher.server.requests.dropFirst(index).first)
        return try #require(String(bytes: request.body, encoding: .utf8))
    }

    @Test("A watch holds the area's cells, the category, the price's bands, the frequency, the kind and the app's pass")
    func theWatchOfASearchWithAPrice() async throws {
        await alerts().sync([Self.search("bikes", price: .init(lower: 100, upper: 600))])

        // Worked out by hand: the region's one cell; the category as its topic; the standard bands 100 to 600 euros
        // reach, from 100, 200 and 500; 15 minutes between alerts; kind 30402; the pass in base64; and 30 days on from
        // 15 January 2027, 08:00 UTC.
        #expect(try body() == """
            {"cells":["u281z"],"expires":1802592000,"kinds":[30402],"labelNamespace":"ugc",\
            "labels":["price:EUR:100","price:EUR:200","price:EUR:500"],"pass":"+/8AAQ==","quietPeriodSeconds":900,\
            "topics":["bicycles"]}
            """)
    }

    @Test("A search with no price is watched at every price: its watch has no labels")
    func theWatchOfASearchWithoutAPrice() async throws {
        await alerts().sync([Self.search("bikes")])

        #expect(try body() == """
            {"cells":["u281z"],"expires":1802592000,"kinds":[30402],"labelNamespace":"ugc","labels":[],\
            "pass":"+/8AAQ==","quietPeriodSeconds":900,"topics":["bicycles"]}
            """)
    }

    @Test(
        "How often a search alerts is the least time between two of its watch's alerts, as the schedule says",
        arguments: [(SavedSearch.Alerts.asTheyCome, 300), (.daily, 86_400), (.weekly, 604_800)]
    )
    func theFrequencyIsTheSchedules(_ frequency: SavedSearch.Alerts, seconds: Int) async throws {
        let policy = SavedSearchRelayAlerts.Policy(schedule: SavedSearchSchedule(quietPeriod: .seconds(300)))

        await alerts(policy: policy).sync([Self.search("bikes", alerts: frequency)])

        #expect(try body().contains("\"quietPeriodSeconds\":\(seconds),"))
    }

    @Test("A search around a point is watched from the cell its point is in at the snapping length, and no finer")
    func aPointIsWatchedFromItsCellAtTheSnappingLength() async throws {
        let square = Samples.square
        let centre = try #require(Geohash(rawValue: "u281z")).center
        let nextCell = try #require(Geohash(rawValue: "u281y")).center

        await alerts(policy: SavedSearchRelayAlerts.Policy(snappingLength: 5)).sync([
            Self.search("square", area: .around(square, radius: .kilometers(2))),
            Self.search("centre", area: .around(centre, radius: .kilometers(2))),
            Self.search("next-cell", area: .around(nextCell, radius: .kilometers(2)))
        ])

        // The square and the centre are in one cell of 5, "u281z", so the matcher can't tell them apart; the centre of
        // the cell beside it is watched with other cells.
        let bodies = try (0..<3).map(body)
        #expect(bodies[0] == bodies[1])
        #expect(bodies[0] != bodies[2])
    }

    @Test("Each watch carries the pass the app gives for its search")
    func eachWatchCarriesItsSearchsPass() async throws {
        await alerts { id in Data(id.rawValue.utf8) }.sync([Self.search("bikes")])

        #expect(try body().contains("\"pass\":\"\(Data("bikes".utf8).base64EncodedString())\""))
    }

    #if os(macOS)
    @Test("A lifetime past the matcher's 30 days stops the process")
    func aLifetimePastThirtyDaysTraps() async {
        await #expect(processExitsWith: .failure) {
            _ = SavedSearchRelayAlerts.Policy(lifetime: .seconds(30 * 86_400 + 1))
        }
    }
    #endif
}

// MARK: - The stub matcher

extension SavedSearchRelayAlertsTests {
    /// A stub matcher: it answers each request 204 while it's up and 503 while it's down, unless a test queues another
    /// answer.
    final class Matcher: Sendable {
        let server: StubServer
        private let state: State

        init() {
            let state = State()
            self.state = state
            server = StubServer { _ in state.isDown.withLock { $0 } ? .status(503) : .status(204) }
        }

        /// Takes the matcher down, so it answers 503, or brings it back up.
        func setDown(_ down: Bool) {
            state.isDown.withLock { $0 = down }
        }

        /// Whether the matcher is down, which its answers read.
        private final class State: Sendable {
            let isDown = Mutex(false)
        }
    }
}
