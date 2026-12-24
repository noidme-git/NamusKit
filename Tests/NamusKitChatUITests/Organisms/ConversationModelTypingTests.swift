import Foundation
import NamusKitChatUI
import NamusKitCore
import NamusKitCoreTesting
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
        model.updateComposing(.text, by: asha.id)
        model.updateComposing(.text, by: asha.id)
        #expect(model.composingAuthors == [ComposingAuthor(author: asha.author, kind: .text)])
        model.updateComposing(.audio, by: asha.id)
        #expect(model.composingAuthors == [ComposingAuthor(author: asha.author, kind: .audio)])
    }

    @Test("People composing show in the order they started")
    func order() {
        let model = makeModel(ScriptedConversationService())
        model.updateComposing(.text, by: ravi.id)
        model.updateComposing(.media, by: asha.id)
        model.updateComposing(.text, by: ravi.id)
        #expect(model.composingAuthors.map(\.id) == [ravi.author.id, asha.author.id])
    }

    @Test("Someone who stopped goes at once")
    func stops() {
        let model = makeModel(ScriptedConversationService())
        model.updateComposing(.text, by: asha.id)
        model.updateComposing(.text, by: ravi.id)
        model.updateComposing(nil, by: asha.id)
        #expect(model.composingAuthors.map(\.id) == [ravi.author.id])
        model.updateComposing(nil, by: asha.id)
        #expect(model.composingAuthors.map(\.id) == [ravi.author.id])
    }

    @Test("Someone unheard for the timeout goes")
    func timesOut() async {
        let clock = ManualClock()
        let model = makeModel(ScriptedConversationService(), clock: clock)
        model.updateComposing(.text, by: asha.id)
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
        model.updateComposing(.text, by: asha.id)
        await clock.waitForSleepers(count: 1)
        clock.advance(by: .seconds(5))
        model.updateComposing(.text, by: asha.id)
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
        model.updateComposing(.text, by: asha.id)
        await clock.waitForSleepers(count: 1)
        clock.advance(by: .seconds(4))
        model.updateComposing(.text, by: ravi.id)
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
        model.updateComposing(.text, by: asha.id)
        model.updateComposing(.text, by: ravi.id)
        await service.deliver(incoming("Done typing", id: "a", from: asha, at: 1))
        #expect(await eventually { model.composingAuthors.map(\.id) == [ravi.author.id] })
    }

    @Test("Someone composing shows as the directory shows them, under their identifier whatever it gave")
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
        model.updateComposing(.text, by: asha.id)
        #expect(model.composingAuthors.map(\.id) == [asha.id])
        #expect(model.composingAuthors.first?.author.name == "Someone")
        await service.deliver(incoming("Done typing", id: "a", from: asha, at: 1))
        #expect(await eventually { model.composingAuthors.isEmpty })
        #expect(model.item("a") != nil)
    }

    @Test("A new directory shows at once on who's composing, still in the order they started and composing the same")
    func newDirectoryRenamesComposers() {
        let model = makeModel(ScriptedConversationService())
        model.updateComposing(.audio, by: ravi.id)
        model.updateComposing(.text, by: asha.id)
        var renamed = TestPeople()
        renamed.names[asha.id] = "Asha Rao"
        model.people = renamed
        #expect(model.composingAuthors == [
            ComposingAuthor(author: ravi.author, kind: .audio),
            ComposingAuthor(author: AuthorSummary(id: asha.id, name: "Asha Rao"), kind: .text)
        ])
    }

    @Test("Someone composing is known by the app's own identifier for them, and a message from them ends it")
    func composingByPersonID() async throws {
        let seller = try #require(PersonID(rawValue: "u-7"))
        let service = ScriptedConversationService()
        let model = makeModel(service)
        await model.start()
        model.updateComposing(.text, by: seller)
        #expect(model.composingAuthors.map(\.id) == [seller])
        #expect(model.composingAuthors.first?.author.name == "Someone")
        await service.deliver(MessageRecord(
            key: MessageRecord.Key(conversationID: chat.id, author: seller, id: id("m-1")),
            direction: .incoming,
            sentDate: at(1),
            body: MessageRecord.Body(text: "Still available")
        ))
        #expect(await eventually { model.composingAuthors.isEmpty })
    }

    @Test("Stopping the model forgets who was composing")
    func stopForgets() async {
        let model = makeModel(ScriptedConversationService())
        await model.start()
        model.updateComposing(.text, by: asha.id)
        model.stop()
        #expect(model.composingAuthors.isEmpty)
    }
}

/// A directory that gives everyone the same summary, with another person's identifier as its own.
private struct CarelessPeople: PeopleDirectory {
    var you = yourID

    func author(_ person: PersonID) -> AuthorSummary {
        AuthorSummary(id: ravi.id, name: "Someone")
    }
}
