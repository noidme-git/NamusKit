import Foundation
import NamusKitCore
import NamusKitCoreTesting
import Testing
@testable import NamusKitNotifications

// The log coverage of blocks, the withdrawal from the push relay and the push sender, with the helpers of the pass
// book's: the lines sent and released, and what came of each push, as counts, outcomes and the relay's own words.

extension LogCoverageTests {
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

    // MARK: Withdrawal

    /// A wipe of `book`'s steps alone, on a clock of its own that never moves, writing nothing to the test's log.
    func withdrawal(of book: PushPassBook) -> DataWipe {
        DataWipe(steps: PushPassWithdrawTests.steps(of: book), journal: InMemoryKeyValueStore(), clock: ManualClock())
    }

    @Test func aPushPassBookLogsItsWithdrawalAndTheLinesItReleasesAsCounts() async throws {
        // The relay's clock is a day behind the device's, as its answer to the withdrawal says: the recent pass is
        // dated after the time it takes.
        let fixture = passBookFixture(replies: [
            .answer("ok"),
            .response(.failure(.cannotConnectToHost)),
            .answer("clock", time: ScriptedPushRelay.time + PushPassBookFixture.day + 5),
            .answer("ok"),
            .response(.failure(.cannotConnectToHost)),
            .answer("ok")
        ])
        await fixture.giveTokens()
        let earlier = PassAudience()
        let recent = PassAudience()
        let first = try await fixture.book.pass(for: earlier, classes: PushClasses(rawValue: 1))
        await fixture.book.revoke(earlier)
        fixture.advance(days: 2)
        let second = try await fixture.book.pass(for: recent, classes: PushClasses(rawValue: 1))
        let wipe = withdrawal(of: fixture.book)
        let before = passBookEntries.count

        _ = await wipe.run()
        fixture.clock.advance(by: .seconds(5))
        let resumed = Task { await wipe.resume() }
        await fixture.clock.waitForStartedSleeps(count: 1)
        fixture.clock.advance(by: .seconds(5))
        _ = await resumed.value
        fixture.clock.advance(by: .seconds(5))
        _ = await wipe.resume()

        let category = Self.passBookCategory
        let withdrawing = Written(.info, category, "Withdrawing from the push relay")
        let asking = Written(.debug, category, "Asking the push relay to take no pass made before now")
        #expect(Array(passBookEntries.dropFirst(before)) == [
            withdrawing,
            asking,
            Written(.warning, category, "The withdrawal waits for the push relay"),
            Written(.warning, category, "The withdrawal from the push relay hasn't been taken: the wipe waits for it"),
            withdrawing,
            asking,
            Written(.info, category, "The push relay took the withdrawal: no pass made before it counts"),
            Written(.info, category, "Releasing 1 lines, and 1 deny the passes dated from the withdrawal on"),
            Written(.debug, category, "Sending 2 lines"),
            Written(.warning, category, "2 lines wait for the push relay"),
            Written(.warning, category, "The push relay hasn't taken every line released: the wipe waits for them"),
            Written(.debug, category, "Sending 2 lines"),
            Written(.info, category, "The push relay took 2 lines"),
            Written(.info, category, "Withdrew from the push relay"),
            Written(.info, category, "Erased the push tokens, passes and lines the book kept")
        ])
        try await expectNothingSecret(fromBook: fixture, audiences: [earlier, recent], passes: [first, second])
    }

    @Test func aPushPassBookLogsAWithdrawalTheRelayRefusesOrCantBeSigned() async throws {
        let secrets = FaultInjectingSecretStore()
        let fixture = passBookFixture(replies: [.answer("bad"), .answer("full")], secrets: secrets)
        await fixture.giveTokens()
        let audience = PassAudience()
        let pass = try await fixture.book.pass(for: audience, classes: PushClasses(rawValue: 1))
        let nextLaunch = fixture.nextLaunch()
        let before = passBookEntries.count

        secrets.fail(with: CoreError.deviceLocked)
        _ = await withdrawal(of: nextLaunch).run()
        secrets.stopFailing()
        _ = await withdrawal(of: fixture.book).run()
        fixture.clock.advance(by: .seconds(5))
        _ = await withdrawal(of: fixture.book).run()

        let category = Self.passBookCategory
        let withdrawing = Written(.info, category, "Withdrawing from the push relay")
        let asking = Written(.debug, category, "Asking the push relay to take no pass made before now")
        let waits = Written(
            .warning,
            category,
            "The withdrawal from the push relay hasn't been taken: the wipe waits for it"
        )
        #expect(Array(passBookEntries.dropFirst(before)) == [
            Written(.error, category, "Couldn't read the install key, so the withdrawal waits: CoreError.deviceLocked"),
            withdrawing,
            asking,
            Written(.error, category, "The push relay refused the withdrawal"),
            waits,
            withdrawing,
            asking,
            Written(.warning, category, "The push relay didn't take the withdrawal; it waits"),
            waits
        ])
        try await expectNothingSecret(fromBook: fixture, audiences: [audience], passes: [pass])
    }

    @Test func aPushPassBookThatNeverMadeAPassLogsThatItHasNothingToWithdraw() async {
        let fixture = passBookFixture()

        _ = await withdrawal(of: fixture.book).run()

        #expect(passBookEntries == [
            Written(.debug, Self.passBookCategory, "No pass was made under this install: nothing to withdraw"),
            Written(.info, Self.passBookCategory, "Erased the push tokens, passes and lines the book kept")
        ])
    }

    @Test func aPushPassBookLogsWhatItWontDoOnceItsWithdrawalBegins() async throws {
        let fixture = passBookFixture(replies: [.response(.failure(.cannotConnectToHost))])
        await fixture.giveTokens()
        let audience = PassAudience()
        let pass = try await fixture.book.pass(for: audience, classes: PushClasses(rawValue: 1))
        _ = await withdrawal(of: fixture.book).run()
        fixture.advance(days: 60)
        let before = passBookEntries.count

        _ = try? await fixture.book.pass(for: PassAudience(), classes: PushClasses(rawValue: 1))
        _ = await fixture.book.tokensChanged(alert: PushPassBookFixture.alertToken, voip: nil)
        _ = await fixture.book.renewDue()

        let category = Self.passBookCategory
        #expect(Array(passBookEntries.dropFirst(before)) == [
            Written(.warning, category, "Refused a pass: the book is leaving the push relay"),
            Written(.debug, category, "Kept no push tokens: the book is leaving the push relay"),
            Written(.debug, category, "Asking the push relay to take no pass made before now"),
            Written(.info, category, "The push relay took the withdrawal: no pass made before it counts"),
            Written(.debug, category, "Made no pass again: the book is leaving the push relay")
        ])
        try await expectNothingSecret(fromBook: fixture, audiences: [audience], passes: [pass])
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
