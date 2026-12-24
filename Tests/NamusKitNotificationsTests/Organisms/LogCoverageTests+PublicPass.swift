import Foundation
import NamusKitCore
import NamusKitCoreTesting
import Testing
@testable import NamusKitNotifications

// The log coverage of the public pass: made, given, made again, left out of the blocks and revoked as any pass is, and
// woken through with a proof, as counts and outcomes. Never its bound key, the app's ID, the audience it carries, or a
// push's proof.

extension LogCoverageTests {
    /// The key the public passes here are bound to: 32 bytes no one uses.
    static let publicBoundKey = Data(repeating: 0xC0, count: 32)
    /// The classes the public passes here allow.
    static let publicClasses = PushClasses(rawValue: 1 << 4)

    /// The public pass `fixture`'s book makes or gives now.
    func publicPass(of fixture: PushPassBookFixture) async throws -> PushPass {
        try await fixture.book.pass(for: .everyone, classes: Self.publicClasses, boundTo: Self.publicBoundKey)
    }

    @Test func aPushPassBookLogsThePublicPassAsCountsAndNeverItsBoundKeyOrTheAppsID() async throws {
        let fixture = passBookFixture()
        let person = PassAudience()

        _ = try? await publicPass(of: fixture)
        await fixture.giveTokens()
        let pass = try await publicPass(of: fixture)
        _ = try await publicPass(of: fixture)
        let carried = try #require(PassAudience(bytes: fixture.open(pass).audience))
        _ = await fixture.book.tokensChanged(alert: nil, voip: PushPassBookFixture.voipToken)
        await fixture.book.setBlocked([.everyone, person])
        fixture.clock.advance(by: .seconds(5))
        await fixture.book.revoke(.everyone)
        await fixture.book.revoke(.everyone)

        let category = Self.passBookCategory
        let changed = Written(.info, category, "The device's push tokens changed: every pass is due")
        let taken = Written(.info, category, "The push relay took 1 lines")
        #expect(passBookEntries == [
            Written(.warning, category, "Couldn't make a pass: NotificationError.noPushToken"),
            changed,
            Written(.debug, category, "No pass is due"),
            Written(.info, category, "Made a pass"),
            Written(.debug, category, "Gave the pass made before"),
            changed,
            Written(.warning, category, "Couldn't make 1 due passes again: NotificationError.noPushToken"),
            Written(.notice, category, "Left the public pass out of the blocks: its holders are blocked on the device"),
            Written(.info, category, "Blocked 1 audiences and lifted 0 blocks"),
            Written(.debug, category, "Sending 1 lines"),
            taken,
            Written(.info, category, "Revoked an audience's passes"),
            Written(.debug, category, "Sending 1 lines"),
            taken,
            Written(.debug, category, "There's no public pass to revoke")
        ])
        try await expectNothingSecret(
            fromBook: fixture,
            audiences: [person, carried],
            passes: [pass],
            words: [ScriptedPushRelay.appID],
            data: [Self.publicBoundKey]
        )
    }

    @Test func aPushSenderLogsAWakeThroughThePublicPassAndNeverItsProof() async throws {
        let fixture = passBookFixture(replies: [.answer("taken")])
        await fixture.giveTokens()
        let pass = try await publicPass(of: fixture)
        let carried = try #require(PassAudience(bytes: fixture.open(pass).audience))
        let sender = PushSender(client: fixture.client, log: log)
        let template = PushTemplate(name: "message-template", classes: Self.publicClasses)
        let proof = Data((0..<32).map { UInt8($0) })
        let before = sink.entries.count

        _ = await sender.wake(pass, as: template, proof: proof)
        _ = await sender.wake(pass, as: template, proof: proof.dropLast())

        let category = Self.senderCategory
        let written = sink.entries.dropFirst(before).filter { $0.category == category }.map(Written.init)
        #expect(written == [
            Written(.info, category, "The push relay took a push of classes 16"),
            Written(.warning, category, "Sent no push of classes 16: its proof isn't 32 bytes")
        ])
        try await expectNothingSecret(
            fromBook: fixture,
            audiences: [carried],
            passes: [pass],
            words: ["message-template", ScriptedPushRelay.appID],
            data: [Self.publicBoundKey, proof]
        )
    }
}
