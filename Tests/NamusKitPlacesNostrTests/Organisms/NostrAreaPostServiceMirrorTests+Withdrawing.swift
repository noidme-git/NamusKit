import Foundation
import NamusKitCore
import NamusKitNostr
import NamusKitPlaces
import NamusKitPlacesNostr
import NamusKitTesting
import Testing

/// What a withdrawal makes of the answers of the relays its deletion went to beside the app's: one that may take it
/// when it's sent again leaves the withdrawal pending at the copies, whatever wait it asks for, and the same deletion
/// then reaches it alone; one that has it, or won't take it however often it's sent, is done with it.
extension NostrAreaPostServiceMirrorTests {
    /// A mirror's answers to a deletion that sending it again may change, the pool's deferrals among them: a rest, as
    /// much as a pause on writes, leaves the withdrawal pending at the copies, never rate-limited.
    static let answersThatMayPassLater: [ScriptedAnswers.Answer] = [
        .deferral(.writesPaused(wait: .seconds(30))),
        .deferral(.resting(wait: .seconds(30))),
        .outcome(.refused(RelayReason("rate-limited: slow down [rate.network retry=40]"))),
        .outcome(.refused(RelayReason("error: try later"))),
        .outcome(.refused(RelayReason("auth-required: who are you"))),
        .outcome(.timedOut),
        .outcome(.failed(.timedOut))
    ]

    /// A mirror's answers to a deletion that say it has it, or that it won't take it however often it's sent.
    static let answersThatEndIt: [PublishOutcome] = [
        .refused(RelayReason("duplicate: have it already")),
        .refused(RelayReason("blocked: not here")),
        .refused(RelayReason("restricted: members only")),
        .refused(RelayReason("invalid: unknown kind")),
        .refused(RelayReason("pow: difficulty 20")),
        .refused(RelayReason("mute: nobody listens")),
        .refused(RelayReason("unsupported: no deletions"))
    ]

    /// The service over `answers`, publishing to the app's relay and copying to `mirrors`.
    func service(
        over answers: ScriptedAnswers,
        mirrors: Set<URL> = [ServiceSample.mirrorURL]
    ) -> NostrAreaPostService<NoticeCodec> {
        harness.service(over: answers, configuration: .init(relays: [ServiceSample.relayURL], mirrors: mirrors))
    }

    /// The names of the records kept of where posts went.
    func records() throws -> [String] {
        try store.contentsOfDirectory(at: "area-posts/relays")
    }

    /// The deletions `relay` was sent, in order, whether it took them or not.
    func deletions(sentTo relay: InMemoryRelay) async -> [Event] {
        await relay.receivedEvents.filter { $0.kind == .deletion }
    }

    @Test(
        "A mirror that may take a withdrawal later leaves it pending at the copies, and the same deletion reaches it",
        arguments: answersThatMayPassLater
    )
    func mirrorThatMayTakeItLaterLeavesTheWithdrawalPending(answer: ScriptedAnswers.Answer) async throws {
        let answers = ScriptedAnswers(relays)
        let service = service(over: answers)
        let post = try await service.publish(ServiceSample.draft(), key: ServiceSample.writeKey("umbrella")).post
        let key = ServiceSample.writeKey("withdraw")
        answers.script(answer, at: ServiceSample.mirrorURL)

        await #expect(throws: AreaPostError.copiesPending) {
            try await service.withdraw([.post(post.id)], key: key)
        }
        #expect(await harness.relay.storedEvents.map(\.kind) == [.deletion])
        #expect(await mirror.storedEvents.map(\.kind) == [NoticeCodec.stored])
        #expect(try records().count == 1, "The mirror stays recorded, with the deletion it waits for")

        harness.clock.advance(by: .seconds(60))
        try await service.withdraw([.post(post.id)], key: key)

        let sent = await deletions(sentTo: harness.relay)
        #expect(sent.count == 1, "The app's relay has the deletion, so it isn't sent it again")
        #expect(await mirror.storedEvents.map(\.id) == sent.map(\.id), "The mirror gets the same deletion")
        #expect(try records().isEmpty)
    }

    @Test(
        "A mirror that has a withdrawal, or won't take it however often it's sent, is done with it",
        arguments: answersThatEndIt
    )
    func mirrorThatHasItOrWontTakeItIsDone(answer: PublishOutcome) async throws {
        let answers = ScriptedAnswers(relays)
        let service = service(over: answers)
        let post = try await service.publish(ServiceSample.draft(), key: ServiceSample.writeKey("umbrella")).post
        answers.script(.outcome(answer), at: ServiceSample.mirrorURL)

        try await service.withdraw([.post(post.id)], key: ServiceSample.writeKey("withdraw"))

        #expect(try records().isEmpty)
    }

    @Test("The app's relay's wait is the withdrawal's; a mirror's never is, however long it asks for")
    func onlyTheAppsRelaysWaitIsTheWithdrawals() async throws {
        let clock = harness.clock
        let second = InMemoryRelay(url: URL(string: "wss://second.example.org")!, now: { clock.date })
        let answers = ScriptedAnswers(RelayGroup([harness.relay, mirror, second]))
        let service = service(over: answers, mirrors: [ServiceSample.mirrorURL, second.url])
        let post = try await service.publish(ServiceSample.draft(), key: ServiceSample.writeKey("umbrella")).post
        answers.script(.deferral(.writesPaused(wait: .seconds(3_600))), at: ServiceSample.mirrorURL)
        let slowDown = RelayReason("rate-limited: slow down [rate.network retry=40]")
        answers.script(.outcome(.refused(slowDown)), at: second.url)

        await #expect(throws: AreaPostError.copiesPending) {
            try await service.withdraw([.post(post.id)], key: ServiceSample.writeKey("withdraw"))
        }

        let keys = ServiceSample.draft("Lost: keys")
        let other = try await service.publish(keys, key: ServiceSample.writeKey("keys")).post
        await harness.relay.setPolicy { event in event.kind == .deletion ? slowDown : nil }
        await #expect(throws: AreaPostError.rateLimited(retryAfter: .seconds(40))) {
            try await service.withdraw([.post(other.id)], key: ServiceSample.writeKey("withdraw keys"))
        }
    }

    @Test(
        "A mirror's rate limit never stands for the app's relay's silence or error: that withdrawal is unavailable",
        arguments: [false, true]
    )
    func mirrorsRateLimitIsntTheWithdrawals(appRelayAnswers: Bool) async throws {
        let service = service()
        let post = try await service.publish(ServiceSample.draft(), key: ServiceSample.writeKey("umbrella")).post
        if appRelayAnswers {
            await harness.relay.setPolicy { event in event.kind == .deletion ? RelayReason("error: try later") : nil }
        } else {
            await harness.relay.setReachable(false)
        }
        let slowDown = RelayReason("rate-limited: slow down [rate.network retry=40]")
        await mirror.setPolicy { event in event.kind == .deletion ? slowDown : nil }

        await #expect(throws: AreaPostError.unavailable) {
            try await service.withdraw([.post(post.id)], key: ServiceSample.writeKey("withdraw"))
        }
    }

    @Test("The same deletion goes to the relays still to take it after a relaunch, and none is made again")
    func keptDeletionGoesAgainAfterARelaunch() async throws {
        let answers = ScriptedAnswers(relays)
        let post = try await service(over: answers)
            .publish(ServiceSample.draft(), key: ServiceSample.writeKey("umbrella")).post
        let key = ServiceSample.writeKey("withdraw")
        answers.script(.outcome(.timedOut), at: ServiceSample.mirrorURL)
        await #expect(throws: AreaPostError.copiesPending) {
            try await service(over: answers).withdraw([.post(post.id)], key: key)
        }
        harness.clock.advance(by: .seconds(600))

        try await service(over: answers, mirrors: []).withdraw([.post(post.id)], key: key)

        let sent = await deletions(sentTo: harness.relay)
        #expect(sent.count == 1)
        #expect(await deletions(sentTo: mirror).map(\.id) == sent.map(\.id))
        #expect(try records().isEmpty)
    }

    @Test("Of two signers' deletions, only the one a mirror may take later goes again, and neither is made again")
    func onlyTheDeletionStillOwedGoesAgain() async throws {
        let signing = AreaSigning.perCell(length: 5) { cell in
            FakeSigner(PrivateKey(testSeed: "alice/\(cell.rawValue)"))
        }
        let configuration = NostrAreaPostService<NoticeCodec>.Configuration(
            relays: [ServiceSample.relayURL], mirrors: [ServiceSample.mirrorURL]
        )
        let service = harness.service(signing: signing, over: relays, configuration: configuration)
        let here = try await service.publish(ServiceSample.draft(), key: ServiceSample.writeKey("umbrella")).post
        let scarf = ServiceSample.draft("Found: a red scarf", in: ServiceSample.scope(ServiceSample.farAway))
        let there = try await service.publish(scarf, key: ServiceSample.writeKey("scarf")).post
        let farSigner = PrivateKey(testSeed: "alice/9q8yy").publicKey
        await mirror.setPolicy { event in
            event.kind == .deletion && event.author == farSigner ? RelayReason("error: try later") : nil
        }
        let key = ServiceSample.writeKey("withdraw")
        await #expect(throws: AreaPostError.copiesPending) {
            try await service.withdraw([.post(here.id), .post(there.id)], key: key)
        }
        harness.clock.advance(by: .seconds(60))
        await mirror.setPolicy { _ in nil }

        try await service.withdraw([.post(here.id), .post(there.id)], key: key)

        let sent = await deletions(sentTo: harness.relay)
        #expect(sent.count == 2, "Each signer's deletion went to the app's relay once")
        #expect(Set(await deletions(sentTo: mirror).map(\.id)) == Set(sent.map(\.id)))
        #expect(try records().isEmpty)
    }

    @Test("Two withdrawals of one post each keep their own deletion, and sent again, each sends only its own")
    func eachWithdrawalKeepsItsOwnDeletion() async throws {
        let service = service()
        let post = try await service.publish(ServiceSample.draft(), key: ServiceSample.writeKey("umbrella")).post
        await mirror.setPolicy { event in event.kind == .deletion ? RelayReason("error: try later") : nil }
        let keys = [ServiceSample.writeKey("withdraw"), ServiceSample.writeKey("withdraw again")]
        for key in keys {
            await #expect(throws: AreaPostError.copiesPending) {
                try await service.withdraw([.post(post.id)], key: key)
            }
            harness.clock.advance(by: .seconds(60))
        }
        let made = await deletions(sentTo: harness.relay)
        try #require(Set(made.map(\.id)).count == 2, "Each withdrawal made a deletion of its own")

        for (key, deletion) in zip(keys, made) {
            await #expect(throws: AreaPostError.copiesPending) {
                try await service.withdraw([.post(post.id)], key: key)
            }
            #expect(await deletions(sentTo: mirror).last?.id == deletion.id, "The mirror gets the key's own deletion")
        }

        #expect(await deletions(sentTo: harness.relay).map(\.id) == made.map(\.id), "The app's relay gets no new one")
        #expect(await deletions(sentTo: mirror).map(\.id) == (made + made).map(\.id))
        await mirror.setPolicy { _ in nil }
        try await service.withdraw([.post(post.id)], key: keys[0])
        #expect(try records().count == 1, "The other withdrawal's deletion is kept until it's done too")
        try await service.withdraw([.post(post.id)], key: keys[1])
        #expect(try records().isEmpty)
    }

    @Test("A version published at the address while its withdrawal waits outlives the withdrawal sent again")
    func versionPublishedSinceOutlivesTheWithdrawalSentAgain() async throws {
        let answers = ScriptedAnswers(relays)
        let service = service(over: answers)
        let persistence = AreaPost<Notice>.Persistence.replaceable(ServiceSample.key("bicycle"))
        let first = try await service.publish(
            ServiceSample.draft("Bicycle", persistence: persistence), key: ServiceSample.writeKey("bicycle-1")
        ).post
        let address = try #require(first.address)
        let key = ServiceSample.writeKey("withdraw")
        answers.script(.outcome(.timedOut), at: ServiceSample.mirrorURL)
        await #expect(throws: AreaPostError.copiesPending) {
            try await service.withdraw([.address(address)], key: key)
        }
        harness.clock.advance(by: .seconds(60))
        let edited = ServiceSample.draft("Bicycle, new saddle", persistence: persistence)
        let second = try await service.publish(edited, key: ServiceSample.writeKey("bicycle-2")).post

        try await service.withdraw([.address(address)], key: key)

        for relay in [harness.relay, mirror] {
            let served = await relay.storedEvents.filter { $0.kind != .deletion }
            #expect(served.map { $0.id.hexEncodedString() } == [second.id.rawValue])
        }
        #expect(await deletions(sentTo: harness.relay).count == 1)
        #expect(await deletions(sentTo: mirror).isEmpty, "The mirror took the new version, so it's sent no deletion")

        try await service.withdraw([.address(address)], key: ServiceSample.writeKey("withdraw again"))
        #expect(await mirror.storedEvents.filter { $0.kind != .deletion }.isEmpty, "The mirror stayed recorded")
    }
}
