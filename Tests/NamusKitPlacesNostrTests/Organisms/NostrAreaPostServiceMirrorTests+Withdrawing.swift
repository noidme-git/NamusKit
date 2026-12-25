import Foundation
import NamusKitCore
import NamusKitNostr
import NamusKitPlaces
import NamusKitPlacesNostr
import NamusKitTesting
import Testing

/// What a withdrawal makes of the answers of the relays its deletion went to beside the app's: one that may take it
/// when it's sent again fails the withdrawal in a way that's sent again, for the longest wait any of them asks for, and
/// the same withdrawal then reaches it; one that has it, or won't take it however often it's sent, is done with it.
extension NostrAreaPostServiceMirrorTests {
    /// A mirror's answers to a deletion that sending it again may change, each with what the withdrawal throws.
    static let answersThatMayPassLater: [(ScriptedAnswers.Answer, AreaPostError)] = [
        (.deferral(.writesPaused(wait: .seconds(30))), .rateLimited(retryAfter: .seconds(30))),
        (.deferral(.resting(wait: .seconds(30))), .rateLimited(retryAfter: .seconds(30))),
        (.outcome(.refused(RelayReason("rate-limited: slow down"))), .rateLimited(retryAfter: nil)),
        (.outcome(.refused(RelayReason("error: try later"))), .unavailable),
        (.outcome(.refused(RelayReason("auth-required: who are you"))), .unavailable),
        (.outcome(.timedOut), .unavailable),
        (.outcome(.failed(.timedOut)), .unavailable)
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

    @Test(
        "A mirror that may take a withdrawal later fails it in a way that's sent again, and the same one reaches it",
        arguments: answersThatMayPassLater
    )
    func mirrorThatMayTakeItLaterFailsTheWithdrawal(answer: ScriptedAnswers.Answer, error: AreaPostError) async throws {
        let answers = ScriptedAnswers(relays)
        let service = service(over: answers)
        let post = try await service.publish(ServiceSample.draft(), key: ServiceSample.writeKey("umbrella")).post
        let key = ServiceSample.writeKey("withdraw")
        answers.script(answer, at: ServiceSample.mirrorURL)

        await #expect(throws: error) {
            try await service.withdraw([.post(post.id)], key: key)
        }
        #expect(await harness.relay.storedEvents.map(\.kind) == [.deletion])
        #expect(await mirror.storedEvents.map(\.kind) == [NoticeCodec.stored])
        #expect(try records().count == 1, "The mirror stays recorded")

        try await service.withdraw([.post(post.id)], key: key)

        #expect(await mirror.storedEvents.map(\.kind) == [.deletion])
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

    @Test("Of the mirrors that may take a withdrawal later, the one asking for the longest wait sets the withdrawal's")
    func withdrawalWaitsAsLongAsTheLongestWait() async throws {
        let clock = harness.clock
        let second = InMemoryRelay(url: URL(string: "wss://second.example.org")!, now: { clock.date })
        let answers = ScriptedAnswers(RelayGroup([harness.relay, mirror, second]))
        let service = service(over: answers, mirrors: [ServiceSample.mirrorURL, second.url])
        let post = try await service.publish(ServiceSample.draft(), key: ServiceSample.writeKey("umbrella")).post
        answers.script(.deferral(.writesPaused(wait: .seconds(10))), at: ServiceSample.mirrorURL)
        let slowDown = RelayReason("rate-limited: slow down [rate.network retry=40]")
        answers.script(.outcome(.refused(slowDown)), at: second.url)

        await #expect(throws: AreaPostError.rateLimited(retryAfter: .seconds(40))) {
            try await service.withdraw([.post(post.id)], key: ServiceSample.writeKey("withdraw"))
        }
    }
}
