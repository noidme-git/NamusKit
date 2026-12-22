import Foundation
import NamusKitChatUI
import NamusKitIdentity
import NamusKitMessaging
import NamusKitTesting
import NamusKitUI
import Testing

/// Someone composing shows until they stop, a message from them arrives, or they go quiet for the timeout, timed on
/// the clock the model is given.
@MainActor
@Suite(.timeLimit(.minutes(1)))
struct ConversationModelTypingTests {
    @Test("Someone composing shows, once, with what they're composing now")
    func shows() {
        let model = makeModel(ScriptedConversationService())
        model.updateComposing(.text, by: asha.fingerprint)
        model.updateComposing(.text, by: asha.fingerprint)
        #expect(model.composingAuthors == [ComposingAuthor(author: asha.author, kind: .text)])
        model.updateComposing(.audio, by: asha.fingerprint)
        #expect(model.composingAuthors == [ComposingAuthor(author: asha.author, kind: .audio)])
    }

    @Test("People composing show in the order they started")
    func order() {
        let model = makeModel(ScriptedConversationService())
        model.updateComposing(.text, by: ravi.fingerprint)
        model.updateComposing(.media, by: asha.fingerprint)
        model.updateComposing(.text, by: ravi.fingerprint)
        #expect(model.composingAuthors.map(\.id) == [ravi.author.id, asha.author.id])
    }

    @Test("Someone who stopped goes at once")
    func stops() {
        let model = makeModel(ScriptedConversationService())
        model.updateComposing(.text, by: asha.fingerprint)
        model.updateComposing(.text, by: ravi.fingerprint)
        model.updateComposing(nil, by: asha.fingerprint)
        #expect(model.composingAuthors.map(\.id) == [ravi.author.id])
        model.updateComposing(nil, by: asha.fingerprint)
        #expect(model.composingAuthors.map(\.id) == [ravi.author.id])
    }

    @Test("Someone unheard for the timeout goes")
    func timesOut() async {
        let clock = ManualClock()
        let model = makeModel(ScriptedConversationService(), clock: clock)
        model.updateComposing(.text, by: asha.fingerprint)
        await clock.waitForSleepers(count: 1)
        clock.advance(by: .seconds(6))
        await settle()
        #expect(model.composingAuthors.count == 1)
        clock.advance(by: .seconds(1))
        #expect(await eventually { model.composingAuthors.isEmpty })
    }

    @Test("Hearing someone again puts their timeout off")
    func refreshPutsOff() async {
        let clock = ManualClock()
        let model = makeModel(ScriptedConversationService(), clock: clock)
        model.updateComposing(.text, by: asha.fingerprint)
        await clock.waitForSleepers(count: 1)
        clock.advance(by: .seconds(5))
        model.updateComposing(.text, by: asha.fingerprint)
        await clock.waitForSleepers(count: 1)
        clock.advance(by: .seconds(5))
        await settle()
        #expect(model.composingAuthors.count == 1)
        clock.advance(by: .seconds(2))
        #expect(await eventually { model.composingAuthors.isEmpty })
    }

    @Test("Each person times out on their own")
    func eachOnTheirOwn() async {
        let clock = ManualClock()
        let model = makeModel(ScriptedConversationService(), composingTimeout: .seconds(10), clock: clock)
        model.updateComposing(.text, by: asha.fingerprint)
        await clock.waitForSleepers(count: 1)
        clock.advance(by: .seconds(4))
        model.updateComposing(.text, by: ravi.fingerprint)
        await clock.waitForSleepers(count: 1)
        clock.advance(by: .seconds(6))
        #expect(await eventually { model.composingAuthors.map(\.id) == [ravi.author.id] })
        await clock.waitForSleepers(count: 1)
        clock.advance(by: .seconds(4))
        #expect(await eventually { model.composingAuthors.isEmpty })
    }

    @Test("A message from someone composing ends their indicator")
    func messageEndsComposing() async {
        let service = ScriptedConversationService()
        let model = makeModel(service)
        await model.start()
        model.updateComposing(.text, by: asha.fingerprint)
        model.updateComposing(.text, by: ravi.fingerprint)
        await service.deliver(incoming("Done typing", id: "a", from: asha, at: 1))
        #expect(await eventually { model.composingAuthors.map(\.id) == [ravi.author.id] })
    }

    @Test("Someone composing shows as the directory shows them, under their fingerprint whatever it gave")
    func shownThroughTheDirectory() async {
        let service = ScriptedConversationService()
        let model = ConversationModel(
            conversationID: chat.id,
            service: service,
            people: CarelessPeople(),
            calendar: utc,
            clock: ManualClock()
        )
        await model.start()
        model.updateComposing(.text, by: asha.fingerprint)
        #expect(model.composingAuthors.map(\.id) == [asha.fingerprint])
        #expect(model.composingAuthors.first?.author.name == "Someone")
        await service.deliver(incoming("Done typing", id: "a", from: asha, at: 1))
        #expect(await eventually { model.composingAuthors.isEmpty })
        #expect(model.item("a") != nil)
    }

    @Test("A new directory shows at once on who's composing, still in the order they started and composing the same")
    func newDirectoryRenamesComposers() {
        let model = makeModel(ScriptedConversationService())
        model.updateComposing(.audio, by: ravi.fingerprint)
        model.updateComposing(.text, by: asha.fingerprint)
        var renamed = TestPeople()
        renamed.names[asha.fingerprint] = "Asha Rao"
        model.people = renamed
        #expect(model.composingAuthors == [
            ComposingAuthor(author: ravi.author, kind: .audio),
            ComposingAuthor(author: AuthorSummary(id: asha.fingerprint, name: "Asha Rao"), kind: .text)
        ])
    }

    @Test("Stopping the model forgets who was composing")
    func stopForgets() async {
        let model = makeModel(ScriptedConversationService())
        await model.start()
        model.updateComposing(.text, by: asha.fingerprint)
        model.stop()
        #expect(model.composingAuthors.isEmpty)
    }
}

/// A directory that gives everyone the same summary, with another person's fingerprint as its identifier.
private struct CarelessPeople: PeopleDirectory {
    var you = yourFingerprint

    func author(_ person: Fingerprint) -> AuthorSummary {
        AuthorSummary(id: ravi.fingerprint, name: "Someone")
    }
}
