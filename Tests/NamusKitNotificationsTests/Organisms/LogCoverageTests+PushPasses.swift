import Foundation
import NamusKitCore
import NamusKitCoreTesting
import NamusKitWire
import Testing
@testable import NamusKitNotifications

// The log coverage of the push pass book and the push sender: the passes the book made, gave and refused, the lines it
// sent, and what came of each push, as counts and outcomes. Never the device's tokens, an audience, a pass, the
// install key, a line's entry key, a label, or a push's template, hint or collapse ID.

extension LogCoverageTests {
    /// The category the pass book writes under.
    static let passBookCategory = "notifications.push-passes"
    /// The category the push sender writes under.
    static let senderCategory = "notifications.push-sender"

    /// A pass book whose relay gives `replies`, writing with its client to the test's log.
    func passBookFixture(
        replies: [ScriptedPushRelay.Reply] = [],
        secrets: any SecretStore = InMemorySecretStore()
    ) -> PushPassBookFixture {
        PushPassBookFixture(replies: replies, secrets: secrets, log: log)
    }

    /// What the pass book wrote under its own category.
    var passBookEntries: [Written] {
        sink.entries.filter { $0.category == Self.passBookCategory }.map(Written.init)
    }

    /// Expects the test to have logged, every entry to be the book's, the sender's, their client's or the client's API
    /// client's, and no message to spell the device's tokens, the audiences, their passes, the install key, the lines'
    /// entry keys, the labels, the install key's ring, or any of `words` and `data`.
    func expectNothingSecret(
        fromBook fixture: PushPassBookFixture,
        audiences: [PassAudience],
        passes: [PushPass],
        tokens: [String] = [PushPassBookFixture.alertToken, PushPassBookFixture.voipToken],
        words: [String] = [],
        data: [Data] = [],
        sourceLocation: SourceLocation = #_sourceLocation
    ) async throws {
        let installKey = try await fixture.installKey()
        let entryKeys = audiences.map { PushPassBookFixture.entryKey(installKey: installKey, audience: $0) }
        let bytes = tokens.compactMap { try? Hex.decode($0) } + audiences.map(\.bytes) + passes.map(\.sealed)
            + [installKey.rawRepresentation] + data
        let secrets = tokens + entryKeys + bytes.flatMap(Self.spellings) + ["example-push", "push-install"] + words
        let categories = [Self.passBookCategory, Self.senderCategory, "notifications.push-relay", "api"]
        #expect(sink.entries.isEmpty == false, sourceLocation: sourceLocation)
        for entry in sink.entries {
            #expect(
                categories.contains(entry.category),
                "\(entry.category)",
                sourceLocation: sourceLocation
            )
            for secret in secrets {
                #expect(entry.message.contains(secret) == false, "\(entry.message)", sourceLocation: sourceLocation)
            }
        }
    }

    /// The ways a message could spell `data` or its start: the hex, base64 and base64url of its first 12 bytes.
    static func spellings(of data: Data) -> [String] {
        let start = data.prefix(12)
        return [Hex.encode(start), start.base64EncodedString().trimmingCharacters(in: ["="]), Base64URL.encode(start)]
    }

    // MARK: Push passes

    @Test func aPushPassBookLogsThePassesItMakesGivesAndRefusesAsCounts() async throws {
        let fixture = passBookFixture()
        let audience = PassAudience()
        let calls = PushClasses(rawValue: 1)
        let otherToken = String(repeating: "c0", count: 32)

        await #expect(throws: NotificationError.noPushToken) {
            try await fixture.book.pass(for: audience, classes: calls)
        }
        await fixture.giveTokens()
        let first = try await fixture.book.pass(for: audience, classes: calls)
        _ = try await fixture.book.pass(for: audience, classes: calls)
        await fixture.giveTokens()
        let resealed = await fixture.book.tokensChanged(alert: otherToken, voip: "not hex")
        fixture.advance(days: 91)
        let renewed = await fixture.book.renewDue()

        let category = Self.passBookCategory
        #expect(passBookEntries == [
            Written(.warning, category, "Couldn't make a pass: NotificationError.noPushToken"),
            Written(.info, category, "The device's push tokens changed: every pass is due"),
            Written(.debug, category, "No pass is due"),
            Written(.info, category, "Made a pass"),
            Written(.debug, category, "Gave the pass made before"),
            Written(.debug, category, "The device's push tokens are the ones its passes carry"),
            Written(.debug, category, "No pass is due"),
            Written(.warning, category, "Left out a device token a pass can't carry"),
            Written(.info, category, "The device's push tokens changed: every pass is due"),
            Written(.info, category, "Made 1 passes again"),
            Written(.info, category, "Made 1 passes again")
        ])
        try await expectNothingSecret(
            fromBook: fixture,
            audiences: [audience],
            passes: [first] + resealed.values + renewed.values,
            tokens: [PushPassBookFixture.alertToken, PushPassBookFixture.voipToken, otherToken]
        )
    }

    @Test func aPushPassBookLogsItsLinesAsCountsAndWhatTheRelayAnswered() async throws {
        let fixture = passBookFixture(replies: [
            .answer("ok", fields: ["gen": .string("g1")]),
            .response(.failure(.cannotConnectToHost)),
            .answer("full"),
            .answer("wait", fields: ["after": .number(30), "gen": .string("g2")])
        ])
        await fixture.giveTokens()
        let audiences = (0..<4).map { _ in PassAudience() }
        var passes: [PushPass] = []
        for audience in audiences {
            passes.append(try await fixture.book.pass(for: audience, classes: PushClasses(rawValue: 1)))
        }
        let before = passBookEntries.count

        await fixture.book.revoke(audiences[0])
        await fixture.book.revoke(audiences[0])
        for audience in audiences.dropFirst() {
            fixture.advance(days: 1)
            await fixture.book.revoke(audience)
        }

        let category = Self.passBookCategory
        let revoked = Written(.info, category, "Revoked an audience's passes")
        #expect(Array(passBookEntries.dropFirst(before)) == [
            revoked,
            Written(.debug, category, "Sending 1 lines"),
            Written(.info, category, "The push relay took 1 lines"),
            Written(.debug, category, "The audience was revoked before"),
            revoked,
            Written(.debug, category, "Sending 1 lines"),
            Written(.warning, category, "1 lines wait for the push relay"),
            revoked,
            Written(.debug, category, "Sending 2 lines"),
            Written(.warning, category, "The push relay didn't take 2 lines; they wait"),
            revoked,
            Written(.debug, category, "Sending 3 lines"),
            Written(.notice, category, "The push relay started afresh: its 4 lines go again"),
            Written(.warning, category, "The push relay asked for a wait of 30 s before more lines")
        ])
        try await expectNothingSecret(fromBook: fixture, audiences: audiences, passes: passes)
    }

    @Test func aPushPassBookLogsTheLinesTheRelayRefusesAndHowTheyGoAgain() async throws {
        let fixture = passBookFixture(replies: [.answer("bad"), .answer("bad")])
        // Before any pass is made there's no install key to sign lines with, so these wait.
        let audiences = [PassAudience(), PassAudience()]
        for audience in audiences {
            await fixture.book.revoke(audience)
        }
        await fixture.giveTokens()
        let pass = try await fixture.book.pass(for: PassAudience(), classes: PushClasses(rawValue: 1))
        let before = passBookEntries.count

        // Refused, the two lines go again one to a request, each the spacing after the one before.
        let renewal = Task { await fixture.book.renewDue() }
        for sleeps in 1...2 {
            await fixture.clock.waitForStartedSleeps(count: sleeps)
            fixture.clock.advance(by: .seconds(5))
        }
        _ = await renewal.value

        let category = Self.passBookCategory
        #expect(Array(passBookEntries.dropFirst(before)) == [
            Written(.debug, category, "No pass is due"),
            Written(.debug, category, "Sending 2 lines"),
            Written(.warning, category, "The push relay refused 2 lines: they go again 1 to a request"),
            Written(.debug, category, "Sending 1 lines"),
            Written(.error, category, "The push relay refused 1 lines: they go again when it starts afresh"),
            Written(.debug, category, "Sending 1 lines"),
            Written(.info, category, "The push relay took 1 lines")
        ])
        try await expectNothingSecret(fromBook: fixture, audiences: audiences, passes: [pass])
    }

    @Test func aPushPassBookLogsWhenItAsksWhetherTheRelayStartedAfresh() async throws {
        let fixture = passBookFixture(replies: [
            .answer("ok", fields: ["gen": .string("g1")]),
            .response(.failure(.cannotConnectToHost)),
            .answer("ok", fields: ["gen": .string("g2")])
        ])
        await fixture.giveTokens()
        let audience = PassAudience()
        let pass = try await fixture.book.pass(for: audience, classes: PushClasses(rawValue: 1))
        await fixture.book.revoke(audience)
        let before = passBookEntries.count

        fixture.advance(days: 1)
        _ = await fixture.book.renewDue()
        _ = await fixture.book.renewDue()

        let category = Self.passBookCategory
        let noneDue = Written(.debug, category, "No pass is due")
        let asking = Written(.debug, category, "Asking the push relay whether it started afresh")
        #expect(Array(passBookEntries.dropFirst(before)) == [
            noneDue,
            asking,
            Written(.warning, category, "The push relay didn't say whether it started afresh"),
            noneDue,
            asking,
            Written(.notice, category, "The push relay started afresh: its 1 lines go again"),
            Written(.debug, category, "Sending 1 lines"),
            Written(.info, category, "The push relay took 1 lines")
        ])
        try await expectNothingSecret(fromBook: fixture, audiences: [audience], passes: [pass])
    }

    @Test func aPushPassBookLogsAnInstallKeyAndASavedBookItCantRead() async throws {
        let secrets = FaultInjectingSecretStore()
        let fixture = passBookFixture(secrets: secrets)
        fixture.store.save(Data([0xFF, 0x00]), to: "notifications.push-passes")
        let early = PassAudience()
        let later = PassAudience()
        let kept = PassAudience()

        await fixture.book.revoke(early)
        await fixture.giveTokens()
        secrets.fail(with: CoreError.deviceLocked)
        await #expect(throws: NotificationError.installKeyUnavailable) {
            try await fixture.book.pass(for: kept, classes: PushClasses(rawValue: 1))
        }
        await fixture.book.revoke(later)
        secrets.stopFailing()
        let pass = try await fixture.book.pass(for: kept, classes: PushClasses(rawValue: 1))
        _ = await fixture.book.renewDue()

        let category = Self.passBookCategory
        let revoked = Written(.info, category, "Revoked an audience's passes")
        #expect(passBookEntries == [
            Written(
                .warning,
                category,
                "Couldn't read the passes and lines saved before: they're replaced at the next change"
            ),
            revoked,
            Written(.debug, category, "No pass was made under this install, so its lines wait"),
            Written(.info, category, "The device's push tokens changed: every pass is due"),
            Written(.debug, category, "No pass is due"),
            Written(.error, category, "Couldn't read or make the install key: CoreError.deviceLocked"),
            revoked,
            Written(.warning, category, "Couldn't read the install key, so the lines wait: CoreError.deviceLocked"),
            Written(.info, category, "Made a pass"),
            Written(.debug, category, "No pass is due"),
            Written(.debug, category, "Sending 2 lines"),
            Written(.info, category, "The push relay took 2 lines")
        ])
        try await expectNothingSecret(fromBook: fixture, audiences: [early, later, kept], passes: [pass])
    }

    // MARK: Blocks

    @Test func aPushPassBookLogsTheBlocksItSendsAndLiftsAsCounts() async throws {
        let fixture = passBookFixture()
        await fixture.giveTokens()
        let audiences = (0..<65).map { _ in PassAudience() }
        let pass = try await fixture.book.pass(for: audiences[0], classes: PushClasses(rawValue: 1))
        let before = passBookEntries.count

        await fixture.book.setBlocked(Array(audiences.prefix(2)))
        await fixture.book.setBlocked(Array(audiences.prefix(2).reversed()))
        fixture.clock.advance(by: .seconds(5))
        await fixture.book.setBlocked([])
        fixture.clock.advance(by: .seconds(5))
        await fixture.book.setBlocked(audiences)

        let category = Self.passBookCategory
        #expect(Array(passBookEntries.dropFirst(before)) == [
            Written(.info, category, "Blocked 2 audiences and lifted 0 blocks"),
            Written(.debug, category, "Sending 2 lines"),
            Written(.info, category, "The push relay took 2 lines"),
            Written(.debug, category, "The blocks are the ones the push relay was asked for"),
            Written(.info, category, "Blocked 0 audiences and lifted 2 blocks"),
            Written(.debug, category, "Sending 2 lines"),
            Written(.info, category, "The push relay took 2 lines"),
            Written(.notice, category, "Left 1 blocks past the first 64 to the device"),
            Written(.info, category, "Blocked 64 audiences and lifted 0 blocks"),
            Written(.debug, category, "Sending 64 lines"),
            Written(.info, category, "The push relay took 64 lines")
        ])
        try await expectNothingSecret(fromBook: fixture, audiences: audiences, passes: [pass])
    }

    // MARK: Push sender

    @Test func aPushSenderLogsWhatCameOfEachPushAsTheRelaysOwnWordsAndTheClasses() async throws {
        let fixture = passBookFixture(replies: [
            .answer("taken"),
            .answer("gone"),
            .answer("a-word-of-its-own"),
            .response(.failure(.cannotConnectToHost))
        ])
        await fixture.giveTokens()
        let audience = PassAudience()
        let pass = try await fixture.book.pass(for: audience, classes: PushClasses(rawValue: 1))
        let sender = PushSender(client: fixture.client, log: log)
        let ring = PushTemplate(name: "ring-template", classes: PushClasses(rawValue: 1))
        let hint = Data("a sealed call".utf8)
        let before = sink.entries.count

        _ = await sender.wake(pass, as: ring, hint: hint, collapseID: "collapse-7")
        _ = await sender.wake(pass, as: ring)
        _ = await sender.wake(pass, as: ring)
        _ = await sender.wake(pass, as: ring)
        _ = await sender.wake(pass, as: ring, hint: Data(repeating: 7, count: 6_000))
        _ = await sender.wake(pass, as: PushTemplate(name: "message-template", classes: PushClasses(rawValue: 2)))

        let category = Self.senderCategory
        let written = sink.entries.dropFirst(before).filter { $0.category == category }.map(Written.init)
        #expect(written == [
            Written(.info, category, "The push relay took a push of classes 1"),
            Written(.warning, category, "The push relay answered a push of classes 1: gone"),
            Written(.warning, category, "The push relay gave an answer of its own to a push of classes 1"),
            Written(.warning, category, "No answer to a push of classes 1; it may have arrived: false"),
            Written(.warning, category, "Sent no push of classes 1"),
            Written(.warning, category, "Sent no push of classes 2: the pass doesn't allow them")
        ])
        try await expectNothingSecret(
            fromBook: fixture,
            audiences: [audience],
            passes: [pass],
            words: ["ring-template", "message-template", "collapse-7", "a-word-of-its-own"],
            data: [hint]
        )
    }
}
