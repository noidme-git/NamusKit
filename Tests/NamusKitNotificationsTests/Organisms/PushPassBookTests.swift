import Foundation
import NamusKitCore
import NamusKitCoreTesting
import NamusKitIdentity
import NamusKitWire
import Testing
@testable import NamusKitNotifications

/// The pass book's passes and lines against a scripted relay: a pass made once for each audience and given after, what
/// the relay's side finds inside it, and the signed line that revokes it, sent in requests spaced on the book's clock.
@Suite("Push pass book", .timeLimit(.minutes(1)))
struct PushPassBookTests {
    static let calls = PushClasses(rawValue: 1)
    static let messages = PushClasses(rawValue: 16)
    static let day = PushPassBookFixture.day

    // MARK: Passes

    @Test func aPassIsMadeOnceForEachAudienceAndTheSameOneGivenAfter() async throws {
        let fixture = PushPassBookFixture()
        await fixture.giveTokens()
        let audience = PassAudience()

        let first = try await fixture.book.pass(for: audience, classes: [Self.calls, Self.messages])
        fixture.advance(days: 1)
        let again = try await fixture.book.pass(for: audience, classes: [Self.calls, Self.messages])
        let another = try await fixture.book.pass(for: PassAudience(), classes: [Self.calls, Self.messages])

        #expect(again == first)
        #expect(another.sealed != first.sealed)
        #expect(fixture.relay.received.isEmpty)
    }

    @Test func aPassCarriesItsAudienceTheTokensItsClassesAndTheInstallKey() async throws {
        let fixture = PushPassBookFixture()
        await fixture.giveTokens()
        let audience = PassAudience()

        let pass = try await fixture.book.pass(for: audience, classes: [Self.calls, Self.messages])

        let opened = try fixture.open(pass)
        let installKey = try await fixture.installKey()
        #expect(opened.keyID == 1)
        #expect(opened.classes == 17)
        #expect(opened.audience == audience.bytes)
        #expect(opened.alertToken == Data(repeating: 0xA0, count: 32))
        #expect(opened.voipToken == Data(repeating: 0xB0, count: 32))
        #expect(opened.installKey == installKey.rawRepresentation)
        #expect(opened.madeAt == fixture.time)
        #expect(opened.softEnd == fixture.time + 90 * Self.day)
        #expect(pass.classes == [Self.calls, Self.messages])
        #expect(pass.softEndDate == Date(timeIntervalSince1970: TimeInterval(fixture.time + 90 * Self.day)))
    }

    @Test func aLaterLaunchGivesThePassMadeBefore() async throws {
        let fixture = PushPassBookFixture()
        await fixture.giveTokens()
        let audience = PassAudience()
        let pass = try await fixture.book.pass(for: audience, classes: [Self.calls])

        let later = try await fixture.nextLaunch().pass(for: audience, classes: [Self.calls])

        #expect(later == pass)
    }

    @Test func aPassForOtherClassesIsMadeAgain() async throws {
        let fixture = PushPassBookFixture()
        await fixture.giveTokens()
        let audience = PassAudience()
        let calls = try await fixture.book.pass(for: audience, classes: [Self.calls])

        let both = try await fixture.book.pass(for: audience, classes: [Self.calls, Self.messages])

        let again = try await fixture.book.pass(for: audience, classes: [Self.calls, Self.messages])
        #expect(both != calls)
        #expect(try fixture.open(both).classes == 17)
        #expect(again == both)
    }

    @Test func aPassNeedsADeviceTokenItCanCarry() async throws {
        let fixture = PushPassBookFixture()
        let audience = PassAudience()

        await #expect(throws: NotificationError.noPushToken) {
            try await fixture.book.pass(for: audience, classes: [Self.calls])
        }
        _ = await fixture.book.tokensChanged(alert: String(repeating: "a0", count: 97), voip: "not hex")
        await #expect(throws: NotificationError.noPushToken) {
            try await fixture.book.pass(for: audience, classes: [Self.calls])
        }
        _ = await fixture.book.tokensChanged(
            alert: String(repeating: "a0", count: 97),
            voip: PushPassBookFixture.voipToken
        )
        let pass = try await fixture.book.pass(for: audience, classes: [Self.calls])
        let opened = try fixture.open(pass)
        #expect(opened.alertToken.isEmpty)
        #expect(opened.voipToken == Data(repeating: 0xB0, count: 32))
    }

    @Test func aPassNeedsTheInstallKey() async throws {
        struct Locked: Error {}
        let secrets = FaultInjectingSecretStore()
        secrets.fail(with: Locked())
        let fixture = PushPassBookFixture(secrets: secrets)
        await fixture.giveTokens()
        let audience = PassAudience()

        await #expect(throws: NotificationError.installKeyUnavailable) {
            try await fixture.book.pass(for: audience, classes: [Self.calls])
        }
        #expect(secrets.callCount(of: .save) == 0)

        secrets.stopFailing()
        let pass = try await fixture.book.pass(for: audience, classes: [Self.calls])
        let installKey = try await fixture.installKey()
        #expect(try fixture.open(pass).installKey == installKey.rawRepresentation)
    }

    // MARK: Revoking

    @Test func revokingSendsOneSignedLineThatDeniesEveryPassForTheAudience() async throws {
        let fixture = PushPassBookFixture()
        await fixture.giveTokens()
        let audience = PassAudience()
        _ = try await fixture.book.pass(for: audience, classes: [Self.calls])

        await fixture.book.revoke(audience)

        let request = try #require(fixture.lineRequests.only)
        let installKey = try await fixture.installKey()
        let timestamp = try #require(request.timestamp)
        let until = timestamp + 399 * Self.day
        #expect(request.keyID == 1)
        #expect(request.fields["install"] == .string(installKey.base64URLEncodedString()))
        let entry = try #require(PushPassBookFixture.entries(of: request).only)
        let entryKey = PushPassBookFixture.entryKey(installKey: installKey, audience: audience)
        #expect(entry == [
            "k": .string(entryKey),
            "deny": .bool(true),
            "quiet_until": .number(0),
            "until": .number(Double(until))
        ])
        #expect(Set(request.fields.keys) == ["id", "ts", "op", "install", "sig", "entries"])
        #expect(try PushPassBookFixture.isSigned(request, by: installKey, under: Data("example-push/v1/set".utf8)))
    }

    @Test func aRevokedAudienceIsNeverGivenAPassAgain() async throws {
        let fixture = PushPassBookFixture()
        await fixture.giveTokens()
        let audience = PassAudience()
        _ = try await fixture.book.pass(for: audience, classes: [Self.calls])

        await fixture.book.revoke(audience)

        await #expect(throws: NotificationError.audienceRevoked) {
            try await fixture.book.pass(for: audience, classes: [Self.calls])
        }
        await #expect(throws: NotificationError.audienceRevoked) {
            try await fixture.nextLaunch().pass(for: audience, classes: [Self.calls])
        }
        let renewed = await fixture.book.renewDue()
        #expect(renewed.isEmpty)
    }

    @Test func revokingTwiceSendsTheLineOnce() async throws {
        let fixture = PushPassBookFixture()
        await fixture.giveTokens()
        let audience = PassAudience()
        _ = try await fixture.book.pass(for: audience, classes: [Self.calls])

        await fixture.book.revoke(audience)
        fixture.advance(days: 1)
        await fixture.book.revoke(audience)

        #expect(fixture.lineRequests.count == 1)
    }

    @Test func aLineTheRelayDidntTakeGoesWithTheNextRequest() async throws {
        let fixture = PushPassBookFixture(replies: [.response(.failure(.cannotConnectToHost)), .answer("full")])
        await fixture.giveTokens()
        let first = PassAudience()
        let second = PassAudience()
        let third = PassAudience()
        for audience in [first, second, third] {
            _ = try await fixture.book.pass(for: audience, classes: [Self.calls])
        }

        await fixture.book.revoke(first)
        fixture.advance(days: 1)
        await fixture.book.revoke(second)
        fixture.advance(days: 1)
        await fixture.book.revoke(third)

        let installKey = try await fixture.installKey()
        let requests = fixture.lineRequests.map { request in
            Set(PushPassBookFixture.entries(of: request).compactMap { $0["k"] })
        }
        let keys = [first, second, third].map {
            JSONValue.string(PushPassBookFixture.entryKey(installKey: installKey, audience: $0))
        }
        #expect(requests == [[keys[0]], [keys[0], keys[1]], [keys[0], keys[1], keys[2]]])
    }

    @Test func passesAndLinesAreBoundToTheLabelsOfTheClientsRelay() async throws {
        let labels = PushRelayConfiguration.Labels(
            request: Data("other-push/v1/req".utf8),
            answer: Data("other-push/v1/resp".utf8),
            pass: Data("other-push/v1/pass".utf8),
            lines: Data("other-push/v1/set".utf8)
        )
        let fixture = PushPassBookFixture(labels: labels)
        await fixture.giveTokens()
        let audience = PassAudience()

        let pass = try await fixture.book.pass(for: audience, classes: [Self.calls])
        await fixture.book.revoke(audience)

        let server = fixture.relay.server
        #expect(try server.openPass(pass.sealed, label: labels.pass).audience == audience.bytes)
        #expect(throws: TestPushServer.Refusal.self) {
            try server.openPass(pass.sealed, label: PushRelayConfiguration.Labels.example.pass)
        }
        let request = try #require(fixture.lineRequests.only)
        let installKey = try await fixture.installKey()
        let example = PushRelayConfiguration.Labels.example
        #expect(try PushPassBookFixture.isSigned(request, by: installKey, under: labels.lines))
        #expect(try PushPassBookFixture.isSigned(request, by: installKey, under: example.lines) == false)
    }

    @Test func noLineGoesBeforeAnyPassWasMade() async throws {
        let fixture = PushPassBookFixture()
        let audience = PassAudience()

        await fixture.book.revoke(audience)

        #expect(fixture.relay.received.isEmpty)
        await fixture.giveTokens()
        await #expect(throws: NotificationError.audienceRevoked) {
            try await fixture.book.pass(for: audience, classes: [Self.calls])
        }
    }

}

extension PushPassBookTests {
    // MARK: Pacing

    @Test func requestsCarryAtMostTheirLinesAndGoTheirSpacingApart() async throws {
        let fixture = PushPassBookFixture()
        // Before any pass is made there's no install key to sign lines with, so these wait.
        for _ in 0..<130 {
            await fixture.book.revoke(PassAudience())
        }
        #expect(fixture.relay.received.isEmpty)
        await fixture.giveTokens()
        _ = try await fixture.book.pass(for: PassAudience(), classes: [Self.calls])

        let renewal = Task { await fixture.book.renewDue() }
        await fixture.relay.stub.waitForRequests(count: 1)
        await fixture.clock.waitForSleepers(count: 1)
        #expect(fixture.clock.pendingWaits == [.seconds(5)])
        #expect(fixture.lineRequests.count == 1)
        fixture.clock.advance(by: .seconds(5))
        await fixture.relay.stub.waitForRequests(count: 2)
        await fixture.clock.waitForSleepers(count: 1)
        #expect(fixture.lineRequests.count == 2)
        fixture.clock.advance(by: .seconds(5))
        _ = await renewal.value

        let counts = fixture.lineRequests.map { PushPassBookFixture.entries(of: $0).count }
        #expect(counts == [64, 64, 2])
        #expect(fixture.clock.sleeperCount == 0)
    }

    @Test func aLaterRequestWaitsOutTheSpacingFromTheOneBefore() async throws {
        let fixture = PushPassBookFixture()
        await fixture.giveTokens()
        let first = PassAudience()
        let second = PassAudience()
        for audience in [first, second] {
            _ = try await fixture.book.pass(for: audience, classes: [Self.calls])
        }
        await fixture.book.revoke(first)

        let revoking = Task { await fixture.book.revoke(second) }
        await fixture.clock.waitForSleepers(count: 1)
        #expect(fixture.clock.pendingWaits == [.seconds(5)])
        #expect(fixture.lineRequests.count == 1)
        fixture.clock.advance(by: .seconds(5))
        await revoking.value

        #expect(fixture.lineRequests.count == 2)
    }

    @Test func aWaitTheRelayAsksForIsKeptBeforeTheNextRequest() async throws {
        let fixture = PushPassBookFixture(replies: [.answer("wait", fields: ["after": .number(30)])])
        await fixture.giveTokens()
        let first = PassAudience()
        let second = PassAudience()
        for audience in [first, second] {
            _ = try await fixture.book.pass(for: audience, classes: [Self.calls])
        }
        await fixture.book.revoke(first)

        let revoking = Task { await fixture.book.revoke(second) }
        await fixture.clock.waitForSleepers(count: 1)
        #expect(fixture.clock.pendingWaits == [.seconds(30)])
        fixture.clock.advance(by: .seconds(30))
        await revoking.value

        let counts = fixture.lineRequests.map { PushPassBookFixture.entries(of: $0).count }
        #expect(counts == [1, 2])
    }

    // MARK: Refusals

    @Test func aRefusedRequestGoesAgainInHalvesUntilTheLineTheRelayWontTakeIsFound() async throws {
        let fixture = PushPassBookFixture(replies: [
            .answer("bad"), .answer("ok"), .answer("bad"), .answer("bad"), .answer("ok")
        ])
        // Before any pass is made there's no install key to sign lines with, so these wait.
        let audiences = [PassAudience(), PassAudience(), PassAudience()]
            .sorted { $0.bytes.lexicographicallyPrecedes($1.bytes) }
        for audience in audiences {
            await fixture.book.revoke(audience)
        }
        await fixture.giveTokens()
        _ = try await fixture.book.pass(for: PassAudience(), classes: [Self.calls])

        let renewal = Task { await fixture.book.renewDue() }
        for count in 1...4 {
            await fixture.relay.stub.waitForRequests(count: count)
            await fixture.clock.waitForSleepers(count: 1)
            fixture.clock.advance(by: .seconds(5))
        }
        _ = await renewal.value
        _ = await fixture.book.renewDue()

        let installKey = try await fixture.installKey()
        let keys = audiences.map {
            JSONValue.string(PushPassBookFixture.entryKey(installKey: installKey, audience: $0))
        }
        let requests = fixture.lineRequests.map { PushPassBookFixture.entries(of: $0).compactMap { $0["k"] } }
        #expect(requests == [keys, [keys[0]], [keys[1], keys[2]], [keys[1]], [keys[2]]])
        #expect(fixture.clock.sleeperCount == 0)
    }

    // MARK: The relay starting afresh

    @Test func aRelayThatStartedAfreshGetsEveryLineAgain() async throws {
        let fixture = PushPassBookFixture(replies: [
            .answer("ok", fields: ["gen": .string("g1")]),
            .answer("ok", fields: ["gen": .string("g2")]),
            .answer("ok", fields: ["gen": .string("g2")])
        ])
        await fixture.giveTokens()
        let first = PassAudience()
        let second = PassAudience()
        for audience in [first, second] {
            _ = try await fixture.book.pass(for: audience, classes: [Self.calls])
        }

        await fixture.book.revoke(first)
        fixture.advance(days: 1)
        let revoking = Task { await fixture.book.revoke(second) }
        await fixture.clock.waitForSleepers(count: 1)
        fixture.clock.advance(by: .seconds(5))
        await revoking.value

        let counts = fixture.lineRequests.map { PushPassBookFixture.entries(of: $0).count }
        #expect(counts == [1, 1, 1])
        let installKey = try await fixture.installKey()
        let resent = try #require(fixture.lineRequests.last.flatMap { PushPassBookFixture.entries(of: $0).only })
        #expect(resent["k"] == .string(PushPassBookFixture.entryKey(installKey: installKey, audience: first)))
    }
}

extension Array {
    /// The one element, or nil when there are none or several.
    fileprivate var only: Element? {
        count == 1 ? first : nil
    }
}
