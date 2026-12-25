import Foundation
import NamusKitCore
import NamusKitCoreTesting
import NamusKitWire
import Synchronization
import Testing
@testable import NamusKitNotifications

/// Leaving the push relay in a data wipe, with a scripted relay on a stub server: the request that no pass made before
/// it counts, the lines released after it, and a wipe that stays pending until the relay has taken them.
@Suite("Push pass withdrawal", .timeLimit(.minutes(1)))
struct PushPassWithdrawTests {
    static let calls = PushClasses(rawValue: 1 << 0)
    /// How long the relay is asked to keep a line, by default.
    static let lineLife: Int64 = 399 * 86_400

    /// A wipe of a book's steps and an erase step after them, which notes each time it runs. Its clock is its own and
    /// never moves, so the withdraw step's time limit never ends a test that doesn't move it.
    struct Wipe {
        let wipe: DataWipe
        let clock = ManualClock()
        let erased = WipeCount()

        /// - Parameters:
        ///   - book: The book whose steps run; the fixture's by default, or the book of a later launch.
        ///   - journal: Where the wipe notes what hasn't finished: one an earlier launch's wipe noted in, to resume it.
        ///   - others: More steps, run before the book's in their phase.
        init(
            _ fixture: PushPassBookFixture,
            book: PushPassBook? = nil,
            journal: InMemoryKeyValueStore = InMemoryKeyValueStore(),
            alongside others: [DataWipe.Step] = []
        ) {
            let erased = erased
            var steps = others
            steps += PushPassWithdrawTests.steps(of: book ?? fixture.book)
            steps.append(DataWipe.Step("erase") { erased.value.withLock { $0 += 1 } })
            wipe = DataWipe(steps: steps, journal: journal, clock: clock)
        }

        /// How many times the erase step ran.
        var erasedCount: Int {
            erased.value.withLock { $0 }
        }
    }

    /// The steps `book` adds to a data wipe.
    static func steps(of book: PushPassBook) -> [DataWipe.Step] {
        var registry = Registry()
        book.register(into: &registry)
        return registry.entries(of: DataWipe.Step.self)
    }

    /// Runs `work` while moving the book's clock on by the request spacing each time a request waits for it, `count`
    /// times.
    func spacing<Result: Sendable>(
        _ fixture: PushPassBookFixture,
        times count: Int,
        _ work: @escaping @Sendable () async -> Result
    ) async -> Result {
        let task = Task { await work() }
        for sleeps in 0..<count {
            await fixture.clock.waitForStartedSleeps(count: sleeps + 1)
            fixture.clock.advance(by: .seconds(5))
        }
        return await task.value
    }

    /// `count` audiences, each given a pass on `fixture` now.
    func audiences(_ count: Int, on fixture: PushPassBookFixture) async throws -> [PassAudience] {
        var audiences: [PassAudience] = []
        for _ in 0..<count {
            let audience = PassAudience()
            _ = try await fixture.book.pass(for: audience, classes: Self.calls)
            audiences.append(audience)
        }
        return audiences
    }

    /// Each entry of `request` without its key, by the audience it names.
    func entries(
        of request: ScriptedPushRelay.Received,
        on fixture: PushPassBookFixture,
        for audiences: [PassAudience]
    ) async throws -> [PassAudience: [String: JSONValue]] {
        let installKey = try await fixture.installKey()
        var found: [PassAudience: [String: JSONValue]] = [:]
        for entry in PushPassBookFixture.entries(of: request) {
            let audience = audiences.first {
                entry["k"] == .string(PushPassBookFixture.entryKey(installKey: installKey, audience: $0))
            }
            guard let audience else {
                Issue.record("An entry names no audience the test knows")
                continue
            }
            found[audience] = entry.filter { $0.key != "k" }
        }
        return found
    }

    /// Whether `failure` is the withdraw step's, with `error`.
    func isWithdrawal(_ failure: DataWipe.Failure?, failingWith error: NotificationError) -> Bool {
        failure?.phase == .withdraw && failure?.stepID == "push-passes:notifications.push-passes"
            && (failure?.error as? NotificationError) == error
    }

    // MARK: The steps

    @Test func theBookWithdrawsWithinATimeLimitThenErasesWhatItSaved() {
        let steps = Self.steps(of: PushPassBookFixture().book)

        #expect(steps.map(\.id) == [
            "push-passes:notifications.push-passes",
            "push-passes.erase:notifications.push-passes"
        ])
        #expect(steps.map(\.phase) == [.withdraw, .erase])
        #expect(steps.map(\.timeLimit) == [.seconds(30), nil])
    }

    @Test func aWipeAsksTheRelayToTakeNoPassMadeBeforeIt() async throws {
        let fixture = PushPassBookFixture()
        await fixture.giveTokens()
        _ = try await audiences(1, on: fixture)
        fixture.advance(days: 2)
        let wipe = Wipe(fixture)

        let report = await wipe.wipe.run()

        #expect(report.isComplete)
        #expect(wipe.erasedCount == 1)
        let request = try #require(fixture.lineRequests.first)
        #expect(fixture.lineRequests.count == 1)
        #expect(request.fields["not_before"] == .number(Double(try #require(request.timestamp))))
        #expect(PushPassBookFixture.entries(of: request).isEmpty)
        let installKey = try await fixture.installKey()
        #expect(try PushPassBookFixture.isSignedAsTheFormatSays(request, by: installKey, under: fixture.labels.lines))
    }

    @Test func thenEveryLineIsReleased() async throws {
        let fixture = PushPassBookFixture()
        await fixture.giveTokens()
        let people = try await audiences(2, on: fixture)
        let (revoked, blocked) = (people[0], people[1])
        await fixture.book.revoke(revoked)
        fixture.clock.advance(by: .seconds(5))
        await fixture.book.setBlocked([blocked])
        fixture.advance(days: 2)
        let wipe = Wipe(fixture)

        let report = await spacing(fixture, times: 1) { await wipe.wipe.run() }

        #expect(report.isComplete)
        let requests = fixture.lineRequests.dropFirst(2)
        #expect(requests.count == 2)
        #expect(requests.first?.fields["not_before"] != nil)
        let released = try #require(requests.last)
        let lifting: [String: JSONValue] = ["deny": false, "quiet_until": 0, "until": 0]
        #expect(try await entries(of: released, on: fixture, for: people) == [revoked: lifting, blocked: lifting])
    }

    @Test func aPassDatedAtTheTimeTheRelayTookIsDeniedRatherThanReleased() async throws {
        let fixture = PushPassBookFixture()
        await fixture.giveTokens()
        let earlier = try await audiences(1, on: fixture)
        await fixture.book.revoke(earlier[0])
        fixture.advance(days: 2)
        let recent = try await audiences(1, on: fixture)
        let wipe = Wipe(fixture)

        let report = await spacing(fixture, times: 1) { await wipe.wipe.run() }

        #expect(report.isComplete)
        let denied = try #require(fixture.lineRequests.last)
        let until = try #require(denied.timestamp) + Self.lineLife
        let entries = try await entries(of: denied, on: fixture, for: earlier + recent)
        #expect(entries == [
            earlier[0]: ["deny": false, "quiet_until": 0, "until": 0],
            recent[0]: ["deny": true, "quiet_until": 0, "until": .number(Double(until))]
        ])
    }

    @Test func afterTheWithdrawalNothingGoesToTheRelayAgain() async throws {
        let fixture = PushPassBookFixture()
        await fixture.giveTokens()
        let people = try await audiences(1, on: fixture)
        await fixture.book.revoke(people[0])
        fixture.advance(days: 2)
        _ = await spacing(fixture, times: 1) { await Wipe(fixture).wipe.run() }
        let sent = fixture.relay.received.count

        fixture.advance(days: 340)
        _ = await fixture.book.renewDue()

        #expect(fixture.relay.received.count == sent)
    }

    @Test func aBookThatNeverMadeAPassHasNothingToWithdraw() async {
        let fixture = PushPassBookFixture()
        await fixture.book.revoke(PassAudience())
        let wipe = Wipe(fixture)

        let report = await wipe.wipe.run()

        #expect(report.isComplete)
        #expect(fixture.relay.received.isEmpty)
    }

    // MARK: A wipe that waits

    @Test func underMustSucceedARelayOutOfReachLeavesTheWipePendingAndErasesNothing() async throws {
        let fixture = PushPassBookFixture(replies: [.response(.failure(.cannotConnectToHost))])
        await fixture.giveTokens()
        _ = try await audiences(1, on: fixture)
        let wipe = Wipe(fixture)

        let report = await wipe.wipe.run()

        #expect(isWithdrawal(report.failures.first, failingWith: .withdrawalUnfinished))
        #expect(report.failures.count == 1)
        #expect(wipe.wipe.isPending)
        #expect(wipe.erasedCount == 0)
    }

    @Test func aResumedWipeFinishesTheWithdrawalAndThenErases() async throws {
        let fixture = PushPassBookFixture(replies: [.response(.failure(.cannotConnectToHost))])
        await fixture.giveTokens()
        _ = try await audiences(1, on: fixture)
        fixture.advance(days: 2)
        let wipe = Wipe(fixture)
        _ = await wipe.wipe.run()
        fixture.clock.advance(by: .seconds(5))

        let report = await wipe.wipe.resume()

        #expect(report.isComplete)
        #expect(wipe.wipe.isPending == false)
        #expect(wipe.erasedCount == 1)
        #expect(fixture.lineRequests.map { $0.fields["not_before"] != nil } == [true, true])
    }

    @Test func noLineIsReleasedWhileTheRelayHasntTakenTheWithdrawal() async throws {
        // The relay takes the withdrawal, then starts afresh as the lines are released, then refuses the withdrawal
        // sent again: the lines it would release wait, as the passes they denied would count again.
        let fixture = PushPassBookFixture(replies: [
            .answer("ok", fields: ["gen": .string("g1")]),
            .answer("ok"),
            .answer("wait", fields: ["after": .number(30), "gen": .string("g2")]),
            .answer("bad")
        ])
        await fixture.giveTokens()
        let revoked = try await audiences(1, on: fixture)
        await fixture.book.revoke(revoked[0])
        fixture.advance(days: 2)
        let wipe = Wipe(fixture)
        _ = await spacing(fixture, times: 1) { await wipe.wipe.run() }
        fixture.clock.advance(by: .seconds(30))

        let report = await wipe.wipe.resume()

        #expect(isWithdrawal(report.failures.first, failingWith: .withdrawalUnfinished))
        #expect(fixture.lineRequests.count == 4)
        let lastEntries = try #require(fixture.lineRequests.last).fields["entries"]
        #expect(lastEntries == .array([]))
        #expect(fixture.relay.received.count == 4)
    }

    @Test func aWithdrawalTheRelayRefusesLeavesTheWipePending() async throws {
        let fixture = PushPassBookFixture(replies: [.answer("bad")])
        await fixture.giveTokens()
        _ = try await audiences(1, on: fixture)
        let wipe = Wipe(fixture)

        let report = await wipe.wipe.run()

        #expect(isWithdrawal(report.failures.first, failingWith: .withdrawalUnfinished))
        #expect(wipe.wipe.isPending)
        #expect(wipe.erasedCount == 0)
    }

    @Test func erasingAnywayGoesOnWithoutTheWithdrawal() async throws {
        let fixture = PushPassBookFixture(replies: [.response(.failure(.cannotConnectToHost))])
        await fixture.giveTokens()
        _ = try await audiences(1, on: fixture)
        let wipe = Wipe(fixture)

        let report = await wipe.wipe.run(withdrawing: .skipFailed)

        #expect(report.isComplete)
        #expect(report.skippedWithdrawals == ["push-passes:notifications.push-passes"])
        #expect(wipe.erasedCount == 1)
    }

    @Test func anInstallKeyThatCantBeReadLeavesTheWipePending() async throws {
        let secrets = FaultInjectingSecretStore()
        let fixture = PushPassBookFixture(secrets: secrets)
        await fixture.giveTokens()
        _ = try await audiences(1, on: fixture)
        let book = fixture.nextLaunch()
        secrets.fail(with: CoreError.deviceLocked)
        let wipe = DataWipe(steps: Self.steps(of: book), journal: InMemoryKeyValueStore(), clock: ManualClock())

        let report = await wipe.run()

        #expect(isWithdrawal(report.failures.first, failingWith: .installKeyUnavailable))
        #expect(wipe.isPending)
        #expect(fixture.relay.received.isEmpty)
    }

    @Test func aRelayThatNeverAnswersIsLeftBehindAtTheTimeLimit() async throws {
        let fixture = PushPassBookFixture(replies: [.response(.noAnswer)])
        await fixture.giveTokens()
        _ = try await audiences(1, on: fixture)
        let wipe = Wipe(fixture)

        let running = Task { await wipe.wipe.run() }
        await fixture.relay.stub.waitForRequests(count: 1)
        await wipe.clock.waitForSleepers(count: 1)
        wipe.clock.advance(by: .seconds(30))
        let report = await running.value

        #expect((report.failures.first?.error as? CoreError) == .timedOut)
        #expect(report.failures.first?.phase == .withdraw)
        #expect(wipe.wipe.isPending)
        #expect(wipe.erasedCount == 0)
    }
}

/// Counts the runs of a wipe's erase step.
final class WipeCount: Sendable {
    let value = Mutex(0)
}
