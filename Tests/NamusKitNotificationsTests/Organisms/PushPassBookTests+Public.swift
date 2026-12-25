import Foundation
import NamusKitCore
import Testing
@testable import NamusKitNotifications

// The public pass: the one pass a device publishes for people it doesn't know, bound to a key that a push through it
// proves a write to, carrying the app's ID and the alert token alone, and given back and made again under everyone.

extension PushPassBookTests {
    /// The key the tests bind public passes to: 32 bytes no one uses.
    static let boundKey = Data(repeating: 0xC0, count: 32)
    /// The device's alert token once it changes, in hex as a push registration gives it.
    static let otherAlertToken = String(repeating: "e0", count: 32)

    @Test func aPublicPassCarriesItsBoundKeyTheAppsIDAndTheAlertTokenAlone() async throws {
        let fixture = PushPassBookFixture()
        await fixture.giveTokens()

        let pass = try await fixture.book.pass(for: .everyone, classes: Self.messages, boundTo: Self.boundKey)

        let opened = try fixture.open(pass)
        let installKey = try await fixture.installKey()
        #expect(opened.boundKey == Self.boundKey)
        #expect(opened.appID == Data(ScriptedPushRelay.appID.utf8))
        #expect(opened.voipToken.isEmpty)
        #expect(opened.alertToken == Data(repeating: 0xA0, count: 32))
        #expect(opened.classes == 16)
        #expect(opened.installKey == installKey.rawRepresentation)
        #expect(opened.audience != PassAudience.everyone.bytes)
        #expect(opened.madeAt == fixture.time)
        #expect(pass.classes == Self.messages)
    }

    @Test func thePublicPassIsMadeOnceAndGivenAfterUntilItsBoundToAnotherKey() async throws {
        let fixture = PushPassBookFixture()
        await fixture.giveTokens()
        let otherKey = Data(repeating: 0xD0, count: 32)

        let first = try await fixture.book.pass(for: .everyone, classes: Self.messages, boundTo: Self.boundKey)
        let again = try await fixture.book.pass(for: .everyone, classes: Self.messages, boundTo: Self.boundKey)
        let later = try await fixture.nextLaunch().pass(for: .everyone, classes: Self.messages, boundTo: Self.boundKey)
        let rebound = try await fixture.book.pass(for: .everyone, classes: Self.messages, boundTo: otherKey)

        #expect(again == first)
        #expect(later == first)
        #expect(rebound != first)
        #expect(try fixture.open(rebound).boundKey == otherKey)
        #expect(try fixture.open(rebound).audience == fixture.open(first).audience)
        #expect(fixture.relay.received.isEmpty)
    }

    @Test func aPublicPassNeedsTheAlertTokenAsStrangersNeverRing() async throws {
        let fixture = PushPassBookFixture()
        _ = await fixture.book.tokensChanged(alert: nil, voip: PushPassBookFixture.voipToken)

        await #expect(throws: NotificationError.noPushToken) {
            try await fixture.book.pass(for: .everyone, classes: Self.messages, boundTo: Self.boundKey)
        }
        #expect(try await fixture.book.pass(for: PassAudience(), classes: Self.calls).classes == Self.calls)
    }

    // MARK: Made again

    @Test func thePublicPassMadeAgainComesBackUnderEveryone() async throws {
        let fixture = PushPassBookFixture()
        await fixture.giveTokens()
        let first = try await fixture.book.pass(for: .everyone, classes: Self.messages, boundTo: Self.boundKey)
        fixture.advance(days: 51)

        let renewed = await fixture.book.renewDue()

        let made = try #require(renewed[.everyone])
        #expect(renewed.count == 1)
        #expect(made != first)
        #expect(try fixture.open(made).boundKey == Self.boundKey)
        #expect(try fixture.open(made).audience == fixture.open(first).audience)
        #expect(try await fixture.book.pass(for: .everyone, classes: Self.messages, boundTo: Self.boundKey) == made)
    }

    @Test func aPassThatCantBeMadeAgainHoldsBackNoOther() async throws {
        // Without an alert token the public pass can't be made again, while each person's, which may ring, can.
        let fixture = PushPassBookFixture()
        await fixture.giveTokens()
        var people: [PassAudience] = []
        for _ in 0..<15 {
            let person = PassAudience()
            _ = try await fixture.book.pass(for: person, classes: Self.calls)
            people.append(person)
        }
        _ = try await fixture.book.pass(for: .everyone, classes: Self.messages, boundTo: Self.boundKey)

        let renewed = await fixture.book.tokensChanged(alert: nil, voip: PushPassBookFixture.voipToken)

        #expect(Set(renewed.keys) == Set(people))
        await #expect(throws: NotificationError.noPushToken) {
            try await fixture.book.pass(for: .everyone, classes: Self.messages, boundTo: Self.boundKey)
        }
    }

    @Test func aSavedPublicPassStaysDueWhileTheConfigurationNamesNoAppIDAndHoldsBackNoOther() async throws {
        // An update whose configuration names no app ID, as from an app that stopped publishing without revoking it.
        let fixture = PushPassBookFixture()
        await fixture.giveTokens()
        let person = PassAudience()
        _ = try await fixture.book.pass(for: person, classes: Self.calls)
        let first = try await fixture.book.pass(for: .everyone, classes: Self.messages, boundTo: Self.boundKey)
        fixture.advance(days: 51)
        let unnamed = fixture.nextLaunch(appID: nil)

        let renewed = await unnamed.renewDue()
        let moved = await unnamed.tokensChanged(alert: Self.otherAlertToken, voip: PushPassBookFixture.voipToken)
        let named = await fixture.nextLaunch().renewDue()

        #expect(Set(renewed.keys) == [person])
        #expect(Set(moved.keys) == [person])
        let made = try #require(named[.everyone])
        #expect(named.count == 1)
        #expect(made != first)
        #expect(try fixture.open(made).boundKey == Self.boundKey)
        #expect(try fixture.open(made).appID == Data(ScriptedPushRelay.appID.utf8))
    }

    @Test func aSavedPublicPassIsMadeAgainWhenTheConfigurationNamesTheAppByAnotherID() async throws {
        let fixture = PushPassBookFixture()
        await fixture.giveTokens()
        let person = PassAudience()
        _ = try await fixture.book.pass(for: person, classes: Self.calls)
        let first = try await fixture.book.pass(for: .everyone, classes: Self.messages, boundTo: Self.boundKey)
        let renamed = fixture.nextLaunch(appID: "example-two")

        let renewed = await renamed.renewDue()

        let made = try #require(renewed[.everyone])
        #expect(renewed.count == 1)
        #expect(try fixture.open(made).appID == Data("example-two".utf8))
        #expect(try fixture.open(made).boundKey == Self.boundKey)
        #expect(try fixture.open(made).audience == fixture.open(first).audience)
        #expect(try await renamed.pass(for: .everyone, classes: Self.messages, boundTo: Self.boundKey) == made)
    }

    // MARK: Revoking and blocking

    @Test func revokingEveryoneDeniesThePublicPassEveryHolderHasAndTheNextOneIsNew() async throws {
        let fixture = PushPassBookFixture()
        await fixture.giveTokens()
        let first = try await fixture.book.pass(for: .everyone, classes: Self.messages, boundTo: Self.boundKey)
        let carried = try #require(PassAudience(bytes: fixture.open(first).audience))

        await fixture.book.revoke(.everyone)

        let requests = fixture.lineRequests
        try #require(requests.count == 1)
        let installKey = try await fixture.installKey()
        let entries = PushPassBookFixture.entries(of: requests[0])
        try #require(entries.count == 1)
        #expect(entries[0]["k"] == .string(PushPassBookFixture.entryKey(installKey: installKey, audience: carried)))
        #expect(entries[0]["deny"] == .bool(true))
        let next = try await fixture.book.pass(for: .everyone, classes: Self.messages, boundTo: Self.boundKey)
        #expect(next != first)
        #expect(try fixture.open(next).audience != carried.bytes)
    }

    @Test func revokingEveryoneWithNoPublicPassSendsNothing() async throws {
        let fixture = PushPassBookFixture()
        await fixture.giveTokens()
        _ = try await fixture.book.pass(for: PassAudience(), classes: Self.calls)

        await fixture.book.revoke(.everyone)

        #expect(fixture.relay.received.isEmpty)
    }

    @Test func blocksLeaveThePublicPassOutAsTheRelayCantTellItsHoldersApart() async throws {
        let fixture = PushPassBookFixture()
        await fixture.giveTokens()
        _ = try await fixture.book.pass(for: .everyone, classes: Self.messages, boundTo: Self.boundKey)
        let person = PassAudience()

        await fixture.book.setBlocked([.everyone, person])

        let requests = fixture.lineRequests
        try #require(requests.count == 1)
        let installKey = try await fixture.installKey()
        #expect(PushPassBookFixture.entries(of: requests[0]).map { $0["k"] } == [
            .string(PushPassBookFixture.entryKey(installKey: installKey, audience: person))
        ])
    }

    // MARK: Programmer errors

    #if os(macOS)
    @Test("A public pass bound to a key that isn't 32 bytes stops the process", arguments: [0, 31, 33])
    func aPublicPassBoundToAKeyThatIsnt32BytesStopsTheProcess(byteCount: Int) async {
        await #expect(processExitsWith: .failure) { [byteCount] in
            let fixture = PushPassBookFixture()
            await fixture.giveTokens()
            _ = try? await fixture.book.pass(
                for: .everyone,
                classes: PushPassBookTests.messages,
                boundTo: Data(count: byteCount)
            )
        }
    }

    @Test("A public pass with no key to be bound to stops the process")
    func aPublicPassWithNoKeyToBeBoundToStopsTheProcess() async {
        await #expect(processExitsWith: .failure) {
            let fixture = PushPassBookFixture()
            await fixture.giveTokens()
            _ = try? await fixture.book.pass(for: .everyone, classes: PushPassBookTests.messages)
        }
    }

    @Test("A pass for one person bound to a key stops the process")
    func aPassForOnePersonBoundToAKeyStopsTheProcess() async {
        await #expect(processExitsWith: .failure) {
            let fixture = PushPassBookFixture()
            await fixture.giveTokens()
            _ = try? await fixture.book.pass(
                for: PassAudience(),
                classes: PushPassBookTests.calls,
                boundTo: PushPassBookTests.boundKey
            )
        }
    }
    #endif
}
